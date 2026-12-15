/// A figure stack, before its source-order note association and occurrence timing.
public struct MusicXMLFiguredBass: Equatable, Sendable {
    public struct Symbol: Equatable, Sendable {
        public enum Stroke: String, Sendable { case slash, backSlash = "back-slash", vertical }
        public enum Kind: Equatable, Sendable { case text(String), accidental(MusicXMLAccidental), plus, overstrike(Stroke) }
        public let kind: Kind
        public let sourceText: String
        public let style: MusicXMLStyle
        public init(kind: Kind, sourceText: String, style: MusicXMLStyle = .init()) {
            self.kind = kind; self.sourceText = sourceText; self.style = style
        }
        init(element: MusicXMLWrittenElement, isSuffix: Bool) {
            let kind: Kind
            if element.text == "plus" { kind = .plus }
            else if isSuffix, let stroke = Stroke(rawValue: element.text) { kind = .overstrike(stroke) }
            else {
                let accidental = MusicXMLAccidental(token: element.text, attributes: element.attributes)
                kind = accidental.kind == nil ? .text(element.text) : .accidental(accidental)
            }
            self.init(kind: kind, sourceText: element.text, style: .init(attributes: element.attributes))
        }
    }
    public struct Extension: Equatable, Sendable {
        public let role: MusicXMLTextExtension?
        public let style: MusicXMLStyle
        public init(role: MusicXMLTextExtension?, style: MusicXMLStyle = .init()) {
            self.role = role; self.style = style
        }
        init(element: MusicXMLWrittenElement) {
            self.init(role: .init(typeToken: element.attributes["type"]), style: .init(attributes: element.attributes))
        }
    }
    public struct Figure: Equatable, Sendable {
        public let prefix: Symbol?
        public let number: MusicXMLHarmony.Text?
        public let suffix: Symbol?
        public let extensionLine: Extension?
        public let editorial: MusicXMLEditorial?
        public init(prefix: Symbol? = nil, number: MusicXMLHarmony.Text? = nil,
                    suffix: Symbol? = nil, extensionLine: Extension? = nil,
                    editorial: MusicXMLEditorial? = nil) {
            self.prefix = prefix; self.number = number; self.suffix = suffix
            self.extensionLine = extensionLine; self.editorial = editorial
        }
        init(element: MusicXMLWrittenElement, editorial: MusicXMLEditorial?) {
            self.init(prefix: element.children.first { $0.name == "prefix" }.map { Symbol(element: $0, isSuffix: false) },
                number: element.children.first { $0.name == "figure-number" }.map(MusicXMLHarmony.Text.init(element:)),
                suffix: element.children.first { $0.name == "suffix" }.map { Symbol(element: $0, isSuffix: true) },
                extensionLine: element.children.first { $0.name == "extend" }.map(Extension.init(element:)),
                editorial: editorial)
        }
    }
    public let figures: [Figure]
    public let parentheses: Bool?
    public let duration: MusicXMLDecimalQuantity?
    public let isPrintSpacingPreserved: Bool?
    public let hasUnsupportedPrintSpacing: Bool
    public let hasUnsupportedDeclaration: Bool
    public init(figures: [Figure], parentheses: Bool? = nil, duration: MusicXMLDecimalQuantity? = nil,
                isPrintSpacingPreserved: Bool? = nil, hasUnsupportedPrintSpacing: Bool = false,
                hasUnsupportedDeclaration: Bool = false) {
        self.figures = figures; self.parentheses = parentheses; self.duration = duration
        self.isPrintSpacingPreserved = isPrintSpacingPreserved
        self.hasUnsupportedPrintSpacing = hasUnsupportedPrintSpacing
        self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
    }
    init(element: MusicXMLWrittenElement, divisions: MusicXMLDivisions, editorial: [MusicXMLEditorial?]) {
        let children = element.children.filter { $0.name == "figure" }
        let duration = element.children.first { $0.name == "duration" }.map {
            MusicXMLDecimalQuantity(units: MusicXMLLexical.finiteNumber($0.text).flatMap { $0 > 0 ? $0 : nil },
                divisions: divisions, lexicalValue: $0.text)
        }
        let parentheses = MusicXMLLexical.yesNo(element.attributes["parentheses"])
        let spacing = MusicXMLLexical.yesNo(element.attributes["print-spacing"])
        let unsupportedSpacing = element.attributes["print-spacing"] != nil && spacing == nil
        self.init(figures: children.enumerated().map { index, element in
                .init(element: element, editorial: editorial.indices.contains(index) ? editorial[index] : nil)
            }, parentheses: parentheses, duration: duration,
            isPrintSpacingPreserved: spacing, hasUnsupportedPrintSpacing: unsupportedSpacing,
            hasUnsupportedDeclaration: children.isEmpty || (duration != nil && duration?.units == nil)
                || unsupportedSpacing || (element.attributes["parentheses"] != nil && parentheses == nil))
    }
}
