import Foundation
import MIDIFile
import MusicCore
import MusicTranscription
import Testing

private typealias Rhythm = MIDIPianoRhythm
private typealias Point = (time: Int, bytes: [UInt8])
private let q = Rhythm.ticksPerQuarter

private func meter(_ n: UInt8 = 4, _ power: UInt8 = 2, at tick: Int = 0, units: UInt8 = 8) -> Point {
    (tick, [255, 88, 4, n, power, 24, units])
}

private func tempo(_ value: Int, at tick: Int = 0) -> Point {
    (tick, [255, 81, 3, UInt8(value >> 16), UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)])
}

private func note(_ pitch: UInt8, _ on: Int, _ off: Int, velocity: UInt8 = 80, channel: UInt8 = 0) -> [Point] {
    [(on, [144 + channel, pitch, velocity]), (off, [128 + channel, pitch, 45])]
}

private func bytes(_ number: Int, width: Int) -> [UInt8] {
    (0..<width).reversed().map { UInt8(truncatingIfNeeded: number >> (8 * $0)) }
}

private func variable(_ n: Int) -> [UInt8] {
    var value = n
    var result = [UInt8(value & 127)]
    while value > 127 {
        value >>= 7
        result.append(128 | UInt8(value & 127))
    }
    return result.reversed()
}

/// Original SMF bytes exercise the public reader, with no writer dependency.
private func piano(_ tracks: [[Point]], division: Int = 480, end: Int = 0,
                   sequence: Int? = nil) throws -> MIDIPianoTimeline {
    let format = sequence != nil ? 2 : tracks.count == 1 ? 0 : 1
    var file = Data([77, 84, 104, 100, 0, 0, 0, 6, 0, UInt8(format)])
    file.append(contentsOf: bytes(tracks.count, width: 2) + bytes(division, width: 2))
    for events in tracks {
        var body: [UInt8] = []
        var previous = 0
        for (tick, message) in events.sorted(by: { $0.time < $1.time }) {
            body += variable(tick - previous) + message
            previous = tick
        }
        body += variable(max(0, end - previous)) + [255, 47, 0]
        file.append(contentsOf: [77, 84, 114, 107] + bytes(body.count, width: 4) + body)
    }
    let document = try MIDIFileReader().read(file)
    let inspection = try MIDIPianoSelection.inspect(document)
    let ids = Set(inspection.streams.map(\.id).filter { sequence == nil || $0.track == sequence })
    return try inspection.select(ids)
}

private func verifySource(_ result: Rhythm, _ timeline: MIDIPianoTimeline) {
    #expect(result.timeline.source.bytes == timeline.source.bytes)
    #expect(result.timeline.source.tracks == timeline.source.tracks)
    #expect(result.timeline.source.division == timeline.source.division)
    #expect(result.timeline.tracks.map(\.events) == timeline.tracks.map(\.events))
    #expect(result.timeline.changes.map(\.sources) == timeline.changes.map(\.sources))
    #expect(result.timeline.changes.map(\.value) == timeline.changes.map(\.value))
    let ids = timeline.tracks.flatMap(\.events).compactMap { event -> Rhythm.EventID? in
        guard case let .channel(c) = event.message, c.kind == .noteOn, !c.isNoteRelease else { return nil }
        return event.id
    }
    #expect(ids.count == result.notes.count && Set(ids) == Set(result.notes.map(\.id)))
}

struct MIDIPianoRhythmTests {
    @Test func dottedReleasePedalReattackAndBarlineRemainDistinct() throws {
        let declarations: [Point] = [meter(), tempo(500_000), tempo(720_000, at: 1200),
                                     (150, [176, 64, 127]), (960, [176, 66, 80]), (3400, [176, 64, 0])]
        let body = declarations + note(60, 0, 683) + note(62, 960, 2400) + note(62, 2400, 2640)
        let piano = try piano([body], end: 3840)
        let result = try Rhythm.infer(from: piano)
        verifySource(result, piano)
        #expect(result.measures.map(\.span.startTick) == [0, 4*q])
        #expect(result.notes.map(\.onsetTick) == [0, 2*q, 5*q])
        let first = try #require(result.notes.first)
        let release = try #require(first.release)
        #expect(piano.source.tracks[release.track][release.index].tick == 683)
        #expect(first.fragments.map(\.rhythm) == [.init(noteType: .quarter, dotCount: 1)])
        let across = result.notes[1].fragments
        #expect(across.map(\.rhythm.noteType) == [.half, .quarter])
        #expect(across.map(\.tieToNext) == [true, false])
        #expect(across.map(\.tieFromPrevious) == [false, true])
        #expect(result.notes.last?.fragments.first?.tieFromPrevious == false)
        #expect(result.rests.first?.startTick == 3*q/2)
        #expect(result.rests.first?.endTick == 2*q)
        #expect(result.rests.last?.endTick == 8*q)
        #expect(result.rests.allSatisfy { !$0.tieToNext && !$0.tieFromPrevious })
    }

    @Test(arguments: [3, 5, 7, 9])
    func completeTupletsUseExactNominalBoundaries(_ count: Int) throws {
        var events = [meter()]
        for i in 0..<count {
            let start = (480*i + count/2) / count
            let end = (480*(i+1) + count/2) / count
            events += note(UInt8(60+i), start, end)
        }
        let timeline = try piano([events], end: 1920)
        let score = try Rhythm.infer(from: timeline)
        let figures = score.notes.flatMap(\.fragments)
        #expect(figures.count == count)
        #expect(figures.map(\.startTick) == (0..<count).map { $0*q/count })
        #expect(Set(figures.compactMap(\.tuplet?.groupID)).count == 1)
        #expect(figures.first?.tuplet?.role == .start)
        #expect(figures.last?.tuplet?.role == .stop)
        #expect(figures.allSatisfy { $0.rhythm.timeModification?.actualNotes == count })
        #expect(figures.last?.endTick == q)
        #expect(score.rests.first?.startTick == q)
        verifySource(score, timeline)
    }

