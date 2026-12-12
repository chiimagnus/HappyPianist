/// MusicXML accidental-mark is either note-relative or ornament-relative.
/// It is not the note's sounding or written pitch alteration.
public enum ScoreAccidentalMarkAttachment: Equatable, Sendable {
    case note
    case ornament(ScoreNotationSourceID?)
}

public struct ScoreWrittenAccidentalMark: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let attachment: ScoreAccidentalMarkAttachment
    public let accidental: ScoreWrittenAccidental
    public let placementToken: String?
    public let size: ScoreNoteSize?
    public let parenthesized: Bool
    public let bracketed: Bool
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool

    public var colorToken: String? { attributes["color"] }

    public func hasSupportedAttachment(ornamentIDs: Set<ScoreNotationSourceID>) -> Bool {
        switch attachment {
        case .note: true
        case let .ornament(id): id.map(ornamentIDs.contains) ?? false
        }
    }
}

extension ScorePerformanceNotation {
    public var writtenAccidentalMark: ScoreWrittenAccidentalMark? {
        guard kind == .accidentalMark, let attachment = accidentalMarkAttachment,
              let textToken, placementToken == nil || placementToken == "above" || placementToken == "below",
              [nil, "yes", "no"].contains(attributes["parentheses"]),
              [nil, "yes", "no"].contains(attributes["bracket"]) else { return nil }
        guard let accidental = ScoreWrittenAccidental(sourceToken: textToken, alter: 0,
            smuflName: attributes["smufl"]) else { return nil }
        let size = (attributes["size"] ?? editorial?.displayAttributes["size"]).flatMap(ScoreNoteSize.init(writtenToken:))
        guard attributes["size"] == nil || size != nil else { return nil }
        return .init(sourceID: sourceID, attachment: attachment, accidental: accidental,
            placementToken: placementToken, size: size,
            parenthesized: (attributes["parentheses"] ?? editorial?.displayAttributes["parentheses"]) == "yes",
            bracketed: (attributes["bracket"] ?? editorial?.displayAttributes["bracket"]) == "yes", attributes: attributes,
            isPrintObjectVisible: isPrintObjectVisible)
    }
}
