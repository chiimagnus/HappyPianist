import MusicTranscription
import Testing

struct MIDIPianoVoiceContinuityTests {
    @Test(arguments: [false, true])
    func crossStaffChordAllowsContinuationOnEitherStaff(continuesOnUpper: Bool) throws {
        let nextPitch: UInt8 = continuesOnUpper ? 72 : 45
        let events = [meter()] + note(43, 0, 480) + note(74, 0, 480) + note(nextPitch, 480, 960)
        let timeline = try piano([events])
        let rhythm = try MIDIPianoRhythm.infer(from: timeline)
        var configuration = MIDIPianoVoices.Configuration()
        for note in rhythm.notes.prefix(2) { configuration.corrections[note.id] = .init(voice: 4) }
        let reading = try MIDIPianoVoices.infer(from: rhythm, configuration: configuration)
        #expect(reading.notes.map(\.voice) == [4, 4, 4])
        #expect(reading.notes.map(\.staff) == [.lower, .upper, continuesOnUpper ? .upper : .lower])
        #expect(reading.notes.map(\.voiceConfirmed) == [true, true, false])
    }

    @Test(arguments: [128, 129])
    func simultaneousIndependentLinesHaveAnExplicitCapacity(count: Int) throws {
        let events = [meter()] + (0..<count).flatMap { index in
            note(UInt8(index % 128), 0, 480 * (index + 1), channel: UInt8(index / 128))
        }
        let timeline = try piano([events])
        let rhythm = try MIDIPianoRhythm.infer(from: timeline)
        try #require(rhythm.notes.count == count)
        try #require(Set(rhythm.notes.compactMap { $0.fragments.last?.endTick }).count == count)
        if count == 128 {
            let reading = try MIDIPianoVoices.infer(from: rhythm)
            #expect(Set(reading.notes.compactMap(\.voice)) == Set(1...128))
        } else {
            do {
                _ = try MIDIPianoVoices.infer(from: rhythm)
                Issue.record("A 129th simultaneous independent voice was accepted")
            } catch MIDIPianoVoices.Problem.voiceLimit {
                return
            }
        }
    }
}