    @Test func partialMeasureCompoundIrregularAndFinalSourceRevision() throws {
        let events = [meter(4), meter(6, 3), meter(7, 3, at: 1680)] + note(60, 0, 240) + note(68, 960, 1920)
        let timeline = try piano([events], end: 3360)
        var configuration = Rhythm.Configuration()
        configuration.pickup = .init(units: 1, unitsPerQuarter: 2)
        let score = try Rhythm.infer(from: timeline, configuration: configuration)
        #expect(score.measures.map(\.meter.totalBeats) == [6, 6, 7])
        #expect(score.measures.map(\.span.startTick) == [0, q/2, 7*q/2])
        #expect(score.measures.first?.pickup == .confirmed)
        #expect(score.measures.first?.meterOrigin == .declared(timeline.changes[1].sources))
        #expect(score.notes[1].fragments.map(\.measureIndex) == [1, 2])
        #expect(score.measures.last?.span.endTick == 7*q)
        let change = try #require(timeline.changes.last?.sources.first)
        #expect(throws: Rhythm.Problem.offGridMeter(change)) { try Rhythm.infer(from: timeline) }
    }

    @Test func missingMeterNeedsRepetitionOrConfirmation() throws {
        let irregular = try piano([note(60, 0, 480)])
        #expect(throws: Rhythm.Problem.chooseMeter) { try Rhythm.infer(from: irregular) }
        var config = Rhythm.Configuration()
        config.initialMeter = ScoreMeter(beats: 5, beatType: 8)
        let confirmed = try Rhythm.infer(from: irregular, configuration: config)
        #expect(confirmed.measures.first?.meterOrigin == .confirmed)
        #expect(confirmed.timeline.changes.isEmpty)
        #expect(confirmed.timeline.usesInitialDefaultTempo)
        for beats in [2, 3, 4, 5] {
            let events = (0..<(beats*5)).flatMap {
                note(60, $0*480, ($0+1)*480, velocity: $0 % beats == 0 ? 112 : 50)
            }
            let score = try Rhythm.infer(from: piano([events]))
            #expect(score.measures.count == 5)
            #expect(score.measures.first?.meter == ScoreMeter(beats: beats, beatType: 4))
            #expect(score.measures.first?.meterOrigin == .inferred)
        }
    }

    @Test func repeatedDownbeatsSuggestPickupOnlyWithEndpointEvidence() throws {
        var events = [meter()] + note(55, 0, 240, velocity: 44)
        for i in 0..<16 {
            events += note(62, 240+i*480, 720+i*480, velocity: i % 4 == 0 ? 120 : 55)
        }
        let result = try Rhythm.infer(from: piano([events]))
        #expect(result.measures.count == 5)
        #expect(result.measures.first?.pickup == .inferred)
        #expect(result.measures.first?.span.endTick == q/2)
        var config = Rhythm.Configuration()
        config.pickup = .init(units: 0, unitsPerQuarter: 1)
        let revised = try Rhythm.infer(from: result.timeline, configuration: config)
        #expect(revised.measures.first?.pickup == nil)
        #expect(revised.measures.first?.span.endTick == 4*q)
        verifySource(revised, result.timeline)
    }

    @Test func sameKeyOnIndependentPortsDevicesAndChannelsStaysSeparate() throws {
        for kind: UInt8 in [9, 33] {
            let a: [Point] = [meter(), (0, [255, kind, 1, 1]), (0, [144, 60, 81])]
            let b: [Point] = [(0, [255, kind, 1, 2])] + note(60, 0, 960)
            let c: [Point] = [(0, [255, kind, 1, 1]), (300, [176, 64, 127]), (480, [144, 60, 0])]
            let timeline = try piano([a,b,c])
            let result = try Rhythm.infer(from: timeline)
            #expect(result.notes.map(\.release?.track) == [2,1])
            #expect(result.notes.map(\.fragments.last?.endTick) == [q,2*q])
            verifySource(result,timeline)
        }
        let voices = [meter()] + note(60, 0, 960) + note(60, 0, 480, channel: 1)
        let notes = try Rhythm.infer(from: piano([voices])).notes
        #expect(notes.map(\.fragments.last?.endTick) == [2*q,q])
    }

    @Test func overlappingKeysNeverInventFIFOAndTrackConfirmationIsScoped() throws {
        let a = [meter()] + note(60, 0, 960)
        let b = note(60, 240, 480)
        var approved = Rhythm.Configuration()
        approved.confirmTrackPairs = true
        for tracks in [[a,b],[b,a]] {
            let timeline = try piano(tracks)
            let pending = try Rhythm.infer(from: timeline)
            #expect(pending.notes.allSatisfy { $0.release == nil && $0.fragments.isEmpty })
            #expect(pending.rests.isEmpty)
            let score = try Rhythm.infer(from: timeline, configuration: approved)
            #expect(score.notes.allSatisfy { $0.confirmedByTrack && $0.id.track == $0.release?.track })
            #expect(score.notes.map(\.fragments.last?.endTick) == [2*q,q])
            verifySource(score,timeline)
        }
        let sameTrack = try Rhythm.infer(from: piano([a+b]), configuration: approved)
        #expect(sameTrack.notes.allSatisfy { $0.release == nil })
    }

