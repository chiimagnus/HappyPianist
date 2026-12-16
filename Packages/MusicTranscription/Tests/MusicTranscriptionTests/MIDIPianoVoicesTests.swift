import MIDIFile
import MusicCore
import MusicTranscription
import Testing

private typealias Voices = MIDIPianoVoices
private typealias Rhythm = MIDIPianoRhythm

private func key(_ fifths: Int, minor: Bool = false, at tick: Int = 0) -> Point {
    (tick, [255, 89, 2, UInt8(truncatingIfNeeded: fifths), minor ? 1 : 0])
}

private func trackName(_ name: String) -> Point {
    (0, [255, 3, UInt8(name.utf8.count)] + Array(name.utf8))
}

private func written(_ tracks: [[Point]]) throws -> Rhythm {
    try Rhythm.infer(from: piano(tracks))
}

private func midi(_ pitch: ScoreWrittenPitch) -> Int {
    let offset = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    return (pitch.octave + 1) * 12 + offset[pitch.step, default: -200] + Int(pitch.alter)
}

private func verify(_ reading: Voices, source: Rhythm) throws {
    #expect(reading.rhythm.timeline.source.bytes == source.timeline.source.bytes)
    #expect(reading.rhythm.timeline.source.tracks == source.timeline.source.tracks)
    #expect(reading.rhythm.timeline.tracks.map(\.events) == source.timeline.tracks.map(\.events))
    #expect(reading.rhythm.measures == source.measures)
    #expect(reading.rhythm.notes == source.notes)
    #expect(reading.rhythm.issues == source.issues)
    try #require(reading.notes.map(\.id) == source.notes.map(\.id))
    var occupied: [Int: Set<Range<Int>>] = [:]
    for (assignment, note) in zip(reading.notes,source.notes) {
        let event = source.timeline.source.tracks[note.id.track][note.id.index]
        guard case let .channel(channel) = event.message else { Issue.record("Missing note-on"); continue }
        #expect(midi(assignment.pitch) == Int(channel.data1))
        #expect(assignment.stream.channel == channel.channel)
        #expect(assignment.stream.track == note.id.track)
        #expect((assignment.voice == nil) == note.fragments.isEmpty)
        if let voice = assignment.voice {
            for fragment in note.fragments {
                occupied[voice, default: []].insert(fragment.startTick..<fragment.endTick)
            }
        }
    }
    for rest in reading.rests {
        let fragment = rest.fragment
        #expect(!fragment.tieFromPrevious && !fragment.tieToNext)
        #expect(occupied[rest.voice, default: []].insert(fragment.startTick..<fragment.endTick).inserted)
    }
    for spans in occupied.values {
        let sorted = spans.sorted { $0.lowerBound < $1.lowerBound }
        for (earlier, later) in zip(sorted, sorted.dropFirst()) { #expect(earlier.upperBound <= later.lowerBound) }
    }
}

struct MIDIPianoVoicesTests {
    @Test(arguments: [false, true], [false, true])
    func reliableSeparationSurvivesCrossings(reverse: Bool, oneTrack: Bool) throws {
        var high = [meter()]
        var low = [Point]()
        for index in 0..<9 {
            let tick = index * 480
            high += note(index == 4 ? 48 : 75, tick, tick + 480)
            low += note(index == 4 ? 76 : 46, tick, tick + 480, channel: oneTrack ? 1 : 0)
        }
        let tracks = reverse ? [low, high] : [high, low]
        let rhythm = try written(oneTrack ? [tracks.flatMap { $0 }] : tracks)
        let reading = try Voices.infer(from: rhythm)
        try verify(reading, source: rhythm)
        for item in reading.notes {
            let upper = oneTrack ? item.stream.channel == 0 : item.stream.track == (reverse ? 1 : 0)
            #expect(item.staff == (upper ? .upper : .lower))
            #expect(item.staffEvidence == .separatedStreams)
        }
        #expect(Set(reading.notes.compactMap(\.voice)).count == 2)
    }

    @Test func labelsAndCorrectionsAreNotHandAssignments() throws {
        let upper = [meter(), trackName("Upper Staff")] + note(43, 0, 480)
        let lower = [trackName("Lower Staff")] + note(73, 0, 480)
        let rhythm = try written([upper,lower])
        let first = try Voices.infer(from: rhythm)
        #expect(first.notes.map(\.staff) == [.upper,.lower])
        #expect(first.notes.allSatisfy { $0.staffEvidence == .staffLabel })
        var config = Voices.Configuration()
        config.staves[first.notes[0].stream] = .lower
        config.corrections[first.notes[1].id] = .init(staff: .upper)
        let revised = try Voices.infer(from: rhythm, configuration: config)
        #expect(revised.notes.map(\.staff) == [.lower,.upper])
        #expect(revised.notes.allSatisfy { $0.staffEvidence == .confirmed })
        try verify(revised, source: rhythm)
    }

    @Test func middleCIsNotAHardBoundary() throws {
        let melody = [UInt8](arrayLiteral: 69, 67, 64, 62, 60, 59, 57)
        var events = [meter()]
        for (index, pitch) in melody.enumerated() {
            events += note(pitch, index * 480, (index + 1) * 480, channel: UInt8(index % 2))
        }
        let rhythm = try written([events])
        let reading = try Voices.infer(from: rhythm)
        try verify(reading, source: rhythm)
        #expect(Set(reading.notes.map(\.staff)) == [.upper])
        #expect(Set(reading.notes.compactMap(\.voice)).count == 1)
        #expect(reading.notes.allSatisfy { $0.staffEvidence == .context })
    }

    @Test func chordsAndIndependentReleasesRemainDistinct() throws {
        let events = [meter()] + note(43, 0, 1920) + note(65, 0, 960)
            + note(69, 0, 480) + note(72, 0, 480) + note(71, 480, 960)
        let rhythm = try written([events])
        let reading = try Voices.infer(from: rhythm)
        try verify(reading, source: rhythm)
        #expect(reading.notes.map(\.staff) == [.lower,.upper,.upper,.upper,.upper])
        let lanes = reading.notes.map(\.voice)
        #expect(Set(lanes).count == 3)
        #expect(lanes[2] == lanes[3] && lanes[2] == lanes[4])
        #expect(reading.rests.count == 2)
        #expect(reading.rests.allSatisfy { $0.fragment.startTick == 2 * Rhythm.ticksPerQuarter })
    }

    @Test func crossStaffChordCanBeConfirmedButOverlapsCannot() throws {
        let rhythm = try written([[meter()] + note(45, 0, 2400) + note(73, 0, 2400) + note(71, 480, 960)])
        var config = Voices.Configuration()
        for note in rhythm.notes.prefix(2) { config.corrections[note.id] = .init(voice: 4) }
        let reading = try Voices.infer(from: rhythm, configuration: config)
        try verify(reading, source: rhythm)
        #expect(reading.notes.prefix(2).map(\.voice) == [4,4])
        #expect(reading.notes.prefix(2).map(\.staff) == [.lower,.upper])
        #expect(reading.notes[2].voice != 4)
        config.corrections[rhythm.notes[2].id] = .init(voice: 4)
        #expect(throws: Voices.Problem.self) { try Voices.infer(from: rhythm, configuration: config) }
    }

    @Test func spellingUsesTheKeyAtAttackAndHoldsAcrossChanges() throws {
        let declarations = [meter(), key(-5), key(4, at: 1920)]
        let rhythm = try written([declarations + note(61, 0, 2400) + note(61, 2400, 2880)])
        let reading = try Voices.infer(from: rhythm)
        try verify(reading, source: rhythm)
        #expect(reading.notes.map(\.pitch.step) == ["D","C"])
        #expect(reading.notes.map(\.pitch.alter) == [-1,1])
        #expect(rhythm.notes.first?.fragments.count == 2)
        #expect(reading.notes[0].keyChangeIndex != reading.notes[1].keyChangeIndex)
    }

    @Test(arguments: Array(-7...7), [false, true])
    func everyKeyAndMIDIPitchIsReversible(fifths: Int, minor: Bool) throws {
        var events = [meter(),key(fifths, minor:minor)]
        for pitch in 0...127 {
            events += note(UInt8(pitch), pitch * 120, (pitch + 1) * 120)
        }
        let rhythm = try written([events])
        let reading = try Voices.infer(from: rhythm)
        try verify(reading, source: rhythm)
        let signature = ScoreKeySignature(fifths: fifths)
        for item in reading.notes {
            if let alternative = item.alternativePitch { #expect(midi(alternative) == midi(item.pitch)) }
            let diatonic = (0..<7).contains { index in
                let step = ["C","D","E","F","G","A","B"][index]
                let base = [0,2,4,5,7,9,11][index]
                return (base + Int(signature.alteration(forStep: step)!) + 12) % 12 == midi(item.pitch) % 12
            }
            if diatonic { #expect(signature.alteration(forStep: item.pitch.step) == item.pitch.alter) }
        }
    }

    @Test func invalidAndStaleCorrectionsAreRejected() throws {
        let rhythm = try written([[meter()] + note(61, 0, 480)])
        let identity = rhythm.notes[0].id
        var config = Voices.Configuration()
        for pitch in [ScoreWrittenPitch(step: "D", octave: 4), .init(step: "X", octave: 4),
                      .init(step: "C", octave: Int.max, alter: 1), .init(step: "C", octave: 4, alter: .nan)] {
            config.corrections[identity] = .init(pitch: pitch)
            #expect(throws: Voices.Problem.self) { try Voices.infer(from: rhythm, configuration: config) }
        }
        config.corrections[identity] = .init(pitch: .init(step: "D", octave: 4, alter: -1))
        let reading = try Voices.infer(from: rhythm, configuration: config)
        #expect(reading.notes[0].pitch.step == "D")
        #expect(reading.notes[0].pitchConfirmed)
        config.corrections[identity] = .init(voice: 0)
        #expect(throws: Voices.Problem.self) { try Voices.infer(from: rhythm, configuration: config) }
        config.corrections = [try #require(rhythm.notes[0].release): .init(staff: .lower)]
        #expect(throws: Voices.Problem.self) { try Voices.infer(from: rhythm, configuration: config) }
    }

    @Test func unknownDurationIsNeverAnEmptyVoiceRest() throws {
        let rhythm = try written([[meter(),(0,[144,41,80])] + note(73, 0, 480)])
        let reading = try Voices.infer(from: rhythm)
        try verify(reading, source: rhythm)
        #expect(reading.notes[0].voice == nil && reading.rests.isEmpty)
    }
}
