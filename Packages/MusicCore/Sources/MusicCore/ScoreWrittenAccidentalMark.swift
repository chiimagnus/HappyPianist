/// Auxiliary accidental attached to a note or an ornament, independent of pitch.
public enum ScoreAccidentalMarkAttachment: Equatable, Sendable {
    case note
    case ornament(ScoreNotationSourceID?)
}

public struct ScoreWrittenAccidentalMark: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let attachment: ScoreAccidentalMarkAttachment
    public let accidental: ScoreWrittenAccidental
    public let size: ScoreNoteSize?
    public let parenthesized: Bool
    public let bracketed: Bool
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool

    public init(sourceID: ScoreNotationSourceID?, attachment: ScoreAccidentalMarkAttachment,
                accidental: ScoreWrittenAccidental,
                size: ScoreNoteSize? = nil, parenthesized: Bool = false, bracketed: Bool = false,
                style: ScoreWrittenStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID
        self.attachment = attachment
        self.accidental = accidental
        self.size = size
        self.parenthesized = parenthesized
        self.bracketed = bracketed
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
    }

    public func hasSupportedAttachment(ornamentIDs: Set<ScoreNotationSourceID>) -> Bool {
        switch attachment {
        case .note: true
        case let .ornament(id): id.map(ornamentIDs.contains) ?? false
        }
    }
}
