import Foundation

public struct MusicXMLEndingContent: Equatable, Sendable {
    public enum Role: String, Sendable { case start, stop, discontinue }
    public let role: Role?
    /// Decimal labels remain strings: source ending numbers are not machine integers.
    public let numbers: [String]?
    public let label: String
    public let style: MusicXMLStyle
    public let isPrinted: Bool
    public let systemDisplay: MusicXMLSystemDisplay?
    public let endLength: Double?
    public let textX: Double?
    public let textY: Double?
    public init(role: Role?, numbers: [String]?, label: String,
                style: MusicXMLStyle = .init(), isPrinted: Bool = true,
                systemDisplay: MusicXMLSystemDisplay? = nil, endLength: Double? = nil,
                textX: Double? = nil, textY: Double? = nil) {
        self.role = role; self.numbers = numbers; self.label = label; self.style = style
        self.isPrinted = isPrinted; self.systemDisplay = systemDisplay
        self.endLength = endLength; self.textX = textX; self.textY = textY
    }

    init(element: MusicXMLWrittenElement) {
        let written = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(role: MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(Role.init(rawValue:)),
            numbers: Self.numbers(element.attributes["number"]),
            label: written.isEmpty ? MusicXMLLexical.xmlToken(element.attributes["number"]) ?? "" : written,
            style: .init(attributes: element.attributes), isPrinted: MusicXMLLexical.yesNo(element.attributes["print-object"]) != false,
            systemDisplay: element.attributes["system"].flatMap(MusicXMLSystemDisplay.init(rawValue:)),
            endLength: MusicXMLLexical.tenths(element.attributes["end-length"]),
            textX: MusicXMLLexical.tenths(element.attributes["text-x"]),
            textY: MusicXMLLexical.tenths(element.attributes["text-y"]))
    }

    private static func numbers(_ raw: String?) -> [String]? {
        guard let raw else { return nil }
        let token = MusicXMLLexical.xmlToken(raw) ?? ""
        if token.isEmpty { return [] }
        let values = token.split(separator: ",", omittingEmptySubsequences: false)
            .map { MusicXMLLexical.xmlToken(String($0)) ?? "" }
        guard values.allSatisfy({ value in
            guard let first = value.utf8.first, (49...57).contains(first) else { return false }
            return value.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return nil }
        return Array(Set(values)).sorted()
    }
}

public struct MusicXMLBarlineWavyLine: Equatable, Sendable {
    public let role: MusicXMLNotationRole?
    public let number: Int?
    public let style: MusicXMLLineStyle
    public let isVisible: Bool
    public var symbol: MusicXMLNoteLineSymbol? { style.style.smuflName.flatMap(MusicXMLNoteLineSymbol.init(rawValue:)) }
    public var isValid: Bool {
        role == .continuation && number != nil && (style.style.smuflName == nil || symbol != nil)
    }
    public init(role: MusicXMLNotationRole?, number: Int?, style: MusicXMLLineStyle = .init(), isVisible: Bool = true) {
        self.role = role; self.number = number; self.style = style; self.isVisible = isVisible
    }
    init(element: MusicXMLWrittenElement) {
        var style = MusicXMLLineStyle(attributes: element.attributes)
        style.style.placement = MusicXMLLexical.xmlToken(element.attributes["placement"]).map {
            MusicXMLPlacement(rawValue: $0) ?? .unsupported($0)
        }
        self.init(role: MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(MusicXMLNotationRole.init(rawValue:)),
            number: Int(MusicXMLLexical.xmlToken(element.attributes["number"]) ?? "1").flatMap { (1...16).contains($0) ? $0 : nil },
            style: style, isVisible: MusicXMLLexical.yesNo(element.attributes["print-object"]) != false)
    }
}

/// Typed written boundary content; playback repeats remain independent declarations.
public struct MusicXMLBarlineContent: Equatable, Sendable {
    public enum Location: String, Sendable { case left, middle, right }
    public enum Style: String, CaseIterable, Sendable {
        case regular, dotted, dashed, heavy
        case lightLight = "light-light", lightHeavy = "light-heavy"
        case heavyLight = "heavy-light", heavyHeavy = "heavy-heavy"
        case tick, short, none
    }
    public enum RepeatDirection: String, Sendable { case forward, backward }
    public enum RepeatWing: String, CaseIterable, Sendable {
        case none, straight, curved, doubleStraight = "double-straight", doubleCurved = "double-curved"
    }
    public struct Element: Equatable, Sendable {
        public enum Content: Equatable, Sendable {
            case repeatMark(RepeatDirection?)
            case ending(MusicXMLEndingContent)
            case wavyLine(MusicXMLBarlineWavyLine)
            case symbol(String, MusicXMLStyle)
            case fermata(MusicXMLFermataAppearance)
            case unsupported(String)
        }
        public let sourceOrdinal: Int
        public let content: Content
        public init(sourceOrdinal: Int, content: Content) {
            self.sourceOrdinal = sourceOrdinal; self.content = content
        }
    }
    public let location: Location
    public let style: Style
    public let hasExplicitStyle: Bool
    public let color: UInt32?
    public let repeatDirection: RepeatDirection?
    public let repeatWing: RepeatWing
    public let elements: [Element]
    public let segno: String?
    public let coda: String?

