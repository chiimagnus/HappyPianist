/// Ordered written text or a resolved accidental inside a notehead.
public struct ScoreNoteheadTextRun: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case displayText = "display-text"
        case accidentalText = "accidental-text"
    }

    public let kind: Kind
    public let text: String
    public let style: ScoreWrittenStyle
    public let writtenAccidental: ScoreWrittenAccidental?

    public init(kind: Kind, text: String, style: ScoreWrittenStyle = .init(),
                writtenAccidental: ScoreWrittenAccidental? = nil) {
        self.kind = kind
        self.text = text
        self.style = style
        self.writtenAccidental = writtenAccidental
    }
}
