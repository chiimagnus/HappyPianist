import Foundation
import MIDIFile
import MusicCore
import MusicTranscription
import Testing

private typealias Selection = MIDIPianoSelection
private typealias Problem = MIDIPianoSelection.Problem

private func read(_ tracks: [[UInt8]], format: UInt8 = 1, division: UInt16 = 480) throws -> MIDIFileDocument {
    var bytes = Data([77, 84, 104, 100, 0, 0, 0, 6, 0, format, 0, UInt8(tracks.count),
                      UInt8(division >> 8), UInt8(truncatingIfNeeded: division)])
    for body in tracks {
        let data = body + [0, 255, 47, 0]
        bytes.append(contentsOf: [77, 84, 114, 107, 0, 0, 0, UInt8(data.count)])
        bytes.append(contentsOf: data)
    }
    return try MIDIFileReader().read(bytes)
}

private let piano: [UInt8] = [0, 255, 3, 5, 80, 105, 97, 110, 111]
private let patch: [UInt8] = [0, 192, 0]
private let key: [UInt8] = [0, 255, 89, 2, 254, 1]
private let meter: [UInt8] = [0, 255, 88, 4, 6, 3, 36, 8]
private let tempo: [UInt8] = [0, 255, 81, 3, 7, 161, 32]
private let pedal: [UInt8] = [0, 176, 64, 127]
private let port: [UInt8] = [0, 255, 33, 1, 0]
private func note(_ key: UInt8, channel: UInt8 = 0, delay: UInt8 = 0) -> [UInt8] {
    [delay, 144 + channel, key, 100, 1, 128 + channel, key, 36]
}

