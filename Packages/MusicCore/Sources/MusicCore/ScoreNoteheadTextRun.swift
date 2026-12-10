/// A single ordered written text or accidental inside a notehead.
/// Preserve the original character data and formatting attributes; neither
/// changes the sounding pitch or the performed rhythm.
public struct ScoreNoteheadTextRun: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case displayText = "display-text"
        case accidentalText = "accidental-text"
    }

    public let kind: Kind
    public let text: String
    public let attributes: [String: String]

    public var writtenAccidental: ScoreWrittenAccidental? {
        guard kind == .accidentalText else { return nil }
        return ScoreWrittenAccidental(sourceToken: text, alter: 0, smuflName: attributes["smufl"])
    }

    public init(kind: Kind, text: String, attributes: [String: String] = [:]) {
        self.kind = kind
        self.text = text
        self.attributes = attributes
    }
}
