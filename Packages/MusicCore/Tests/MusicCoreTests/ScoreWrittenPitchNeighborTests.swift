import Foundation
import MusicCore
import Testing

@Suite struct ScoreWrittenPitchNeighborTests {
    @Test func diatonicNeighborsTransposeAcrossEveryMIDIOctaveAndAccidental() {
        let neighborsAtOctaveFour: [(step: String, lower: Int, upper: Int)] = [
            ("C", 59, 62), ("D", 60, 64), ("E", 62, 65), ("F", 64, 67),
            ("G", 65, 69), ("A", 67, 71), ("B", 69, 72),
        ]
        for entry in neighborsAtOctaveFour {
            for octave in -2 ... 10 {
                for alter in -2 ... 2 {
                    for sourceAlter in [-2.0, 0, 0.5, 2] {
                        let pitch = ScoreWrittenPitch(
                            step: entry.step.lowercased(), octave: octave,
                            alter: sourceAlter, accidentalToken: "unrelated"
                        )
                        let expectedLower = entry.lower + (octave - 4) * 12 + alter
                        let expectedUpper = entry.upper + (octave - 4) * 12 + alter
                        #expect(pitch.neighboringMIDIPitch(direction: .lower, alter: alter)
                            == ((0 ... 127).contains(expectedLower) ? expectedLower : nil))
                        #expect(pitch.neighboringMIDIPitch(direction: .upper, alter: alter)
                            == ((0 ... 127).contains(expectedUpper) ? expectedUpper : nil))
                    }
                }
            }
        }
    }

    @Test func octaveCrossingsAndMIDIEndpointsAreExact() {
        #expect(ScoreWrittenPitch(step: "B", octave: 3).neighboringMIDIPitch(direction: .upper, alter: 0) == 60)
        #expect(ScoreWrittenPitch(step: "C", octave: 4).neighboringMIDIPitch(direction: .lower, alter: 0) == 59)
        #expect(ScoreWrittenPitch(step: "B", octave: -2).neighboringMIDIPitch(direction: .upper, alter: 0) == 0)
        #expect(ScoreWrittenPitch(step: "C", octave: -1).neighboringMIDIPitch(direction: .lower, alter: 0) == nil)
        #expect(ScoreWrittenPitch(step: "C", octave: -1).neighboringMIDIPitch(direction: .lower, alter: 1) == 0)
        #expect(ScoreWrittenPitch(step: "F", octave: 9).neighboringMIDIPitch(direction: .upper, alter: 0) == 127)
        #expect(ScoreWrittenPitch(step: "G", octave: 9).neighboringMIDIPitch(direction: .upper, alter: 0) == nil)
        #expect(ScoreWrittenPitch(step: "G", octave: 9).neighboringMIDIPitch(direction: .upper, alter: -2) == 127)
    }

    @Test func invalidStepsDoNotInventAPitch() {
        for step in ["", "H", "C#", "do", " C", "C ", "♭"] {
            let pitch = ScoreWrittenPitch(step: step, octave: 4)
            #expect(pitch.neighboringMIDIPitch(direction: .upper, alter: 0) == nil)
            #expect(pitch.neighboringMIDIPitch(direction: .lower, alter: 0) == nil)
        }
    }

    @Test func decodedLowercaseStepKeepsExistingCaseInsensitiveResolution() throws {
        let pitch = try JSONDecoder().decode(
            ScoreWrittenPitch.self,
            from: Data(#"{"step":"b","octave":3,"alter":0,"accidentalToken":null}"#.utf8)
        )
        #expect(pitch.step == "b")
        #expect(pitch.neighboringMIDIPitch(direction: .upper, alter: 0) == 60)
    }
}
