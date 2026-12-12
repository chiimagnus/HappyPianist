import Foundation

/// Written MusicXML pitch, independent of a playable MIDI range.
public struct MusicXMLPitch: Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable {
        case c = "C", d = "D", e = "E", f = "F", g = "G", a = "A", b = "B"
    }

    public let step: String
    public var typedStep: Step? { Step(rawValue: step) }
    public let octave: Int
    public let alter: Double
    public let alterToken: String?
    public let accidentalToken: String?

    public init(step: String, octave: Int, alter: Double, alterToken: String? = nil,
                accidentalToken: String? = nil) {
        self.step = step
        self.octave = octave
        self.alter = alter
        self.alterToken = alterToken
        self.accidentalToken = accidentalToken
    }
}