    @Test(arguments: [UInt8(120),123,124,125,126,127])
    func sameTickStopKeepsTheLocalReleaseAndTheFollowingAttack(_ cc: UInt8) throws {
        let a: [Point] = [meter(), (0,[144,60,70]), (480,[128,60,30]), (480,[176,cc,0]),
                          (480,[144,60,95]), (2880,[144,60,0])]
        let b = note(66,480,960)
        for (tracks, local) in [([a,b],0),([b,a],1)] {
            let source = try piano(tracks,end:3840)
            let score = try Rhythm.infer(from:source)
            let notes = score.notes.filter { $0.id.track == local }
            #expect(notes.map(\.release) == [source.source.tracks[local][2].id,source.source.tracks[local][5].id])
            #expect(notes[1].fragments.map(\.endTick) == [4*q,6*q])
            #expect(notes[1].fragments.first?.tieToNext == true)
            #expect(score.notes.first { $0.id.track != local }?.release == nil)
            #expect(score.rests.first?.startTick == 6*q)
            verifySource(score,source)
        }
    }

    @Test func sameTickUnorderedStopOrReleaseHasABoundedUncertainTail() throws {
        let a = [meter()] + note(60,0,2880) + note(60,3360,4800)
        for message: [UInt8] in [[176,123,0],[128,60,20],[144,60,0]] {
            let b: [Point] = [(0,message)]
            for tracks in [[a,b],[b,a]] {
                let source = try piano(tracks,end:5760)
                for confirm in [false,true] {
                    var config = Rhythm.Configuration()
                    config.confirmTrackPairs = confirm
                    let result = try Rhythm.infer(from:source,configuration:config)
                    let first = result.notes[0]
                    let off = source.source.tracks[first.id.track][2].id
                    #expect(first.release == nil && first.fragments.isEmpty)
                    #expect(result.issues.contains {
                        guard case let .ambiguousPairs(ids, releases) = $0 else { return false }
                        return ids.contains(first.id) && releases.contains(off)
                    })
                    #expect(!result.issues.contains(.unmatchedRelease(off)))
                    #expect(result.rests.first?.startTick == 6*q)
                    #expect(result.rests.first?.endTick == 7*q)
                    #expect(result.notes[1].fragments.last?.endTick == 10*q)
                    #expect(result.rests.last?.endTick == 12*q)
                    verifySource(result,source)
                }
            }
        }
    }

    @Test func sameTickReleaseCanPrecedeAReattackEvenWithEqualCounts() throws {
        let a = [meter()] + note(60,0,480) + note(60,480,2880)
        let b: [Point] = [(480,[128,60,31])]
        for tracks in [[a,b],[b,a]] {
            let source = try piano(tracks,end:3840)
            let result = try Rhythm.infer(from:source)
            #expect(result.notes.allSatisfy { $0.release == nil })
            #expect(result.rests.first?.startTick == 6*q)
            #expect(result.rests.last?.endTick == 8*q)
            verifySource(result,source)
        }
    }

    @Test func sameTickMultipleControllersDoNotTerminateEveryPossibleSuffix() throws {
        let first: [Point] = [meter(), (0,[144,60,80]), (0,[176,120,0]), (0,[144,60,88])]
        let second: [Point] = [(0,[176,126,0])]
        let third: [Point] = [(0,[128,60,20])]
        for tracks in [[first,second,third],[third,first,second],[second,third,first]] {
            let open = try piano(tracks,end:5760)
            let score = try Rhythm.infer(from:open)
            #expect(score.notes.allSatisfy { $0.release == nil })
            #expect(score.rests.isEmpty)
            verifySource(score,open)
            let closed = try piano(tracks + [[(2400,[176,123,0])]],end:5760)
            let revised = try Rhythm.infer(from:closed)
            #expect(revised.notes.allSatisfy { $0.release == nil })
            #expect(revised.rests.first?.startTick == 5*q)
            #expect(revised.rests.last?.endTick == 12*q)
            verifySource(revised,closed)
        }
    }

    @Test func ambiguousZeroGateAndControllerStopRetainInputIDs() throws {
        let a = [meter()] + note(60, 0, 0)
        let b = note(60, 0, 480)
        let timeline = try piano([a,b])
        let pending = try Rhythm.infer(from: timeline)
        #expect(pending.notes.allSatisfy { $0.release == nil })
        var config = Rhythm.Configuration()
        config.confirmTrackPairs = true
        let local = try Rhythm.infer(from: timeline, configuration: config)
        #expect(local.notes[0].fragments.isEmpty)
        #expect(local.issues.contains(.zeroGate(local.notes[0].id)))
        #expect(local.notes[1].fragments.first?.rhythm.noteType == .quarter)
        for cc: UInt8 in [120,123,124,125,126,127] {
            let stop: [Point] = [meter(), (0,[144,60,71]), (90,[176,cc,0]), (180,[128,60,31])]
            let result = try Rhythm.infer(from: piano([stop]))
            #expect(result.notes[0].release == nil)
            #expect(result.rests.isEmpty)
            #expect(result.issues.contains(.unmatchedRelease(result.timeline.tracks[0].events[2].id)))
        }
    }

    @Test func smpteTempoChangesAndDropFrameRespectOriginalClock() throws {
        for (rate, frames) in [(24,24), (25,25), (29,30), (30,30)] {
            let step = frames * 40
            let division = (256-rate) * 256 + 80
            let micros = rate == 29 ? 500_500 : 500_000
            let events = [meter(),tempo(micros),tempo(micros/2, at: step)] + note(65, 0, 3*step/2)
            let timeline = try piano([events], division: division, end: 5*step/2)
            let result = try Rhythm.infer(from: timeline)
            #expect(result.notes.first?.fragments.last?.endTick == 2*q)
            #expect(result.measures.count == 1)
            #expect(result.issues.isEmpty)
            verifySource(result,timeline)

            let missing = try piano([[meter()] + note(60, 0, step)], division: division)
            #expect(throws: Rhythm.Problem.chooseTempo) { try Rhythm.infer(from: missing) }
            var confirmed = Rhythm.Configuration()
            confirmed.microsecondsPerQuarter = UInt32(micros)
            let revised = try Rhythm.infer(from: missing, configuration: confirmed)
            #expect(revised.notes.first?.fragments.last?.endTick == q)
            #expect(!revised.timeline.usesInitialDefaultTempo)
            verifySource(revised,missing)
        }
    }

    @Test func ppqnExtremesAndNonstandardNotatedThirtySeconds() throws {
        for division in [1, 2, 3, 7, 479, 480, 960, 32767] {
            for bb: UInt8 in [4,8,16] {
                let t = try piano([[meter(units: bb)] + note(61, 0, division)], division: division)
                let score = try Rhythm.infer(from: t)
                #expect(score.notes.first?.fragments.last?.endTick == q*Int(bb)/8)
                verifySource(score,t)
            }
        }
    }

    @Test func rubatoAnchorsAndExpressiveChordPreserveClocksAndEventOrder() throws {
        let events = [meter(),tempo(625_000),tempo(378_000,at: 550)] + note(72,0,550)
            + note(74,550,866) + note(76,866,1560) + note(77,1560,1880)
        let timeline = try piano([events])
        var config = Rhythm.Configuration()
        config.quarterAnchors = [0,550,866,1560,1880]
        let score = try Rhythm.infer(from: timeline, configuration: config)
        #expect(score.notes.map(\.onsetTick) == [0,q,2*q,3*q])
        #expect(score.notes.allSatisfy { $0.fragments.map(\.rhythm.noteType) == [.quarter] })
        #expect(score.rests.isEmpty)
        verifySource(score,timeline)
        let chord = [meter()] + note(60,460,941) + note(65,480,960) + note(69,495,974)
        let original = try piano([chord], end: 1920)
        config = Rhythm.Configuration()
        config.timing = .expressive
        let flexible = try Rhythm.infer(from: original, configuration: config)
        let precise = try Rhythm.infer(from: original)
        #expect(flexible.notes.map(\.onsetTick) == [q,q,q])
        #expect(precise.notes != flexible.notes)
        let again = try Rhythm.infer(from: original, configuration: config)
        #expect(again.notes == flexible.notes)
        #expect(again.measures == flexible.measures)
        #expect(again.rests == flexible.rests)
        #expect(again.issues == flexible.issues)
        verifySource(flexible, original)
        verifySource(precise, original)
    }

    @Test func rapidRepetitionsCannotCollapseOrTurnIntoTies() throws {
        var config = Rhythm.Configuration()
        config.timing = .expressive
        let repeated = [meter()] + note(60,0,4) + note(60,4,8) + note(60,8,12)
        let score = try Rhythm.infer(from: piano([repeated]), configuration: config)
        #expect(Set(score.notes.map(\.onsetTick)).count == 3)
        #expect(score.notes.allSatisfy { !$0.fragments.isEmpty && $0.fragments.first?.tieFromPrevious == false })
        let impossible = try piano([[meter()] + note(60,0,1) + note(60,1,2)],division: 32767)
        let ids = impossible.tracks[0].events.map(\.id)
        #expect(throws: Rhythm.Problem.unresolvedRepetition(ids[0],ids[2])) {
            try Rhythm.infer(from: impossible)
        }
    }

    @Test func independentSequencesKeepTheirOwnTicksAndEndOfTrack() throws {
        let tracks = [[meter(3)] + note(60, 0, 480), [meter(4)] + note(64, 0, 10_560)]
        let first = try Rhythm.infer(from: piano(tracks,sequence: 0))
        let second = try Rhythm.infer(from: piano(tracks,sequence: 1))
        #expect(first.measures.count == 1 && first.measures[0].meter.totalBeats == 3)
        #expect(second.measures.count == 6 && second.measures[0].meter.totalBeats == 4)
        #expect(second.notes.first?.fragments.count == 6)
        #expect(second.notes.first?.fragments.filter(\.tieToNext).count == 5)
        #expect(first.timeline.source.bytes == second.timeline.source.bytes)
    }

    @Test func validationUsesExplicitFailuresAndCannotOverflow() throws {
        let base = try piano([[meter()] + note(62,0,480)])
        var config = Rhythm.Configuration()
        for anchors: [UInt64] in [[0], [1,480], [0,0,480], [0,200,199,480], [0,479]] {
            config.quarterAnchors = anchors
            #expect(throws: Rhythm.Problem.invalidAnchors) { try Rhythm.infer(from: base, configuration: config) }
        }
        config = .init()
        for n in [-1,4,Int.max] {
            config.pickup = .init(units:n,unitsPerQuarter:1)
            #expect(throws: Rhythm.Problem.invalidPickup) { try Rhythm.infer(from: base,configuration: config) }
        }
        let absent = try piano([note(63,0,240)])
        config = .init()
        for bad in [ScoreMeter(beats:0,beatType:4),ScoreMeter(beats:4,beatType:0)] {
            config.initialMeter = bad
            #expect(throws: Rhythm.Problem.invalidMeter) { try Rhythm.infer(from: absent, configuration: config) }
        }
        let oversized = try piano([[meter(1, 8)] + note(60,0,0x0FFF_FFFF)],division: 1)
        #expect(throws: Rhythm.Problem.capacityExceeded) { try Rhythm.infer(from: oversized) }
    }

    @Test func binaryReattackInsideTupletCannotCutAFalseTupletUnit() throws {
        let part = [meter()] + note(60,0,102) + note(60,105,150) + note(62,160,320) + note(65,320,480)
        let result = try Rhythm.infer(from: piano([part]))
        #expect(result.notes.count == 4)
        #expect(result.notes[0].fragments.last!.endTick <= result.notes[1].onsetTick)
        #expect(result.notes.allSatisfy { !$0.fragments.isEmpty })
    }

    @Test func tripletWithInitialRestNeedsTwoDistinctInteriorAttacks() throws {
        let part = [meter()] + note(63,160,311) + note(65,320,471)
        let result = try Rhythm.infer(from: piano([part], end: 1920))
        #expect(result.notes.map(\.onsetTick) == [q/3,2*q/3])
        #expect(result.rests.first?.endTick == q/3)
        #expect(result.rests.first?.tuplet?.role == .start)
        #expect(result.notes.last?.fragments.last?.tuplet?.role == .stop)
        #expect(result.rests.first?.tuplet?.groupID == result.notes.last?.fragments.first?.tuplet?.groupID)
        let thin = [meter()] + note(60,160,311) + note(64,160,311)
        let sparse = try Rhythm.infer(from: piano([thin]))
        #expect(sparse.notes.allSatisfy { $0.fragments.first?.tuplet == nil })
    }

    @Test func aRestAfterHalfATupletSlotKeepsTheGroupAndExactLength() throws {
        let body = [meter()] + note(60,0,151) + note(62,320,623) + note(67,640,943)
        let result = try Rhythm.infer(from: piano([body], end: 1920))
        let rest = try #require(result.rests.first)
        #expect(result.notes.first?.fragments.last?.endTick == q/3)
        #expect(rest.startTick == q/3 && rest.endTick == 2*q/3)
        #expect(rest.rhythm.noteType == .eighth)
        #expect(rest.rhythm.timeModification?.actualNotes == 3)
        #expect(rest.tuplet?.groupID == result.notes[0].fragments[0].tuplet?.groupID)
    }

    @Test func subResolutionGapBetweenBinaryAndTripletIsStillAuditable() throws {
        let a = [meter()] + note(56,252,255)
        let b = note(69,256,512) + note(71,512,768)
        let result = try Rhythm.infer(from: piano([a,b], division: 768))
        #expect(result.notes[0].fragments.last?.endTick == 255*q/768)
        #expect(result.notes[1].onsetTick == q/3)
        #expect(result.notes[2].onsetTick == 2*q/3)
        #expect(result.notes[0].fragments.first?.rhythm.noteType == .oneThousandTwentyFourth)
        #expect(result.issues.contains(.unresolvedRest((255*q/768)..<(q/3))))
    }

    @Test func offbeatDottedSyncopationExposesStrongBeatWithATie() throws {
        let body = [meter()] + note(64,360,720) + note(69,1200,1560)
        let result = try Rhythm.infer(from: piano([body], end: 1920))
        #expect(result.notes[0].fragments.map(\.endTick) == [q,3*q/2])
        #expect(result.notes[0].fragments.map(\.tieToNext) == [true,false])
        #expect(result.notes[1].fragments.map(\.endTick) == [3*q,13*q/4])
    }

    @Test func detachedAndShortReadingRemainAlternatives() throws {
        let body = [meter()] + note(61,0,227) + note(63,480,720)
        let result = try Rhythm.infer(from: piano([body]))
        #expect(result.notes.first?.fragments.last?.endTick == q/2)
        #expect(result.issues.contains(.possibleDetached(result.notes[0].id, alternativeEnd: q)))
    }

    @Test func simultaneousDetachedChordUsesBothTracksWithoutChangingReleases() throws {
        let a = [meter()] + note(60,0,227) + note(62,480,720)
        let b = note(67,0,227) + note(69,480,720)
        for tracks in [[a,b],[b,a]] {
            let performance = try piano(tracks)
            let score = try Rhythm.infer(from: performance)
            #expect(score.notes.prefix(2).allSatisfy { $0.fragments.last?.endTick == q })
            #expect(score.issues.contains(.possibleDetached(score.notes[0].id, alternativeEnd: q/2)))
            let release = try #require(score.notes[0].release)
            #expect(performance.source.tracks[release.track][release.index].tick == 227)
            verifySource(score,performance)
        }
        let oneTrack = try Rhythm.infer(from: piano([a+b]))
        #expect(oneTrack.notes.first?.fragments.last?.endTick == q/2)
        let within = try Rhythm.infer(from: piano([a,b,note(73,300,400)]))
        #expect(within.notes.first?.fragments.last?.endTick == q/2)
    }

    @Test func aSingleBeatSyncopationCanStayOneQuarter() throws {
        let notes = try Rhythm.infer(from: piano([[meter()] + note(68,240,720)])).notes
        #expect(notes.first?.fragments.map(\.rhythm.noteType) == [.quarter])
    }

    @Test func missingOverlappingReleaseNeverCreatesAFalseLaterRest() throws {
        let events: [Point] = [meter(), (0,[144,60,100]), (150,[144,60,65]), (480,[128,60,45])]
        let result = try Rhythm.infer(from: piano([events],end:5760))
        #expect(result.notes.allSatisfy { $0.release == nil })
        #expect(result.rests.isEmpty)
    }

    @Test(arguments: [3,5,7,9])
    func singleRestAtAnyTupletSlotAcrossSupportedSpans(_ count: Int) throws {
        for (base, span) in [(0,120),(0,240),(0,480),(0,960),(480,960)] {
            for missed in 0..<count {
                var body = [meter()]
                for i in 0..<count where i != missed {
                    let start = base + (span*i + count/2)/count
                    let end = base + (span*(i+1) + count/2)/count
                    body += note(UInt8(62+i),start,end)
                }
                let source = try piano([body],end:1920)
                let result = try Rhythm.infer(from:source)
                let figures = result.notes.flatMap(\.fragments) + result.rests.filter { $0.tuplet != nil }
                let sorted = figures.sorted { $0.startTick < $1.startTick }
                let expected = (0..<count).map { base*q/480 + $0*(span*q/480/count) }
                #expect(sorted.map(\.startTick) == expected, "span \(span), missing \(missed), origin \(base)")
                #expect(sorted.allSatisfy { $0.rhythm.timeModification?.actualNotes == count })
                #expect(sorted.first?.tuplet?.role == .start)
                #expect(sorted.last?.tuplet?.role == .stop)
                #expect(Set(sorted.compactMap(\.tuplet?.groupID)).count == 1)
                verifySource(result,source)
            }
        }
    }

    @Test func unsupportedSubdivisionsKeepEvidenceOfUncertainty() throws {
        for count in [11,13,15] {
            let events = (0..<count).flatMap { note(UInt8(60+$0),480*$0/count,480*($0+1)/count) }
            let source = try piano([[meter()]+events],end:1920)
            let score = try Rhythm.infer(from: source)
            #expect(score.issues.contains { if case .uncertainTiming = $0 { true } else { false } })
            #expect(score.notes.count == count)
            verifySource(score,source)
        }
    }

    @Test func finalUnreleasedStrikeAtBarlineIsNeverShiftedEarlier() throws {
        let events: [Point] = [meter(), (1920,[144,60,112])]
        let timeline = try piano([events])
        let result = try Rhythm.infer(from: timeline)
        let note = try #require(result.notes.first)
        #expect(note.onsetTick == 4*q)
        #expect(note.fragments.isEmpty && note.release == nil)
        #expect(result.issues.contains(.missingRelease(note.id)))
        #expect(result.rests.first?.startTick == 0)
        #expect(result.rests.last?.endTick == 4*q)
    }

    @Test func initialSilenceAloneCannotBecomeAnAnacrusis() throws {
        var events = [meter()]
        for i in 0..<16 {
            events += note(65,240+i*480,720+i*480,velocity: i.isMultiple(of: 4) ? 120 : 48)
        }
        let score = try Rhythm.infer(from: piano([events]))
        #expect(score.measures.first?.pickup == nil)
        #expect(score.measures.first?.span.endTick == 4*q)
        #expect(score.rests.first?.endTick == q/2)
    }

    @Test func timingScaleChangesIntegrateFromTheirOwnTick() throws {
        let events = [meter(),meter(3,2,at:1920,units:16),meter(2,2,at:2640,units:4)]
            + note(60,0,1920) + note(62,1920,2640) + note(63,2640,4560)
        let timeline = try piano([events])
        let score = try Rhythm.infer(from: timeline)
        #expect(score.measures.map(\.span.endTick) == [4*q,7*q,9*q])
        #expect(score.notes.map(\.onsetTick) == [0,4*q,7*q])
        #expect(score.notes.map(\.fragments.last?.endTick) == [4*q,7*q,9*q])
        verifySource(score,timeline)
    }

    @Test func nineEqualAttacksCannotDistinguishNestedTriplets() throws {
        var events = [meter(6,3)]
        for i in 0..<9 { events += note(UInt8(60+i),80*i,80*(i+1)) }
        let compound = try Rhythm.infer(from:piano([events], end:1440))
        #expect(compound.measures.count == 1)
        #expect(compound.notes.map(\.onsetTick) == (0..<9).map { $0*q/6 })
        #expect(compound.notes.allSatisfy { $0.fragments.first?.rhythm.timeModification?.actualNotes == 3 })
        var equal = [meter()]
        for i in 0..<9 { equal += note(UInt8(64+i),60*i,60*(i+1)) }
        let plain = try Rhythm.infer(from:piano([equal],division:540,end:2160))
        let first = try #require(plain.notes.first?.fragments.first?.tuplet)
        #expect(plain.issues.contains(.possibleNestedTuplet(groupID:first.groupID)))
        #expect(plain.notes.map(\.onsetTick) == (0..<9).map { $0*q/9 })
    }

    @Test func finestRepresentableMetersComeFromNoteValues() throws {
        for (exponent, type) in [(8,ScoreNoteType.twoHundredFiftySixth),
                                (9,.fiveHundredTwelfth),(10,.oneThousandTwentyFourth)] {
            let length = 16_384 >> exponent
            let t = try piano([[meter(1,UInt8(exponent))] + note(60,0,length)],division:4096)
            let result = try Rhythm.infer(from:t)
            #expect(result.measures.count == 1)
            #expect(result.measures[0].meter.primaryBeatType == 1 << exponent)
            #expect(result.measures[0].span.endTick == (4*q) >> exponent)
            #expect(result.notes.first?.fragments.map(\.rhythm.noteType) == [type])
            verifySource(result,t)
        }
        let smaller = try piano([[meter(1,11)] + note(62,0,8)],division:4096)
        #expect(throws: Rhythm.Problem.unsupportedMeter) { try Rhythm.infer(from:smaller) }
    }

    @Test func unequalTripletsUseSustainedSlotsAndTieAcrossGroupEnd() throws {
        for (a,b) in [(160,320),(320,160)] {
            let events = [meter()] + note(62,0,a*19/20) + note(66,a,a+b*19/20)
            let t = try piano([events],end:1920)
            let result = try Rhythm.infer(from:t)
            #expect(result.notes.map(\.onsetTick) == [0,q*a/480])
            #expect(result.notes.flatMap(\.fragments).map(\.endTick) == [q*a/480,q])
            #expect(result.notes.allSatisfy { $0.fragments.first?.rhythm.timeModification?.actualNotes == 3 })
            #expect(result.rests.first?.startTick == q)
            verifySource(result,t)
        }
        let held = [meter()] + note(64,0,151) + note(67,160,311) + note(68,320,699)
        let result = try Rhythm.infer(from:piano([held],end:1920))
        #expect(result.notes.last?.fragments.map(\.endTick) == [q,3*q/2])
        #expect(result.notes.last?.fragments.first?.tieToNext == true)
    }

    @Test func subdividedSevenAgainstEightUsesTheSharedOnsets() throws {
        for lengths in [[1,3,4,2,4],[3,3,3,5],[4,1,3,2,1,3]] {
            var events = [meter()]
            var tick = 0
            for (ix,length) in lengths.enumerated() {
                let stop = tick + length*60
                events += note(UInt8(62+ix),tick,stop)
                tick = stop
            }
            let source = try piano([events], division:840, end:3360)
            let result = try Rhythm.infer(from:source)
            let figures = result.notes.flatMap(\.fragments)
            #expect(Set(figures.compactMap(\.tuplet?.groupID)).count == 1)
            #expect(figures.first?.tuplet?.role == .start && figures.last?.tuplet?.role == .stop)
            #expect(figures.allSatisfy { $0.rhythm.timeModification?.actualNotes == 7 })
            #expect(figures.allSatisfy { $0.rhythm.timeModification?.normalNotes == 8 })
            var start = 0
            for (note,length) in zip(result.notes,lengths) {
                #expect(note.onsetTick == start)
                start += length*q/14
                #expect(note.fragments.last?.endTick == start)
            }
            verifySource(result,source)
        }
    }

    @Test func competingUnequalTupletsUseTheWholePhrase() throws {
        var body = [meter()]
        for (i,window) in [(0,1),(1,2),(2,3),(3,6),(6,9)].enumerated() {
            let start = (window.0*480+4)/9
            let end = (window.1*480+4)/9
            body += note(UInt8(61+i),start,end-(end-start)/20)
        }
        let source = try piano([body],end:1920)
        let score = try Rhythm.infer(from:source)
        #expect(score.notes.map(\.onsetTick) == [0,q/9,2*q/9,q/3,2*q/3])
        #expect(score.notes.allSatisfy { $0.fragments.first?.rhythm.timeModification?.actualNotes == 9 })
        #expect(score.notes.last?.fragments.last?.endTick == q)
        #expect(score.issues.contains {
            guard case let .alternativeTuplet(ids, start, end, ratio) = $0 else { return false }
            return ids == score.notes.prefix(4).map(\.id) && start == 0 && end == q/2
                && ratio.actualNotes == 7 && ratio.normalNotes == 8
        })
        verifySource(score,source)
    }

    @Test func shortIndependentStrikesDoNotInheritAnotherKeysTuplet() throws {
        var options = Rhythm.Configuration()
        options.timing = .expressive
        let layered = [meter()] + note(60,0,60) + note(62,60,120) + note(64,120,180)
            + note(65,180,360) + note(67,190,197) + note(69,360,540)
        let rapid = [meter()] + note(60,0,153) + note(65,156,174) + note(67,182,488)
        for (body,division,index) in [(layered,540,4),(rapid,480,1)] {
            let t = try piano([body],division:division)
            let result = try Rhythm.infer(from:t,configuration:options)
            let short = result.notes[index]
            #expect(short.fragments.allSatisfy { $0.tuplet == nil })
            #expect(short.fragments.last!.endTick - short.onsetTick < q/16)
            verifySource(result,t)
        }
    }

    @Test func ordinaryDottedAndBinaryRhythmsDoNotNeedTuplets() throws {
        for lengths in [[1,1,1,1],[1,2,4,1],[1,3,2,2],[3,1,3,1],[2,1,1,2,1,1]] {
            var body = [meter()]
            var time = 0
            for (i,n) in lengths.enumerated() {
                body += note(UInt8(64+i),time,time+n*60)
                time += n*60
            }
            for timing: Rhythm.Configuration.Timing in [.precise,.expressive] {
                var config = Rhythm.Configuration()
                config.timing = timing
                let result = try Rhythm.infer(from:piano([body]),configuration:config)
                #expect(result.notes.flatMap(\.fragments).allSatisfy { $0.tuplet == nil })
            }
        }
    }

    @Test func exactShortBinaryPatternsSurviveExpressiveTiming() throws {
        for lengths in [[3,5],[5,11],[1,2,2,4,7],[1,1,1,1,2,2,2,2,3,1]] {
            var events = [meter(1)]
            var time = 0
            var starts: [Int] = []
            var stops: [Int] = []
            let step = 480 / lengths.reduce(0,+)
            for (i, units) in lengths.enumerated() {
                starts.append(time*q/480)
                events += note(UInt8(60+i),time,time+units*step)
                time += units*step
                stops.append(time*q/480)
            }
            var options = Rhythm.Configuration()
            options.timing = .expressive
            let timeline = try piano([events])
            let result = try Rhythm.infer(from:timeline,configuration:options)
            #expect(result.notes.map(\.onsetTick) == starts)
            #expect(result.notes.compactMap(\.fragments.last?.endTick) == stops)
            #expect(result.notes.flatMap(\.fragments).allSatisfy { $0.tuplet == nil })
            #expect(result.rests.isEmpty)
            verifySource(result,timeline)
        }
    }

    @Test func reattackAtTheWindowBoundaryCannotLeaveAnOrphanedGroup() throws {
        let body = [meter()] + note(61,475,490) + note(61,497,739) + note(62,741,798)
            + note(61,804,904) + note(61,917,1037)
        var options = Rhythm.Configuration()
        options.timing = .expressive
        let timeline = try piano([body])
        let result = try Rhythm.infer(from:timeline,configuration:options)
        #expect(result.notes[0].onsetTick < result.notes[1].onsetTick)
        #expect(!result.issues.contains { if case .unresolvedRest = $0 { true } else { false } })
        let groups = Dictionary(grouping:result.notes.flatMap(\.fragments).compactMap(\.tuplet),by:\.groupID)
        #expect(groups.values.allSatisfy { $0.first?.role == .start && $0.last?.role == .stop })
        verifySource(result,timeline)
    }

    @Test func aShortReleaseBeforeTheBeatKeepsBothSyncopatedReadings() throws {
        let events = [meter(3)] + note(65,420,875) + note(68,1140,1260)
        let timeline = try piano([events])
        let result = try Rhythm.infer(from:timeline)
        let first = try #require(result.notes.first)
        #expect(first.fragments.last?.endTick == 15*q/8)
        #expect(result.issues.contains(.possibleDetached(first.id,alternativeEnd:2*q)))
        let replay = try Rhythm.infer(from:piano([events + note(65,920,995)]))
        #expect(!replay.issues.contains(.possibleDetached(replay.notes[0].id,alternativeEnd:2*q)))
        verifySource(result,timeline)
    }

    @Test func unsupportedMeterIsDistinctFromBrokenInput() throws {
        let source = try piano([note(60,0,480)])
        func custom(_ groups:[ScoreMeter.Component], free:Bool = false) -> ScoreMeter {
            ScoreMeter(components:groups,symbol:nil,isSenzaMisura:free,approximation:nil)
        }
        var options = Rhythm.Configuration()
        let a = ScoreMeter.Component(beatGroups:[2],beatType:4)
        let b = ScoreMeter.Component(beatGroups:[3],beatType:8)
        for irregular in [custom([],free:true),custom([a,b]),ScoreMeter(beats:7,beatType:3),
                           ScoreMeter(beats:256,beatType:4),ScoreMeter(beats:1,beatType:2048),
                           ScoreMeter(beats:Int.max,beatType:Int.max),
                           custom([.init(beatGroups:[Int.max,1],beatType:4)]),
                           custom([.init(beatGroups:Array(repeating:1,count:256),beatType:4)])] {
            options.initialMeter = irregular
            #expect(throws: Rhythm.Problem.unsupportedMeter) {
                try Rhythm.infer(from:source,configuration:options)
            }
        }
        for bad in [custom([]),custom([.init(beatGroups:[],beatType:4)]),
                    custom([a,.init(beatGroups:[-1],beatType:4)]),
                    custom([.init(beatGroups:[1,0],beatType:4)]),ScoreMeter(beats:2,beatType:-2)] {
            options.initialMeter = bad
            #expect(throws: Rhythm.Problem.invalidMeter) {
                try Rhythm.infer(from:source,configuration:options)
            }
        }
        options.initialMeter = custom([.init(beatGroups:[2,3],beatType:8)])
        let result = try Rhythm.infer(from:source,configuration:options)
        #expect(result.measures.first?.span.endTick == 5*q/2)
        #expect(result.measures.first?.meterOrigin == .confirmed)
        verifySource(result,source)
    }

    @Test func unsupportedInitialTimingConfigurationFailsExplicitly() throws {
        let projected = try piano([[meter()] + note(65,0,480)])
        var config = Rhythm.Configuration()
        config.microsecondsPerQuarter = 500_000
        #expect(throws: Rhythm.Problem.invalidTempo) { try Rhythm.infer(from:projected,configuration:config) }
        config = .init()
        config.initialMeter = ScoreMeter(beats:6,beatType:8)
        #expect(throws: Rhythm.Problem.invalidMeter) { try Rhythm.infer(from:projected,configuration:config) }
        let late = try piano([[meter(at:1)] + note(65,0,120)])
        config = .init()
        config.quarterAnchors = [0,1_000_000]
        let source = try #require(late.changes.first?.sources.first)
        #expect(throws: Rhythm.Problem.offGridMeter(source)) { try Rhythm.infer(from:late,configuration:config) }
    }
}
