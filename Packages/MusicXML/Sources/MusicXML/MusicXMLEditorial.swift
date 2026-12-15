import Foundation

/// Editorial declarations and their inherited format state.
public struct MusicXMLEditorial: Equatable, Hashable, Sendable {
    public enum Range: String, Sendable { case single, start, stop }
    public struct Annotation: Equatable, Hashable, Sendable {
        public let text: String
        public let style: MusicXMLStyle
        public let range: Range?
        public let reference: Bool?
        public let parentheses: Bool?
        public let bracket: Bool?
        public let hasParentheses: Bool
        public let hasBracket: Bool
        public let size: MusicXMLNoteSize?
        public let hasSize: Bool
        public let sourceAttributes: MusicXMLOpaqueAttributes
        var attributes: [String: String] { sourceAttributes.values }
        public init(text: String, style: MusicXMLStyle = .init(), range: Range? = nil,
                    reference: Bool? = nil, parentheses: Bool? = nil, bracket: Bool? = nil,
                    size: MusicXMLNoteSize? = nil, hasSize: Bool? = nil,
                    hasParentheses: Bool? = nil, hasBracket: Bool? = nil) {
            self.text = text; self.style = style; self.range = range; self.reference = reference
            self.parentheses = parentheses; self.bracket = bracket; self.size = size
            self.hasParentheses = hasParentheses ?? (parentheses != nil)
            self.hasBracket = hasBracket ?? (bracket != nil)
            self.hasSize = hasSize ?? (size != nil); sourceAttributes = .init()
        }
        init(text: String, attributes: [String: String]) {
            self.text = text; style = .init(attributes: attributes)
            range = MusicXMLLexical.xmlToken(attributes["type"]).flatMap(Range.init(rawValue:))
            reference = MusicXMLLexical.yesNo(attributes["reference"])
            parentheses = MusicXMLLexical.yesNo(attributes["parentheses"])
            bracket = MusicXMLLexical.yesNo(attributes["bracket"])
            hasParentheses = attributes["parentheses"] != nil; hasBracket = attributes["bracket"] != nil
            size = MusicXMLLexical.xmlToken(attributes["size"]).flatMap(MusicXMLNoteSize.init(rawValue:))
            hasSize = attributes["size"] != nil; sourceAttributes = .init(attributes)
        }
    }
    public var footnote: Annotation?
    public var level: Annotation?
    public var inheritedLevels: [Annotation]
    public init(footnote: Annotation? = nil, level: Annotation? = nil, inheritedLevels: [Annotation] = []) {
        self.footnote = footnote; self.level = level; self.inheritedLevels = inheritedLevels
    }
    public var isEmpty: Bool { footnote == nil && level == nil && inheritedLevels.isEmpty }
    public var isReference: Bool { level?.reference == true || inheritedLevels.contains { $0.reference == true } }
    public var parentheses: Bool? {
        (inheritedLevels + [level].compactMap { $0 }).last(where: \.hasParentheses)?.parentheses
    }
    public var bracket: Bool? {
        (inheritedLevels + [level].compactMap { $0 }).last(where: \.hasBracket)?.bracket
    }
    public var size: MusicXMLNoteSize? { (inheritedLevels + [level].compactMap { $0 }).last(where: \.hasSize)?.size }
}

/// An exact source owner in normalized partwise order. The ordinal path is
/// the child-index path of the owner, not a performed occurrence or a tick.
public struct MusicXMLEditorialRecord: Equatable, Sendable {
    public let ownerPath: [String]
    public let childIndices: [Int]
    public let ownerAttributes: [String: String]
    public let sourceMeasureID: MusicXMLMeasureID?
    public let offsetTicks: Int?
    /// Original direction sound declarations, including attributes that do not produce events.
    public let soundDeclarations: [[String: String]]
    public let editorial: MusicXMLEditorial
}

/// Written reference attributes are anchored to their source measure. Unlike
/// effective attributes they must never be restored as state at a jump.
public struct MusicXMLReferenceAttributes: Equatable, Sendable {
    public let sourceMeasureID: MusicXMLMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let editorial: MusicXMLEditorial
    public let meters: [MusicXMLTimeSignatureEvent]
    public let keys: [MusicXMLKeySignatureEvent]
    public let clefs: [MusicXMLClefEvent]
    public let transposes: [MusicXMLTransposeEvent]
    public let layout: [MusicXMLWrittenAttribute]
    public init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int, offsetTicks: Int,
                editorial: MusicXMLEditorial, meters: [MusicXMLTimeSignatureEvent] = [],
                keys: [MusicXMLKeySignatureEvent] = [], clefs: [MusicXMLClefEvent] = [],
                transposes: [MusicXMLTransposeEvent] = [], layout: [MusicXMLWrittenAttribute] = []) {
        self.sourceMeasureID = sourceMeasureID; self.sourceOrdinal = sourceOrdinal; self.offsetTicks = offsetTicks
        self.editorial = editorial; self.meters = meters; self.keys = keys; self.clefs = clefs
        self.transposes = transposes; self.layout = layout
    }
}
