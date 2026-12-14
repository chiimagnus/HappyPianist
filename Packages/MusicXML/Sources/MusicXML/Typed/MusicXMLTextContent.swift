import Foundation

/// The shared XML extend type used by lyrics and figured bass.
public enum MusicXMLTextExtension: Equatable, Sendable {
    case start, continuation, stop, automatic

    init?(typeToken: String?) {
        switch MusicXMLLexical.xmlToken(typeToken) {
        case nil: self = .automatic
        case "start": self = .start
        case "continue": self = .continuation
        case "stop": self = .stop
        default: return nil
        }
    }
}

/// Ordered text and accidental declarations used by noteheads and part labels.
public struct MusicXMLNoteheadTextRun: Equatable, Sendable {
    public enum Kind: String, Sendable { case displayText = "display-text", accidentalText = "accidental-text" }
    public let kind: Kind
    public let text: String
    public let style: MusicXMLStyle
    public let accidental: MusicXMLAccidental?

    public init(kind: Kind, text: String, style: MusicXMLStyle = .init(),
                accidental: MusicXMLAccidental? = nil) {
        self.kind = kind
        self.text = text
        self.style = style
        self.accidental = accidental
    }

    init?(element: MusicXMLWrittenElement) {
        guard let kind = Kind(rawValue: element.name) else { return nil }
        self.init(kind: kind, text: element.text, style: .init(attributes: element.attributes),
            accidental: kind == .accidentalText
                ? MusicXMLAccidental(token: element.text, attributes: element.attributes) : nil)
    }
}

public struct MusicXMLNameDisplay: Equatable, Sendable {
    public let isVisible: Bool
    public let runs: [MusicXMLNoteheadTextRun]

    public init(isVisible: Bool, runs: [MusicXMLNoteheadTextRun]) {
        self.isVisible = isVisible
        self.runs = runs
    }

    init(element: MusicXMLWrittenElement, isDisplayContainer: Bool) {
        isVisible = MusicXMLLexical.yesNo(element.attributes["print-object"]) != false
        runs = isDisplayContainer
            ? element.children.compactMap(MusicXMLNoteheadTextRun.init(element:))
            : [.init(kind: .displayText, text: element.text, style: .init(attributes: element.attributes))]
    }

    static func header(_ name: String, in elements: [MusicXMLWrittenElement]) -> Self? {
        if let display = elements.first(where: { $0.name == name + "-display" }) {
            return .init(element: display, isDisplayContainer: true)
        }
        return elements.first(where: { $0.name == name }).map {
            .init(element: $0, isDisplayContainer: false)
        }
    }
}

/// The SDK resolves MusicXML component order and declarations before consumers map underlay.
public struct MusicXMLWrittenLyric: Equatable, Sendable {
    public struct Verse: Equatable, Hashable, Sendable {
        public let number: String?
        public let name: String?
        public init(number: String?, name: String?) { self.number = number; self.name = name }
    }

    public enum Syllabic: String, Sendable { case single, begin, middle, end }
    public typealias Extension = MusicXMLTextExtension

    public struct Component: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case text, elision, syllabic(Syllabic?), extend(Extension?), endLine, endParagraph
            case unsupported(String)
        }
        public let kind: Kind
        public let text: String
        public let style: MusicXMLStyle
        public init(kind: Kind, text: String = "", style: MusicXMLStyle = .init()) {
            self.kind = kind; self.text = text; self.style = style
        }

        init(element: String, text: String, attributes: [String: String]) {
            let kind: Kind
            switch element {
            case "text": kind = .text
            case "elision": kind = .elision
            case "syllabic": kind = .syllabic(Syllabic(rawValue: text))
            case "extend":
                kind = .extend(Extension(typeToken: attributes["type"]))
            case "end-line": kind = .endLine
            case "end-paragraph": kind = .endParagraph
            default: kind = .unsupported(element)
            }
            self.init(kind: kind, text: text, style: .init(attributes: attributes))
        }
    }

    /// Explicit number/name declarations, before the ordinal default and unique aliases.
    public let declaredVerse: Verse
    public var verse: Verse
    public let style: MusicXMLStyle
    public let components: [Component]
    public let initialSyllabic: Syllabic?
    public let finalSyllabic: Syllabic?
    public let isPrintObjectVisible: Bool?
    public let timeOnlyPasses: [Int]?
    public var editorial: MusicXMLEditorial?

    public init(verse: Verse, declaredVerse: Verse? = nil, style: MusicXMLStyle = .init(),
                components: [Component], isPrintObjectVisible: Bool? = nil,
                timeOnlyPasses: [Int]? = nil, editorial: MusicXMLEditorial? = nil) {
        self.declaredVerse = declaredVerse ?? verse
        self.verse = verse
        self.style = style
        self.components = components
        if let first = components.first, case let .syllabic(value) = first.kind {
            initialSyllabic = value
        } else { initialSyllabic = nil }
        let index = components.lastIndex { $0.kind == .elision }.map { $0 + 1 } ?? 0
        if components.indices.contains(index), case let .syllabic(value) = components[index].kind {
            finalSyllabic = value
        } else { finalSyllabic = nil }
        self.isPrintObjectVisible = isPrintObjectVisible
        self.timeOnlyPasses = timeOnlyPasses
        self.editorial = editorial
    }

    init(attributes: [String: String], components: [Component], ordinal: Int,
         timeOnlyPasses: [Int]?, editorial: MusicXMLEditorial? = nil) {
        let name = MusicXMLLexical.xmlToken(attributes["name"])
        let declared = Verse(number: MusicXMLLexical.xmlToken(attributes["number"]), name: name)
        self.init(verse: .init(number: declared.number ?? (name == nil ? String(ordinal + 1) : nil), name: name),
            declaredVerse: declared, style: .init(attributes: attributes), components: components,
            isPrintObjectVisible: MusicXMLLexical.yesNo(attributes["print-object"]),
            timeOnlyPasses: timeOnlyPasses, editorial: editorial)
    }
}
