import MusicTranscription
import Testing

struct MIDIPianoStaffEvidenceTests {
    private func name(_ text: String) -> Point {
        (0, [255, 3, UInt8(text.utf8.count)] + Array(text.utf8))
    }

    @Test(arguments: [false, true], [false, true])
    func equallySupportedRegisterSplitsLeaveTheMiddleAmbiguous(reverse: Bool, equalCenters: Bool) throws {
        let keys: [UInt8] = equalCenters ? [42, 60, 60, 78] : [42, 60, 78]
        let written = keys.enumerated().map { channel, pitch in
            [meter()] + (0..<6).flatMap { index in note(pitch, index * 480, index * 480 + 360, channel: UInt8(channel)) }
        }
        let tracks = reverse ? Array(written.reversed()) : written
        let rhythm = try MIDIPianoRhythm.infer(from: piano(tracks))
        let reading = try MIDIPianoVoices.infer(from: rhythm)
        for item in reading.notes {
            switch keys[Int(item.stream.channel)] {
            case 42:
                #expect(item.staff == .lower && item.staffEvidence == .separatedStreams)
            case 78:
                #expect(item.staff == .upper && item.staffEvidence == .separatedStreams)
            default:
                #expect(item.staffEvidence == .context)
            }
        }
    }

    @Test(arguments: [0, 480], [false, true])
    func knownBassRegisterInformsNearbyUnlabeledNotes(delay: Int, useCorrection: Bool) throws {
        let bass = [meter()] + (useCorrection ? [] : [name("Lower Staff")]) + note(31, 0, 960)
        let unknown = note(57, delay, delay + 480, channel: 1)
        let rhythm = try MIDIPianoRhythm.infer(from: piano([bass, unknown]))
        var configuration = MIDIPianoVoices.Configuration()
        if useCorrection {
            configuration.corrections[rhythm.notes[0].id] = .init(staff: .lower)
        }
        let reading = try MIDIPianoVoices.infer(from: rhythm, configuration: configuration)
        #expect(reading.notes.map(\.staff) == [.lower, .upper])
        #expect(reading.notes[0].staffEvidence == (useCorrection ? .confirmed : .staffLabel))
        #expect(reading.notes[1].staffEvidence == .context)
    }

    @Test(arguments: [false, true])
    func trackNameAliasesAgreeButContradictoryStaffLabelsDoNot(conflict: Bool) throws {
        let events = [meter(), name("Upper Staff"), name("Treble Staff"), name("Piano")]
            + (conflict ? [name("Bass Staff")] : []) + note(43, 0, 480)
        let rhythm = try MIDIPianoRhythm.infer(from: piano([events]))
        let reading = try MIDIPianoVoices.infer(from: rhythm)
        let item = try #require(reading.notes.first)
        #expect(item.staffEvidence == (conflict ? .context : .staffLabel))
        #expect(item.staff == (conflict ? .lower : .upper))
    }
}