    public init(location: Location = .right, style: Style = .regular, hasExplicitStyle: Bool = false,
                color: UInt32? = nil, repeatDirection: RepeatDirection? = nil,
                repeatWing: RepeatWing = .none, elements: [Element] = [],
                segno: String? = nil, coda: String? = nil) {
        self.location = location; self.style = style; self.hasExplicitStyle = hasExplicitStyle
        self.color = color; self.repeatDirection = repeatDirection; self.repeatWing = repeatWing; self.elements = elements
        self.segno = segno; self.coda = coda
    }

    init(element: MusicXMLWrittenElement) {
        let writtenStyle = element.children.first { $0.name == "bar-style" }
        let repeatElement = element.children.first { $0.name == "repeat" }
        let repeatDirection = MusicXMLLexical.xmlToken(repeatElement?.attributes["direction"]).flatMap(RepeatDirection.init(rawValue:))
        let style = writtenStyle.flatMap { Style(rawValue: $0.text) }
            ?? (repeatDirection == .forward ? .heavyLight : repeatDirection == .backward ? .lightHeavy : .regular)
        let wing = repeatDirection == nil ? nil : MusicXMLLexical.xmlToken(repeatElement?.attributes["winged"])
        self.init(location: Location(rawValue: MusicXMLLexical.xmlToken(element.attributes["location"]) ?? "right") ?? .right,
            style: style, hasExplicitStyle: writtenStyle != nil,
            color: MusicXMLLexical.color(writtenStyle?.attributes["color"]),
            repeatDirection: repeatDirection, repeatWing: wing.flatMap(RepeatWing.init(rawValue:)) ?? .none,
            elements: element.children.enumerated().map { index, child in
                let content: Element.Content
                switch child.name {
                case "repeat": content = .repeatMark(MusicXMLLexical.xmlToken(child.attributes["direction"]).flatMap(RepeatDirection.init(rawValue:)))
                case "ending": content = .ending(.init(element: child))
                case "wavy-line": content = .wavyLine(.init(element: child))
                case "segno", "coda":
                    let name = MusicXMLLexical.xmlToken(child.attributes["smufl"]) ?? child.name
                    content = name.hasPrefix(child.name) ? .symbol(name, .init(attributes: child.attributes)) : .unsupported(child.name)
                case "fermata": content = .fermata(.init(shapeToken: child.text, attributes: child.attributes))
                default: content = .unsupported(child.name)
                }
                return .init(sourceOrdinal: index, content: content)
            },
            segno: element.children.contains(where: { $0.name == "segno" }) ? element.attributes["segno"] : nil,
            coda: element.children.contains(where: { $0.name == "coda" }) ? element.attributes["coda"] : nil)
    }
}