struct MIDIPianoSelectionTests {
    @Test func sameRouteUsesBothPianoTracksAndOneMeterWithoutRewritingEitherStream() throws {
        let first = piano + patch + port + meter + tempo + key + note(48, delay: 10)
        let second = piano + port + key + note(72) + pedal
        let file = try read([first, second])
        let selection = try Selection.inspect(file)
        let timeline = try selection.select()
        #expect(selection.streams.count == 2)
        #expect(timeline.tracks.map(\.index) == [0, 1])
        #expect(timeline.tracks.map { $0.events.count } == [3, 3])
        #expect(timeline.tracks[0].events.map(\.tick) == [0, 10, 11])
        #expect(timeline.tracks[1].events.map(\.tick) == [0, 1, 1])
        #expect(timeline.changes.count == 3)
        #expect(timeline.changes.first { $0.value == .key(ScoreKeySignature(fifths: -2, modeToken: "minor")) }?.sources.count == 2)
        #expect(timeline.changes.contains { $0.value == .meter(ScoreMeter(beats: 6, beatType: 8),
                                                              clocksPerClick: 36, thirtySecondsPerQuarter: 8) })
        #expect(timeline.changes.contains { $0.value == .tempo(microsecondsPerQuarter: 500_000) })
        #expect(timeline.source.bytes == file.bytes)
        for event in timeline.tracks.flatMap(\.events) {
            #expect(event == file.tracks[event.id.track][event.id.index])
        }
    }

    @Test func singleTrackMultiVoiceChannelsKeepOriginalOrderAndNoStaffAssumption() throws {
        let events: [UInt8] = [0, 144, 41, 88, 0, 144, 72, 47, 1, 128, 41, 12, 0, 176, 64, 127, 1, 144, 72, 0]
        let file = try read([piano + events], format: 0)
        let chosen = try Selection.inspect(file).select()
        #expect(chosen.tracks.count == 1)
        #expect(chosen.tracks[0].events.map(\.id.index) == [1, 2, 3, 4, 5])
        #expect(chosen.tracks[0].events.map(\.tick) == [0, 0, 1, 1, 2])
        #expect(chosen.changes.isEmpty)
        #expect(chosen.usesInitialDefaultTempo)
    }

    @Test func noMetadataOrNoAttacksDoNotInventInstrumentsOrMeters() throws {
        let unnamed = try Selection.inspect(read([note(60), note(64)]))
        #expect(throws: Problem.confirmInstrument) { try unnamed.select() }
        let timeline = try unnamed.select(Set(unnamed.streams.map(\.id)))
        #expect(timeline.changes.isEmpty)
        #expect(timeline.tracks.count == 2)
        let rest = try Selection.inspect(read([meter + tempo, patch + pedal]))
        #expect(throws: Problem.noNotes) { try rest.select() }
        #expect(throws: Problem.invalidSelection) { try unnamed.select([]) }
    }

    @Test func sameNamesAcrossRoutesRequireAChoiceAndStillAllowSeveralChannelsOfOnePiano() throws {
        let a = piano + patch + note(60)
        for b in [piano + [0, 193, 0] + note(48, channel: 1),
                  piano + [0, 255, 33, 1, 1] + patch + note(48),
                  piano + [0, 255, 9, 1, 66] + patch + note(48)] {
            let selection = try Selection.inspect(read([a, b]))
            #expect(throws: Problem.chooseInstrument) { try selection.select() }
            let only = try selection.select([selection.streams[1].id])
            #expect(only.tracks.map(\.index) == [1])
            let both = try selection.select(Set(selection.streams.map(\.id)))
            #expect(both.tracks.map(\.index) == [0, 1])
        }
        let another = try Selection.inspect(read([piano + note(67, channel: 4)]))
        #expect(throws: Problem.invalidSelection) { try another.select([try Selection.inspect(read([a])).streams[0].id]) }
    }

    @Test func independentSequencesCannotBeMergedAndDoNotBorrowMetadata() throws {
        let file = try read([piano + key + note(48), piano + tempo + note(72)], format: 2)
        let selection = try Selection.inspect(file)
        #expect(throws: Problem.chooseSequence) { try selection.select() }
        #expect(throws: Problem.chooseSequence) { try selection.select(Set(selection.streams.map(\.id))) }
        for stream in selection.streams {
            let timeline = try selection.select([stream.id])
            #expect(timeline.tracks.map(\.index) == [stream.id.track])
            #expect(timeline.changes.count == 1)
            #expect(timeline.changes[0].sources[0].track == stream.id.track)
            #expect(timeline.usesInitialDefaultTempo == (stream.id.track == 0))
        }
    }

    @Test func keepsSeparateConductorAndPedalOnlyTracksAndExcludesOtherInstruments() throws {
        let delayedTempo: [UInt8] = [60] + tempo.dropFirst()
        let orchestra: [UInt8] = [0, 193, 40] + note(64, channel: 1)
        let file = try read([meter + delayedTempo, piano + note(72), pedal, orchestra])
        let selection = try Selection.inspect(file)
        let selected = try selection.select()
        #expect(selected.tracks.map(\.index) == [1, 2])
        #expect(selected.tracks.last?.events == [file.tracks[2][0]])
        #expect(selected.changes.map(\.tick) == [0, 60])
        #expect(selected.usesInitialDefaultTempo)
        #expect(!selection.suggested.contains(selection.streams[1].id))
        let other = try Selection.inspect(read([orchestra]))
        #expect(throws: Problem.confirmInstrument) { try other.select() }
        let smpte = try Selection.inspect(read([piano + note(72)], division: 0xE3C8)).select()
        #expect(!smpte.usesInitialDefaultTempo)
        #expect(smpte.source.division == .smpte(rate: .dropFrame, ticksPerFrame: 200))
    }

    @Test func bankSelectBecomesActiveOnlyOnProgramChange() throws {
        let initial: [UInt8] = piano + [0, 176, 0, 0, 0, 176, 32, 0] + patch
        for pending: [UInt8] in [[0, 176, 0, 1], [0, 176, 32, 1], [0, 176, 0, 1, 0, 176, 32, 0]] {
            let file = try read([initial + note(60) + pending + note(62)])
            let selection = try Selection.inspect(file)
            let explicit = try selection.select([selection.streams[0].id])
            #expect(explicit.tracks[0].events == Array(file.tracks[0].dropFirst().dropLast()))
            let changed = try Selection.inspect(read([initial + note(60) + pending + patch + note(62)]))
            #expect(throws: Problem.instrumentChanged) { try changed.select([changed.streams[0].id]) }
        }
        for change: [UInt8] in [[0, 192, 4], [0, 192, 80]] {
            let selection = try Selection.inspect(read([initial + note(60) + change + note(62)]))
            #expect(throws: Problem.instrumentChanged) { try selection.select() }
            #expect(throws: Problem.instrumentChanged) { try selection.select([selection.streams[0].id]) }
        }
        let file = try read([piano + patch + note(60) + patch + note(62)])
        let accepted = try Selection.inspect(file).select()
        #expect(accepted.tracks[0].events.count == 6)
    }

    @Test func routingSetupAndCompletedSegmentsRemainSelectable() throws {
        for move: [UInt8] in [[0, 255, 33, 1, 2], [0, 255, 9, 1, 65]] {
            let setup = try Selection.inspect(read([piano + patch + move + note(60)]))
            let setupOnly = try setup.select([setup.streams[0].id])
            #expect(setupOnly.tracks[0].events.map(\.id.index) == [3, 4])
            let segments = try Selection.inspect(read([piano + port + note(60) + move + note(62)]))
            #expect(throws: Problem.chooseInstrument) { try segments.select() }
            for (index, stream) in segments.streams.enumerated() {
                let result = try segments.select([stream.id])
                #expect(result.tracks[0].events.map(\.id.index) == (index == 0 ? [2, 3] : [5, 6]))
            }
        }
    }

    @Test func aReleaseOnAnotherPortCannotCloseAnAttackOnTheOldOne() throws {
        let on: [UInt8] = [0, 144, 60, 90]
        let off: [UInt8] = [1, 128, 60, 10]
        let move: [UInt8] = [0, 255, 33, 1, 2]
        let changed = try Selection.inspect(read([piano + port + on + move + off + note(62)]))
        #expect(throws: Problem.routingChanged) { try changed.select() }
        for stream in changed.streams {
            #expect(throws: Problem.routingChanged) { try changed.select([stream.id]) }
        }
        let back = try Selection.inspect(read([piano + port + on + move + port + off]))
        #expect(try back.select().tracks[0].events.count == 2)
    }

    @Test func percussionAndBankedProgramsAreNeverAutomaticallyClassifiedAsPiano() throws {
        let drum = try Selection.inspect(read([piano + note(60, channel: 9)]))
        #expect(throws: Problem.confirmInstrument) { try drum.select() }
        let bank = try Selection.inspect(read([piano + [0, 176, 0, 1] + patch + note(60)]))
        #expect(throws: Problem.confirmInstrument) { try bank.select() }
    }

    @Test func conflictsInAnyMetadataFamilyKeepBothSourceLocations() throws {
        for declaration in [tempo, meter, key] {
            var changed = declaration
            changed[4] += 1
            let file = try read([declaration, changed + piano + note(64)])
            let selection = try Selection.inspect(file)
            #expect(throws: Problem.conflictingMetadata(file.tracks[0][0].id, file.tracks[1][0].id)) {
                try selection.select()
            }
        }
    }

    @Test func repeatedAndLaterDeclarationsRetainAllIdentities() throws {
        let later: [UInt8] = [30, 255, 81, 3, 15, 66, 64]
        let file = try read([tempo + tempo + later, piano + tempo + note(64)])
        let selected = try Selection.inspect(file).select()
        #expect(selected.changes.map(\.tick) == [0, 30])
        #expect(selected.changes[0].sources == [file.tracks[0][0].id, file.tracks[0][1].id, file.tracks[1][1].id])
        #expect(selected.changes[1].value == .tempo(microsecondsPerQuarter: 1_000_000))
        #expect(!selected.usesInitialDefaultTempo)
    }

    @Test func invalidTimingIsReadableButCannotBecomeAPianoTimeline() throws {
        for meta: [UInt8] in [[81, 3, 0, 0, 0], [88, 4, 0, 2, 24, 8], [88, 4, 4, 255, 24, 8], [88, 4, 4, 2, 24, 0]] {
            let file = try read([[0, 255] + meta, piano + note(60)])
            let selection = try Selection.inspect(file)
            #expect(selection.source.bytes == file.bytes)
            #expect(throws: Problem.invalidMetadata(file.tracks[0][0].id)) { try selection.select() }
        }
        for meta: [UInt8] in [[33, 0], [33, 1, 128]] {
            let file = try read([[0, 255] + meta + note(60)])
            #expect(throws: Problem.invalidMetadata(file.tracks[0][0].id)) { try Selection.inspect(file) }
        }
    }


    @Test func separatePatchesWithEqualNamesAndSharedRouteNeedConfirmation() throws {
        let a = piano + patch + note(60)
        let b = piano + patch + note(67)
        let sameName = try Selection.inspect(read([a, b]))
        #expect(throws: Problem.confirmInstrument) { try sameName.select() }
        let only = try sameName.select([sameName.streams[0].id])
        #expect(only.tracks.map { $0.events.map(\.id.index) } == [[1, 2, 3], [1]])
        let unspecified = try Selection.inspect(read([piano + note(60), piano + note(67)]))
        #expect(throws: Problem.confirmInstrument) { try unspecified.select() }
    }

    @Test func firstPatchOrBankAfterAnAttackDoesNotDescribeTheEarlierSound() throws {
        for late: [UInt8] in [patch, [0, 176, 0, 1], [0, 176, 32, 1]] {
            let selection = try Selection.inspect(read([piano + note(60) + late + note(62)]))
            #expect(throws: Problem.confirmInstrument) { try selection.select() }
            let explicit = try selection.select([selection.streams[0].id])
            #expect(explicit.tracks[0].events.count == 5)
        }
        let explicitThenRepeated = try Selection.inspect(read([piano + patch + note(60) + patch + note(62)]))
        #expect(try explicitThenRepeated.select().tracks[0].events.count == 6)
    }

    @Test func sameChannelDifferentTracksKeepIndependentRolesUntilEvidenceSupportsAMerge() throws {
        let mixed = try Selection.inspect(read([piano + patch + note(60), note(64)]))
        #expect(throws: Problem.confirmInstrument) { try mixed.select() }
        let all = try mixed.select(Set(mixed.streams.map(\.id)))
        #expect(all.tracks.count == 2)
    }


    @Test func changesAtSameTickWithinATrackFollowFileOrder() throws {
        let later: [UInt8] = [0, 255, 81, 3, 15, 66, 64]
        let file = try read([tempo + later + tempo, piano + note(60)])
        let selection = try Selection.inspect(file).select()
        #expect(selection.changes.map(\.sources) == file.tracks[0].prefix(3).map { [$0.id] })
        #expect(selection.changes.last?.value == .tempo(microsecondsPerQuarter: 500_000))
    }

    @Test func onlyPatchesDuringAttacksDetermineTheInstrument() throws {
        let other: [UInt8] = [0, 192, 40]
        let file = try read([piano + other + patch + note(60) + other])
        let selection = try Selection.inspect(file).select()
        #expect(selection.tracks.first?.events.count == 5)
        let customBank: [UInt8] = [0, 176, 0, 112]
        let unknown = try Selection.inspect(read([piano + customBank + other + note(60)]))
        #expect(unknown.suggested.isEmpty)
        #expect(try unknown.select([unknown.streams[0].id]).tracks.count == 1)
    }

    @Test func instrumentNameCanIdentifyAPianoEvenIfTheTrackNamesItsRole() throws {
        let rh: [UInt8] = [0, 255, 3, 2, 82, 72]
        let lh: [UInt8] = [0, 255, 3, 2, 76, 72]
        let instrument: [UInt8] = [0, 255, 4, 5, 80, 105, 97, 110, 111]
        let first = rh + instrument + patch + note(60)
        let second = lh + instrument + note(48)
        let selection = try Selection.inspect(read([first, second]))
        #expect(selection.suggested.count == 2)
        #expect(try selection.select().tracks.count == 2)
    }

    @Test func formatOneTempoStillAppliesFromAnUnselectedSoundingTrack() throws {
        let unrelated: [UInt8] = [0, 193, 40] + note(41, channel: 1) + tempo + key
        let selection = try Selection.inspect(read([piano + patch + note(48), unrelated]))
        let timeline = try selection.select()
        #expect(timeline.changes.map(\.value) == [.tempo(microsecondsPerQuarter: 500_000)])
        #expect(timeline.changes.first?.sources.first?.track == 1)
        #expect(timeline.tracks.map(\.index) == [0])
    }

    @Test func simultaneousTracksCompareTheirLastDeclarationWithoutDependingOnTrackNumber() throws {
        for a in [tempo, meter, key] {
            var b = a
            b[4] += 1
            for pair in [[a + b, b], [b, a + b], [a + b, a + b]] {
                let file = try read([[]] + pair + [piano + note(60)])
                let changes = try Selection.inspect(file).select().changes
                #expect(changes.last?.sources.count == 2)
                let ids = changes.flatMap(\.sources)
                for track in [1, 2] {
                    #expect(ids.filter { $0.track == track } == file.tracks[track].dropLast().map(\.id))
                }
            }
            for pair in [[a + b, a], [a, a + b]] {
                let file = try read([[]] + pair + [piano + note(60)])
                let x = file.tracks[1].dropLast().last!.id
                let y = file.tracks[2].dropLast().last!.id
                #expect(throws: Problem.conflictingMetadata(x, y)) { try Selection.inspect(file).select() }
            }
        }
    }

    @Test func channelPrefixScopesInstrumentNamesAndKeyChangesUntilReplacedOrCleared() throws {
        let zero: [UInt8] = [0, 255, 32, 1, 0]
        let one: [UInt8] = [0, 255, 32, 1, 1]
        let grand: [UInt8] = [0, 255, 4, 5, 80, 105, 97, 110, 111]
        let violin: [UInt8] = [0, 255, 4, 6, 86, 105, 111, 108, 105, 110]
        let otherKey: [UInt8] = [0, 255, 89, 2, 2, 0]
        let names = zero + grand + key + one + violin + otherKey
        let file = try read([names + note(60) + note(67, channel: 1)], format: 0)
        let selection = try Selection.inspect(file)
        #expect(selection.streams.map(\.instrumentNames) == [["piano"], ["violin"]])
        #expect(selection.suggested == [selection.streams[0].id])
        for (i, stream) in selection.streams.enumerated() {
            let only = try selection.select([stream.id])
            #expect(only.changes.flatMap(\.sources) == [file.tracks[0][2 + i * 3].id])
        }
        let clear = try Selection.inspect(read([one + patch + grand + key + note(64)], format: 0))
        #expect(try clear.select().changes.count == 1)
        let other = try Selection.inspect(read([zero + one + grand + note(64)], format: 0))
        #expect(other.selectionIssue == .confirmInstrument)
        for invalid: [UInt8] in [[0, 255, 32, 0], [0, 255, 32, 1, 16]] {
            let file = try read([invalid + note(60)])
            #expect(throws: Problem.invalidMetadata(file.tracks[0][0].id)) { try Selection.inspect(file) }
        }
    }

    @Test func lateOrUnorderedPatchCannotCertifyASharedPiano() throws {
        let other: [UInt8] = [0, 192, 40]
        let tail = piano + note(60) + [10, 192, 40]
        let transient = piano + other + patch + note(60, delay: 1)
        for a in [tail, transient] {
            let selection = try Selection.inspect(read([a, piano + note(67)]))
            #expect(selection.selectionIssue == .confirmInstrument)
        }
        let changes: [UInt8] = [1, 192, 0] + note(60) + other + note(62)
        let ordered = try Selection.inspect(read([piano + patch + changes, [0, 192, 5]]))
        #expect(ordered.streams[0].exclusion == .instrumentChanged)
        #expect(throws: Problem.instrumentChanged) { try ordered.select([ordered.streams[0].id]) }
    }

    @Test func distinctStablePatchesOnOneRouteCanBeSelectedIndividually() throws {
        let a = piano + patch + note(60)
        let b: [UInt8] = [2, 192, 40] + note(72)
        let selection = try Selection.inspect(read([a, b]))
        #expect(selection.streams.map(\.programs) == [[0], [40]])
        for stream in selection.streams {
            let only = try selection.select([stream.id])
            let notes = only.tracks.flatMap(\.events).filter {
                if case let .channel(message) = $0.message { return message.kind == .noteOn }
                return false
            }
            #expect(notes.map(\.id.track) == [stream.id.track])
        }
        #expect(throws: Problem.instrumentChanged) { try selection.select(Set(selection.streams.map(\.id))) }
    }

    @Test func sharedChannelRetainsControlsAndExternalReleaseWithoutImportingOtherNotes() throws {
        let on: [UInt8] = [0, 144, 60, 90]
        let move: [UInt8] = [0, 255, 33, 1, 2]
        let first = piano + port + on + move + note(62)
        let second: [UInt8] = port + pedal + note(71) + [2, 128, 60, 10, 1, 176, 64, 0]
        let selection = try Selection.inspect(read([first, second]))
        let only = try selection.select([selection.streams[0].id])
        #expect(only.tracks.map { $0.events.map(\.id.index) } == [[2], [1, 4, 5]])
        let other = try selection.select([selection.streams[2].id])
        #expect(other.tracks.map { $0.events.map(\.id.index) } == [[1, 2, 3, 5]])
        let silent = try Selection.inspect(read([first, port + [4, 128, 60, 10]]))
        #expect(try silent.select([silent.streams[0].id]).tracks.map(\.index) == [0, 1])
        for cc: UInt8 in [120, 123] {
            let stop: [UInt8] = [1, 176, cc, 0]
            let scan = try Selection.inspect(read([piano + port + on + stop + move + note(62)]))
            #expect(try scan.select([scan.streams[0].id]).tracks[0].events.map(\.id.index) == [2, 3])
        }
    }

    @Test func channelControlsKeepTheirBytesWithoutSelectingABank() throws {
        let controls: [UInt8] = [0, 176, 7, 7, 0, 224, 31, 88, 0, 208, 48] + pedal
        for setup in [controls, controls + patch, patch + controls] {
            let file = try read([piano + setup + note(60, delay: 0)])
            let selected = try Selection.inspect(file).select()
            #expect(selected.tracks[0].events == Array(file.tracks[0].dropFirst().dropLast()))
        }
    }

    @Test func anotherTracksSimultaneousReleaseDoesNotDependOnWhichTrackIsFirst() throws {
        let attack: [UInt8] = piano + [1, 144, 60, 100]
        let release: [UInt8] = note(71) + [0, 128, 60, 12]
        for (i, tracks) in [[attack, release], [release, attack]].enumerated() {
            let scan = try Selection.inspect(read(tracks))
            let first = try scan.select([scan.streams[i].id])
            let other = try scan.select([scan.streams[1 - i].id])
            #expect(first.tracks.count == 2)
            #expect(first.tracks.flatMap(\.events).map(\.tick) == [1, 1])
            #expect(other.tracks.flatMap(\.events).map(\.id.index) == [0, 1])
        }
    }

    @Test func pianoLabelsDoNotBridgeAnUnknownEarlierInstrumentOrTransientBank() throws {
        let late: [UInt8] = piano + [2, 192, 0] + note(64)
        let transient: [UInt8] = [0, 176, 0, 1] + patch + [0, 176, 0, 0] + patch
        for b in [late, piano + transient + note(64, delay: 1)] {
            let scan = try Selection.inspect(read([piano + note(60), b]))
            #expect(scan.selectionIssue == .confirmInstrument)
            #expect(try scan.select(Set(scan.streams.map(\.id))).tracks.count == 2)
        }
    }

    @Test func aChannelPrefixDoesNotSeparateOrderedChangesForOneSelectedChannel() throws {
        let prefix: [UInt8] = [0, 255, 32, 1, 0]
        let otherKey: [UInt8] = [0, 255, 89, 2, 2, 0]
        let file = try read([piano + key + prefix + otherKey + note(60)], format: 0)
        let timeline = try Selection.inspect(file).select()
        #expect(timeline.changes.flatMap(\.sources).map(\.index) == [1, 3])
    }

    @Test func commonMetadataIsRevisedInOrderForEachSelectedChannel() throws {
        let zero: [UInt8] = [0, 255, 32, 1, 0]
        let one: [UInt8] = [0, 255, 32, 1, 1]
        let notes = note(60) + note(61, channel: 1)
        for a in [key, meter] {
            var b = a
            b[4] += 1
            let both = zero + b + one + b
            for (body, indices) in [(a + both, [0, 2, 4]), (zero + a + patch + b, [1, 3]),
                                    (zero + b + one + a + b, [1, 3, 4])] {
                let scan = try Selection.inspect(read([body + notes], format: 0))
                let changes = try scan.select(Set(scan.streams.map(\.id))).changes
                #expect(changes.flatMap(\.sources).map(\.index) == indices)
                for stream in scan.streams {
                    let single = try scan.select([stream.id])
                    #expect(changes.last?.value == single.changes.last?.value)
                }
            }
            let scan = try Selection.inspect(read([a + zero + b + notes], format: 0))
            let events = scan.source.tracks[0]
            #expect(throws: Problem.conflictingMetadata(events[0].id, events[2].id)) {
                try scan.select(Set(scan.streams.map(\.id)))
            }
        }
    }

    @Test func parallelReleaseNeedsAllPossibleOwnersAndNeverTheUnrelatedVoice() throws {
        let on: [UInt8] = [0, 144, 60, 90]
        let next: [UInt8] = [10, 144, 60, 90, 10, 128, 60, 42]
        for status: UInt8 in [128, 144] {
            for prefix in [[UInt8](), note(71)] {
                let off = prefix + [prefix.isEmpty ? 10 : 9, status, 60, 0]
                for tracks in [[on, next, off], [on, off, next]] {
                    let scan = try Selection.inspect(read(tracks))
                    let release = scan.source.tracks[tracks.firstIndex(of: off)!].dropLast().last!
                    let voices = scan.streams.map(\.id).filter { tracks[$0.track] != off }
                    for id in voices {
                        #expect(throws: Problem.ambiguousRelease(release.id)) { try scan.select([id]) }
                    }
                    let both = try scan.select(Set(voices)).tracks.flatMap(\.events)
                    #expect(both.count == 4)
                    #expect(both.filter { $0 == release }.count == 1)
                    let all = try scan.select(Set(scan.streams.map(\.id)))
                    #expect(all.tracks.flatMap(\.events) == scan.source.tracks.flatMap { $0.dropLast() })
                    if let other = scan.streams.first(where: { tracks[$0.id.track] == off }) {
                        let solo = try scan.select([other.id])
                        #expect(solo.tracks.flatMap(\.events) == Array(scan.source.tracks[other.id.track].prefix(2)))
                    }
                }
            }
        }
        // An attack later in the release's own track cannot precede that release.
        let ordered: [UInt8] = [10, 128, 60, 0] + note(60)
        let scan = try Selection.inspect(read([on, ordered]))
        let first = try scan.select([scan.streams[0].id])
        #expect(first.tracks.flatMap(\.events).map(\.tick) == [0, 10])
        let second = try scan.select([scan.streams[1].id])
        #expect(second.tracks.flatMap(\.events).map(\.id.index) == [1, 2])
    }

    @Test func concurrentBankWritesRetainAgreementAndOnlyExplicitChangesResolveConflicts() throws {
        let initial: [UInt8] = [0, 176, 0, 0, 0, 176, 32, 0] + patch
        for field: UInt8 in [0, 32] {
            let custom: [UInt8] = [0, 176, field, 1, 0, 176, 32 - field, 0] + patch
            let change: [UInt8] = [1] + custom.dropFirst()
            let duplicate: [UInt8] = [2] + custom.dropFirst()
            let track = piano + initial + note(60) + change + note(62, delay: 1)
            for pair in [[track, duplicate], [duplicate, track]] {
                let scan = try Selection.inspect(read(pair))
                #expect(scan.selectionIssue == .instrumentChanged)
                #expect(throws: Problem.instrumentChanged) { try scan.select([scan.streams[0].id]) }
            }
            let repeated: [UInt8] = [2, 192, 0] + note(62, delay: 1)
            for writer in [custom, initial] {
                let scan = try Selection.inspect(read([piano + custom + repeated, writer]))
                #expect(scan.selectionIssue == .confirmInstrument)
                #expect(scan.streams[0].programs == [0])
                #expect(try scan.select([scan.streams[0].id]).tracks.count == 2)
            }
            let reset: [UInt8] = [2, 176, field, 0] + patch + note(62, delay: 1)
            let restored = try Selection.inspect(read([piano + custom + reset, initial]))
            #expect(restored.selectionIssue == nil)
            let same = try Selection.inspect(read([piano + initial + repeated, initial]))
            #expect(same.selectionIssue == nil)
        }
    }

    @Test func permutingParallelTracksPreservesEveryStreamSubset() throws {
        struct Observation: Equatable {
            var problem: Problem?
            var releaseTick: UInt64?
            var programs: [Int: Set<UInt8>] = [:]
            var indices: [Int: [Int]] = [:]
            var metadata: [Int: [Int]] = [:]
            var finalKey: MIDIPianoTimeline.Change.Value?
        }
        func inspect(_ tracks: [[UInt8]], order: [Int]) throws -> [Int: Observation] {
            let scan = try Selection.inspect(read([[]] + order.map { tracks[$0] }))
            func original(_ index: Int) -> Int { order[index - 1] }
            var results: [Int: Observation] = [:]
            let ids = scan.streams.map(\.id)
            let available = ids.reduce(0) { $0 | (1 << original($1.track)) }
            // Mask zero is the implicit choice, all other masks are explicit.
            for mask in 0...available where mask & available == mask {
                let subset = Set(ids.filter { mask & (1 << original($0.track)) != 0 })
                var result = Observation()
                for stream in scan.streams {
                    result.programs[original(stream.id.track)] = stream.programs
                }
                do {
                    let timeline = try scan.select(mask == 0 ? nil : subset)
                    for track in timeline.tracks {
                        result.indices[original(track.index)] = track.events.map(\.id.index)
                    }
                    for id in timeline.changes.flatMap(\.sources) {
                        result.metadata[original(id.track), default: []].append(id.index)
                    }
                    result.finalKey = timeline.changes.last?.value
                } catch Problem.ambiguousRelease(let id) {
                    result.releaseTick = scan.source.tracks[id.track][id.index].tick
                } catch let issue as Problem {
                    result.problem = issue
                }
                results[mask] = result
            }
            return results
        }
        let attack: [UInt8] = piano + key + patch + [0, 144, 60, 90]
        let off: [UInt8] = [2, 128, 60, 0]
        let again = piano + key + note(60, delay: 2)
        let release: [UInt8] = piano + note(71) + [1, 144, 60, 0]
        let bank: [UInt8] = [2, 176, 0, 1, 0, 176, 32, 0] + patch
        let different: [UInt8] = [2, 176, 0, 2, 0, 192, 5]
        let first: [UInt8] = piano + key + patch + note(60) + [1, 192, 0] + note(61, delay: 1)
        let actions = [off, again, release, bank, different, [2, 192, 0], [2, 176, 32, 7]]
        let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        for start in [attack, first] {
            for a in actions {
                let pair = [start, a]
                #expect(try inspect(pair, order: [0, 1]) == inspect(pair, order: [1, 0]))
                for b in actions {
                    let tracks = [start, a, b]
                    let expected = try inspect(tracks, order: orders[0])
                    for order in orders.dropFirst() {
                        #expect(try inspect(tracks, order: order) == expected)
                    }
                }
            }
        }
    }

    @Test func commonMetadataConflictsPointToTheFinalChannelDeclarations() throws {
        let zero: [UInt8] = [0, 255, 32, 1, 0]
        let one: [UInt8] = [0, 255, 32, 1, 1]
        let notes = note(60) + note(61, channel: 1)
        let changed: [UInt8] = [0, 255, 89, 2, 3, 1]
        let declarations = zero + key + one + key + zero + changed
        let scan = try Selection.inspect(read([declarations + notes], format: 0))
        let events = scan.source.tracks[0]
        #expect(throws: Problem.conflictingMetadata(events[3].id, events[5].id)) {
            try scan.select(Set(scan.streams.map(\.id)))
        }
    }

    @Test func concurrentWritersDoNotEraseOrderedPatchEvidenceAtAttacks() throws {
        let initial: [UInt8] = [0, 176, 0, 0, 0, 176, 32, 0] + patch
        let previous = piano + initial + note(60)
        let custom: [UInt8] = [1, 176, 0, 1] + patch
        let other: [UInt8] = [2, 176, 0, 1] + patch
        let conflict: [UInt8] = [2, 176, 0, 2] + patch
        let onlyBank: [UInt8] = [2, 176, 0, 1]
        // The local PC has occurred at the attack, regardless of the peer track.
        let ordered = previous + custom + note(62)
        let known = try Selection.inspect(read([ordered, other]))
        #expect(known.streams[0].exclusion == .instrumentChanged)
        // A foreign PC between the two local attacks can change the program.
        let unknown = try Selection.inspect(read([ordered, conflict]))
        #expect(unknown.selectionIssue == .confirmInstrument)
        #expect(try unknown.select([unknown.streams[0].id]).tracks.count == 2)
        // Unordered bank and PC on separate tracks. A later PC applies the
        // now-known pending value, even after the ambiguous middle attack.
        let mid = previous + [1, 192, 0] + note(62, delay: 1)
        let before = try Selection.inspect(read([mid, onlyBank]))
        #expect(before.selectionIssue == .confirmInstrument)
        let after = try Selection.inspect(read([mid + patch + note(64), onlyBank]))
        #expect(after.streams[0].exclusion == .instrumentChanged)
        let change: [UInt8] = [1, 176, 0, 1, 0, 192, 40] + note(62, delay: 1)
        let distinctProgram = try Selection.inspect(read([previous + change, onlyBank + [0, 176, 0, 2]]))
        #expect(distinctProgram.streams[0].programs == [0, 40])
        #expect(distinctProgram.streams[0].exclusion == .instrumentChanged)
    }

    @Test func concurrentOrOrderedPendingBankLeavesTheActiveProgramAlone() throws {
        let initial: [UInt8] = [0, 176, 0, 0, 0, 176, 32, 0] + patch
        let start = piano + initial + note(60)
        for field: UInt8 in [0, 32] {
            for value: UInt8 in [0, 1] {
                let cc: [UInt8] = [1, 176, field, value]
                let peer: [UInt8] = [2, 176, field, value]
                for tracks in [[start + cc + note(62)], [start + note(62, delay: 1), peer],
                               [start + note(62, delay: 2), peer]] {
                    let scan = try Selection.inspect(read(tracks))
                    #expect(scan.streams[0].programs == [0])
                    #expect(scan.selectionIssue == nil)
                }
            }
        }
    }

    @Test func parallelReleaseBeforeAStopCannotConsumeEveryPossibleLaterAttack() throws {
        let off: [UInt8] = [10, 128, 60, 0]
        let later: [UInt8] = note(72) + [19, 128, 60, 0]
        for mode: UInt8 in [120, 123] {
            let start: [UInt8] = [10, 176, mode, 0, 0, 144, 60, 88]
            for tracks in [[start, off, later], [off, start, later]] {
                let scan = try Selection.inspect(read(tracks))
                let owner = try scan.select([scan.streams[0].id])
                let unrelated = try scan.select([scan.streams[1].id])
                let release = scan.source.tracks[2][2]
                #expect(owner.tracks.flatMap(\.events).contains(release))
                #expect(!unrelated.tracks.flatMap(\.events).contains(release))
                let all = try scan.select(Set(scan.streams.map(\.id)))
                #expect(all.tracks.flatMap(\.events) == scan.source.tracks.flatMap { $0.dropLast() })
            }
        }
    }

    @Test func commonMetadataPersistsUntilEachChannelRevisesIt() throws {
        let prefix: [UInt8] = [8, 255, 32, 1, 0]
        let other: [UInt8] = [0, 255, 32, 1, 1]
        let notes = note(60) + note(61, channel: 1, delay: 0)
        for a in [key, meter] {
            var b = a
            b[4] += 1
            let changed = a + notes + prefix + b + notes
            let scan = try Selection.inspect(read([changed], format: 0))
            let first = try scan.select([scan.streams[0].id])
            let second = try scan.select([scan.streams[1].id])
            #expect(first.changes.map(\.tick) == [0, 10])
            #expect(second.changes.map(\.tick) == [0])
            let x = scan.source.tracks[0][0].id
            let y = scan.source.tracks[0][6].id
            #expect(throws: Problem.conflictingMetadata(x, y)) {
                try scan.select(Set(scan.streams.map(\.id)))
            }
            let equal = try Selection.inspect(read([a + notes + prefix + b + other + b + notes], format: 0))
            let both = try equal.select(Set(equal.streams.map(\.id)))
            #expect(both.changes.map(\.tick) == [0, 10])
            #expect(both.changes.flatMap(\.sources).map(\.index) == [0, 6, 8])
        }
    }

    @Test func parallelRevisionsCanChangeBothChannelsOfAnEarlierConductorDeclaration() throws {
        let first = note(60)
        let second = note(62, channel: 1)
        let zero: [UInt8] = [9, 255, 32, 1, 0]
        let one: [UInt8] = [9, 255, 32, 1, 1]
        let changed: [UInt8] = [0, 255, 89, 2, 2, 0]
        let scan = try Selection.inspect(read([key, first + zero + changed, second]))
        let x = scan.source.tracks[0][0].id
        let y = scan.source.tracks[1][3].id
        #expect(throws: Problem.conflictingMetadata(x, y)) {
            try scan.select(Set(scan.streams.map(\.id)))
        }
        let equal = try Selection.inspect(read([key, first + zero + changed, second + one + changed]))
        let timeline = try equal.select(Set(equal.streams.map(\.id)))
        #expect(timeline.changes.map(\.tick) == [0, 10])
        #expect(timeline.changes.last?.sources.map(\.track) == [1, 2])
    }

    @Test func cancellationBeforeEitherStageKeepsTheSourceReusable() async throws {
        let file = try read([piano + note(60)])
        let selection = try Selection.inspect(file)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(throws: CancellationError.self) { try Selection.inspect(file) }
            #expect(throws: CancellationError.self) { try selection.select() }
        }
        await task.value
        #expect(try selection.select().source.bytes == file.bytes)
    }
}
