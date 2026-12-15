import Foundation

/// Unknown/source-only attributes are provenance, never the typed semantic input.
public struct MusicXMLOpaqueAttributes: Equatable, Hashable, Sendable {
    let values: [String: String]
    public init(_ values: [String: String] = [:]) { self.values = values }
    public func sourceValue(for name: String) -> String? { values[name] }
}

public enum MusicXMLPlacement: RawRepresentable, Equatable, Hashable, Sendable {
    case above, below, unsupported(String)
    /// Strict source contexts accept only the two named values.
    public init?(rawValue: String) {
        switch rawValue { case "above": self = .above; case "below": self = .below; default: return nil }
    }
    public var rawValue: String {
        switch self { case .above: "above"; case .below: "below"; case let .unsupported(value): value }
    }
}
public enum MusicXMLHorizontalAlignment: String, Equatable, Hashable, Sendable { case left, center, right }
public enum MusicXMLVerticalAlignment: String, Equatable, Hashable, Sendable { case top, middle, bottom, baseline }
public enum MusicXMLFontStyle: String, Equatable, Hashable, Sendable { case normal, italic }
public enum MusicXMLFontWeight: String, Equatable, Hashable, Sendable { case normal, bold }
public enum MusicXMLTextDirection: String, Equatable, Hashable, Sendable {
    case leftToRight = "ltr", rightToLeft = "rtl", leftToRightOverride = "lro", rightToLeftOverride = "rlo"
}
public enum MusicXMLTextEnclosure: String, Equatable, Hashable, Sendable {
    case rectangle, square, oval, circle, bracket, invertedBracket = "inverted-bracket"
    case triangle, diamond, pentagon, hexagon, heptagon, octagon, nonagon, decagon, none
}
public enum MusicXMLFontSize: Equatable, Hashable, Sendable {
    public enum Relative: String, Equatable, Hashable, Sendable {
        case xxSmall = "xx-small", xSmall = "x-small", small, medium, large
        case xLarge = "x-large", xxLarge = "xx-large"
    }
    case points(Double)
    case relative(Relative)
}
public enum MusicXMLLineType: String, Equatable, Hashable, Sendable { case solid, dashed, dotted, wavy }

/// Coordinates remain in MusicXML tenths. No display-space arithmetic is performed here.
public struct MusicXMLPosition: Equatable, Hashable, Sendable {
    public var defaultX: Double?
    public var defaultY: Double?
    public var relativeX: Double?
    public var relativeY: Double?
    public init(defaultX: Double? = nil, defaultY: Double? = nil,
                relativeX: Double? = nil, relativeY: Double? = nil) {
        self.defaultX = defaultX; self.defaultY = defaultY
        self.relativeX = relativeX; self.relativeY = relativeY
    }
}

/// Typed declarations shared by source text, notes, and line endpoints.
public struct MusicXMLStyle: Equatable, Hashable, Sendable {
    public enum Field: CaseIterable, Hashable, Sendable {
        case defaultX, defaultY, relativeX, relativeY, color, placement, fontFamilies, fontSize, fontStyle, fontWeight, justification, horizontalAlignment, verticalAlignment, enclosure, letterSpacing, lineHeight, rotation, underline, overline, lineThrough, preservesWhitespace, language, textDirection, smuflName, symbolSize
    }

    private struct Value: Equatable, Hashable, Sendable {
        private var explicitDeclarations: Set<Field>
        /// A declared nil resets inheritance. Non-nil programmatic values declare themselves.
        var declaredFields: Set<Field> {
            get { explicitDeclarations.union(valueFields) }
            set { explicitDeclarations = newValue }
        }
        private var valueFields: Set<Field> {
            var result = Set<Field>()
            if position.defaultX != nil { result.insert(.defaultX) }
            if position.defaultY != nil { result.insert(.defaultY) }
            if position.relativeX != nil { result.insert(.relativeX) }
            if position.relativeY != nil { result.insert(.relativeY) }
            if color != nil { result.insert(.color) }
            if placement != nil { result.insert(.placement) }
            if fontFamilies != nil { result.insert(.fontFamilies) }
            if fontSize != nil { result.insert(.fontSize) }
            if fontStyle != nil { result.insert(.fontStyle) }
            if fontWeight != nil { result.insert(.fontWeight) }
            if justification != nil { result.insert(.justification) }
            if horizontalAlignment != nil { result.insert(.horizontalAlignment) }
            if verticalAlignment != nil { result.insert(.verticalAlignment) }
            if enclosure != nil { result.insert(.enclosure) }
            if letterSpacing != nil { result.insert(.letterSpacing) }
            if lineHeight != nil { result.insert(.lineHeight) }
            if rotation != nil { result.insert(.rotation) }
            if underline != nil { result.insert(.underline) }
            if overline != nil { result.insert(.overline) }
            if lineThrough != nil { result.insert(.lineThrough) }
            if preservesWhitespace != nil { result.insert(.preservesWhitespace) }
            if language != nil { result.insert(.language) }
            if textDirection != nil { result.insert(.textDirection) }
            if smuflName != nil { result.insert(.smuflName) }
            if symbolSize != nil { result.insert(.symbolSize) }
            return result
        }
        var position: MusicXMLPosition
        var color: UInt32?
        var placement: MusicXMLPlacement?
        var fontFamilies: [String]?
        var fontSize: MusicXMLFontSize?
        var fontStyle: MusicXMLFontStyle?
        var fontWeight: MusicXMLFontWeight?
        var justification: MusicXMLHorizontalAlignment?
        var horizontalAlignment: MusicXMLHorizontalAlignment?
        var verticalAlignment: MusicXMLVerticalAlignment?
        var enclosure: MusicXMLTextEnclosure?
        var letterSpacing: Double?
        var lineHeight: Double?
        var rotation: Double?
        var underline: Int?
        var overline: Int?
        var lineThrough: Int?
        var preservesWhitespace: Bool?
        var language: String?
        var textDirection: MusicXMLTextDirection?
        var smuflName: String?
        var symbolSize: MusicXMLNoteSize?
        var sourceAttributes: MusicXMLOpaqueAttributes
        init(
            position: MusicXMLPosition = .init(),
            color: UInt32? = nil,
            placement: MusicXMLPlacement? = nil,
            fontFamilies: [String]? = nil,
            fontSize: MusicXMLFontSize? = nil,
            fontStyle: MusicXMLFontStyle? = nil,
            fontWeight: MusicXMLFontWeight? = nil,
            justification: MusicXMLHorizontalAlignment? = nil,
            horizontalAlignment: MusicXMLHorizontalAlignment? = nil,
            verticalAlignment: MusicXMLVerticalAlignment? = nil,
            enclosure: MusicXMLTextEnclosure? = nil,
            letterSpacing: Double? = nil,
            lineHeight: Double? = nil,
            rotation: Double? = nil,
            underline: Int? = nil,
            overline: Int? = nil,
            lineThrough: Int? = nil,
            preservesWhitespace: Bool? = nil,
            language: String? = nil,
            textDirection: MusicXMLTextDirection? = nil,
            smuflName: String? = nil,
            symbolSize: MusicXMLNoteSize? = nil,
            sourceAttributes: MusicXMLOpaqueAttributes = .init(),
            declaredFields: Set<Field> = []
        ) {
            self.position = position
            self.color = color
            self.placement = placement
            self.fontFamilies = fontFamilies
            self.fontSize = fontSize
            self.fontStyle = fontStyle
            self.fontWeight = fontWeight
            self.justification = justification
            self.horizontalAlignment = horizontalAlignment
            self.verticalAlignment = verticalAlignment
            self.enclosure = enclosure
            self.letterSpacing = letterSpacing
            self.lineHeight = lineHeight
            self.rotation = rotation
            self.underline = underline
            self.overline = overline
            self.lineThrough = lineThrough
            self.preservesWhitespace = preservesWhitespace
            self.language = language
            self.textDirection = textDirection
            self.smuflName = smuflName
            self.symbolSize = symbolSize
            self.sourceAttributes = sourceAttributes
            self.explicitDeclarations = declaredFields
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.position == rhs.position
            && lhs.color == rhs.color
            && lhs.placement == rhs.placement
            && lhs.fontFamilies == rhs.fontFamilies
            && lhs.fontSize == rhs.fontSize
            && lhs.fontStyle == rhs.fontStyle
            && lhs.fontWeight == rhs.fontWeight
            && lhs.justification == rhs.justification
            && lhs.horizontalAlignment == rhs.horizontalAlignment
            && lhs.verticalAlignment == rhs.verticalAlignment
            && lhs.enclosure == rhs.enclosure
            && lhs.letterSpacing == rhs.letterSpacing
            && lhs.lineHeight == rhs.lineHeight
            && lhs.rotation == rhs.rotation
            && lhs.underline == rhs.underline
            && lhs.overline == rhs.overline
            && lhs.lineThrough == rhs.lineThrough
            && lhs.preservesWhitespace == rhs.preservesWhitespace
            && lhs.language == rhs.language
            && lhs.textDirection == rhs.textDirection
            && lhs.smuflName == rhs.smuflName
            && lhs.symbolSize == rhs.symbolSize
            && lhs.sourceAttributes == rhs.sourceAttributes
            && lhs.declaredFields == rhs.declaredFields
        }
        func hash(into hasher: inout Hasher) {
            hasher.combine(position)
            hasher.combine(color)
            hasher.combine(placement)
            hasher.combine(fontFamilies)
            hasher.combine(fontSize)
            hasher.combine(fontStyle)
            hasher.combine(fontWeight)
            hasher.combine(justification)
            hasher.combine(horizontalAlignment)
            hasher.combine(verticalAlignment)
            hasher.combine(enclosure)
            hasher.combine(letterSpacing)
            hasher.combine(lineHeight)
            hasher.combine(rotation)
            hasher.combine(underline)
            hasher.combine(overline)
            hasher.combine(lineThrough)
            hasher.combine(preservesWhitespace)
            hasher.combine(language)
            hasher.combine(textDirection)
            hasher.combine(smuflName)
            hasher.combine(symbolSize)
            hasher.combine(sourceAttributes)
            hasher.combine(declaredFields)
        }

        var hasStoredValue: Bool {
            !explicitDeclarations.isEmpty
            || position.defaultX != nil
            || position.defaultY != nil
            || position.relativeX != nil
            || position.relativeY != nil
            || color != nil
            || placement != nil
            || fontFamilies != nil
            || fontSize != nil
            || fontStyle != nil
            || fontWeight != nil
            || justification != nil
            || horizontalAlignment != nil
            || verticalAlignment != nil
            || enclosure != nil
            || letterSpacing != nil
            || lineHeight != nil
            || rotation != nil
            || underline != nil
            || overline != nil
            || lineThrough != nil
            || preservesWhitespace != nil
            || language != nil
            || textDirection != nil
            || smuflName != nil
            || symbolSize != nil
            || !sourceAttributes.values.isEmpty
        }
    }

    // An empty buffer is the all-default value; a populated buffer holds one typed value.
    private var storage: ContiguousArray<Value>
    // Empty storage guarantees defaults; a mutated default may still have storage.
    var hasEmptyStorage: Bool { storage.isEmpty }
    private var value: Value { storage.isEmpty ? .init() : storage[0] }

    private init(_ value: Value) {
        storage = value.hasStoredValue ? [value] : []
    }

    private mutating func ensureValue() {
        if storage.isEmpty { storage.append(.init()) }
    }

    /// A declared nil resets inheritance. Non-nil programmatic values declare themselves.
    public var declaredFields: Set<Field> {
        get { storage.isEmpty ? [] : storage[0].declaredFields }
        set { ensureValue(); storage[0].declaredFields = newValue }
    }
    public var position: MusicXMLPosition {
        get { storage.isEmpty ? .init() : storage[0].position }
        set { ensureValue(); storage[0].position = newValue }
    }
    public var color: UInt32? {
        get { storage.isEmpty ? nil : storage[0].color }
        set { ensureValue(); storage[0].color = newValue }
    }
    public var placement: MusicXMLPlacement? {
        get { storage.isEmpty ? nil : storage[0].placement }
        set { ensureValue(); storage[0].placement = newValue }
    }
    public var fontFamilies: [String]? {
        get { storage.isEmpty ? nil : storage[0].fontFamilies }
        set { ensureValue(); storage[0].fontFamilies = newValue }
    }
    public var fontSize: MusicXMLFontSize? {
        get { storage.isEmpty ? nil : storage[0].fontSize }
        set { ensureValue(); storage[0].fontSize = newValue }
    }
    public var fontStyle: MusicXMLFontStyle? {
        get { storage.isEmpty ? nil : storage[0].fontStyle }
        set { ensureValue(); storage[0].fontStyle = newValue }
    }
    public var fontWeight: MusicXMLFontWeight? {
        get { storage.isEmpty ? nil : storage[0].fontWeight }
        set { ensureValue(); storage[0].fontWeight = newValue }
    }
    public var justification: MusicXMLHorizontalAlignment? {
        get { storage.isEmpty ? nil : storage[0].justification }
        set { ensureValue(); storage[0].justification = newValue }
    }
    public var horizontalAlignment: MusicXMLHorizontalAlignment? {
        get { storage.isEmpty ? nil : storage[0].horizontalAlignment }
        set { ensureValue(); storage[0].horizontalAlignment = newValue }
    }
    public var verticalAlignment: MusicXMLVerticalAlignment? {
        get { storage.isEmpty ? nil : storage[0].verticalAlignment }
        set { ensureValue(); storage[0].verticalAlignment = newValue }
    }
    public var enclosure: MusicXMLTextEnclosure? {
        get { storage.isEmpty ? nil : storage[0].enclosure }
        set { ensureValue(); storage[0].enclosure = newValue }
    }
    public var letterSpacing: Double? {
        get { storage.isEmpty ? nil : storage[0].letterSpacing }
        set { ensureValue(); storage[0].letterSpacing = newValue }
    }
    public var lineHeight: Double? {
        get { storage.isEmpty ? nil : storage[0].lineHeight }
        set { ensureValue(); storage[0].lineHeight = newValue }
    }
    public var rotation: Double? {
        get { storage.isEmpty ? nil : storage[0].rotation }
        set { ensureValue(); storage[0].rotation = newValue }
    }
    public var underline: Int? {
        get { storage.isEmpty ? nil : storage[0].underline }
        set { ensureValue(); storage[0].underline = newValue }
    }
    public var overline: Int? {
        get { storage.isEmpty ? nil : storage[0].overline }
        set { ensureValue(); storage[0].overline = newValue }
    }
    public var lineThrough: Int? {
        get { storage.isEmpty ? nil : storage[0].lineThrough }
        set { ensureValue(); storage[0].lineThrough = newValue }
    }
    public var preservesWhitespace: Bool? {
        get { storage.isEmpty ? nil : storage[0].preservesWhitespace }
        set { ensureValue(); storage[0].preservesWhitespace = newValue }
    }
    public var language: String? {
        get { storage.isEmpty ? nil : storage[0].language }
        set { ensureValue(); storage[0].language = newValue }
    }
    public var textDirection: MusicXMLTextDirection? {
        get { storage.isEmpty ? nil : storage[0].textDirection }
        set { ensureValue(); storage[0].textDirection = newValue }
    }
    public var smuflName: String? {
        get { storage.isEmpty ? nil : storage[0].smuflName }
        set { ensureValue(); storage[0].smuflName = newValue }
    }
    public var symbolSize: MusicXMLNoteSize? {
        get { storage.isEmpty ? nil : storage[0].symbolSize }
        set { ensureValue(); storage[0].symbolSize = newValue }
    }
    public var sourceAttributes: MusicXMLOpaqueAttributes {
        get { storage.isEmpty ? .init() : storage[0].sourceAttributes }
        set { ensureValue(); storage[0].sourceAttributes = newValue }
    }
    public init(
        position: MusicXMLPosition = .init(),
        color: UInt32? = nil,
        placement: MusicXMLPlacement? = nil,
        fontFamilies: [String]? = nil,
        fontSize: MusicXMLFontSize? = nil,
        fontStyle: MusicXMLFontStyle? = nil,
        fontWeight: MusicXMLFontWeight? = nil,
        justification: MusicXMLHorizontalAlignment? = nil,
        horizontalAlignment: MusicXMLHorizontalAlignment? = nil,
        verticalAlignment: MusicXMLVerticalAlignment? = nil,
        enclosure: MusicXMLTextEnclosure? = nil,
        letterSpacing: Double? = nil,
        lineHeight: Double? = nil,
        rotation: Double? = nil,
        underline: Int? = nil,
        overline: Int? = nil,
        lineThrough: Int? = nil,
        preservesWhitespace: Bool? = nil,
        language: String? = nil,
        textDirection: MusicXMLTextDirection? = nil,
        smuflName: String? = nil,
        symbolSize: MusicXMLNoteSize? = nil,
        sourceAttributes: MusicXMLOpaqueAttributes = .init(),
        declaredFields: Set<Field> = []
    ) {
        self.init(Value(
            position: position,
            color: color,
            placement: placement,
            fontFamilies: fontFamilies,
            fontSize: fontSize,
            fontStyle: fontStyle,
            fontWeight: fontWeight,
            justification: justification,
            horizontalAlignment: horizontalAlignment,
            verticalAlignment: verticalAlignment,
            enclosure: enclosure,
            letterSpacing: letterSpacing,
            lineHeight: lineHeight,
            rotation: rotation,
            underline: underline,
            overline: overline,
            lineThrough: lineThrough,
            preservesWhitespace: preservesWhitespace,
            language: language,
            textDirection: textDirection,
            smuflName: smuflName,
            symbolSize: symbolSize,
            sourceAttributes: sourceAttributes,
            declaredFields: declaredFields
        ))
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
    public func hash(into hasher: inout Hasher) { value.hash(into: &hasher) }

    private static let attributeFields: [String: Field] = [
        "default-x": .defaultX,
        "default-y": .defaultY,
        "relative-x": .relativeX,
        "relative-y": .relativeY,
        "color": .color,
        "placement": .placement,
        "font-family": .fontFamilies,
        "font-size": .fontSize,
        "font-style": .fontStyle,
        "font-weight": .fontWeight,
        "justify": .justification,
        "halign": .horizontalAlignment,
        "valign": .verticalAlignment,
        "enclosure": .enclosure,
        "letter-spacing": .letterSpacing,
        "line-height": .lineHeight,
        "rotation": .rotation,
        "underline": .underline,
        "overline": .overline,
        "line-through": .lineThrough,
        "xml:space": .preservesWhitespace,
        "xml:lang": .language,
        "dir": .textDirection,
        "smufl": .smuflName,
        "size": .symbolSize
    ]

    init(attributes: [String: String]) {
        if attributes.isEmpty {
            storage = []
            return
        }
        self = Self(
            position: .init(defaultX: MusicXMLLexical.tenths(attributes["default-x"]),
                defaultY: MusicXMLLexical.tenths(attributes["default-y"]),
                relativeX: MusicXMLLexical.tenths(attributes["relative-x"]),
                relativeY: MusicXMLLexical.tenths(attributes["relative-y"])),
            color: MusicXMLLexical.color(attributes["color"]),
            placement: MusicXMLLexical.xmlToken(attributes["placement"]).flatMap(MusicXMLPlacement.init(rawValue:)),
            fontFamilies: MusicXMLLexical.xmlToken(attributes["font-family"]).map {
                $0.split(separator: ",").map {
                    (MusicXMLLexical.xmlToken(String($0)) ?? "")
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            },
            fontSize: MusicXMLLexical.fontSize(attributes["font-size"]),
            fontStyle: MusicXMLLexical.xmlToken(attributes["font-style"]).flatMap(MusicXMLFontStyle.init(rawValue:)),
            fontWeight: MusicXMLLexical.xmlToken(attributes["font-weight"]).flatMap(MusicXMLFontWeight.init(rawValue:)),
            justification: MusicXMLLexical.xmlToken(attributes["justify"]).flatMap(MusicXMLHorizontalAlignment.init(rawValue:)),
            horizontalAlignment: MusicXMLLexical.xmlToken(attributes["halign"]).flatMap(MusicXMLHorizontalAlignment.init(rawValue:)),
            verticalAlignment: MusicXMLLexical.xmlToken(attributes["valign"]).flatMap(MusicXMLVerticalAlignment.init(rawValue:)),
            enclosure: MusicXMLLexical.xmlToken(attributes["enclosure"]).flatMap(MusicXMLTextEnclosure.init(rawValue:)),
            letterSpacing: MusicXMLLexical.finiteNumber(attributes["letter-spacing"]),
            lineHeight: MusicXMLLexical.finiteNumber(attributes["line-height"]),
            rotation: MusicXMLLexical.finiteNumber(attributes["rotation"]),
            underline: MusicXMLLexical.numberOfLines(attributes["underline"]),
            overline: MusicXMLLexical.numberOfLines(attributes["overline"]),
            lineThrough: MusicXMLLexical.numberOfLines(attributes["line-through"]),
            preservesWhitespace: ["default": false, "preserve": true][MusicXMLLexical.xmlToken(attributes["xml:space"]) ?? ""],
            language: MusicXMLLexical.xmlToken(attributes["xml:lang"]),
            textDirection: MusicXMLLexical.xmlToken(attributes["dir"]).flatMap(MusicXMLTextDirection.init(rawValue:)),
            smuflName: MusicXMLLexical.xmlToken(attributes["smufl"]),
            symbolSize: MusicXMLLexical.xmlToken(attributes["size"]).flatMap(MusicXMLNoteSize.init(rawValue:)),
            sourceAttributes: .init(attributes),
            declaredFields: Set(Self.attributeFields.compactMap { attributes[$0.key] != nil ? $0.value : nil })
        )
    }
}

public struct MusicXMLLineStyle: Equatable, Sendable {
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.style == rhs.style && lhs.lineType == rhs.lineType && lhs.dashLength == rhs.dashLength
            && lhs.spaceLength == rhs.spaceLength && lhs.declaredFields == rhs.declaredFields
    }
    public enum Field: Hashable, Sendable { case lineType, dashLength, spaceLength }
    private var explicitDeclarations: Set<Field>
    public var declaredFields: Set<Field> {
        get {
            var fields = explicitDeclarations
            if lineType != nil { fields.insert(.lineType) }
            if dashLength != nil { fields.insert(.dashLength) }
            if spaceLength != nil { fields.insert(.spaceLength) }
            return fields
        }
        set { explicitDeclarations = newValue }
    }
    public var style: MusicXMLStyle
    public var lineType: MusicXMLLineType?
    public var dashLength: Double?
    public var spaceLength: Double?
    public init(style: MusicXMLStyle = .init(), lineType: MusicXMLLineType? = nil,
                dashLength: Double? = nil, spaceLength: Double? = nil,
                declaredFields: Set<Field> = []) {
        self.style = style; self.lineType = lineType
        self.dashLength = dashLength; self.spaceLength = spaceLength
        self.explicitDeclarations = declaredFields
    }
    init(attributes: [String: String]) {
        self.init(style: .init(attributes: attributes),
                  lineType: MusicXMLLexical.xmlToken(attributes["line-type"]).flatMap(MusicXMLLineType.init(rawValue:)),
                  dashLength: MusicXMLLexical.tenths(attributes["dash-length"]),
                  spaceLength: MusicXMLLexical.tenths(attributes["space-length"]),
                  declaredFields: Set(["line-type": Field.lineType, "dash-length": .dashLength, "space-length": .spaceLength]
                    .compactMap { attributes[$0.key] != nil ? $0.value : nil }))
    }
}

public struct MusicXMLCurveStyle: Equatable, Sendable {
    public var line: MusicXMLLineStyle
    public var isOver: Bool?
    public var controlX: Double?
    public var controlY: Double?
    public var secondControlX: Double?
    public var secondControlY: Double?
    public init(line: MusicXMLLineStyle = .init(), isOver: Bool? = nil,
                controlX: Double? = nil, controlY: Double? = nil,
                secondControlX: Double? = nil, secondControlY: Double? = nil) {
        self.line = line; self.isOver = isOver
        self.controlX = controlX; self.controlY = controlY
        self.secondControlX = secondControlX; self.secondControlY = secondControlY
    }
    init(attributes: [String: String]) {
        self.init(line: .init(attributes: attributes),
            isOver: ["over": true, "under": false][MusicXMLLexical.xmlToken(attributes["orientation"]) ?? ""],
            controlX: MusicXMLLexical.tenths(attributes["bezier-x"]),
            controlY: MusicXMLLexical.tenths(attributes["bezier-y"]),
            secondControlX: MusicXMLLexical.tenths(attributes["bezier-x2"]),
            secondControlY: MusicXMLLexical.tenths(attributes["bezier-y2"]))
    }
}

/// XML Schema lexical decoding is separate from retained source text and playback tolerance.
enum MusicXMLLexical {
    static func trim(_ value: String?) -> String? { value?.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// XML Schema token whitespace is exactly space, tab, LF and CR, not Unicode whitespace.
    static func xmlToken(_ value: String?) -> String? {
        value?.components(separatedBy: CharacterSet(charactersIn: " \t\n\r"))
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
    static func nonempty(_ value: String?) -> String? {
        guard let result = trim(value), !result.isEmpty else { return nil }
        return result
    }
    static func yesNo(_ value: String?) -> Bool? {
        switch xmlToken(value) { case "yes": true; case "no": false; default: nil }
    }
    static func finiteNumber(_ value: String?) -> Double? { tenths(value) }
    static func numberOfLines(_ value: String?) -> Int? {
        guard let number = xmlToken(value).flatMap(Int.init), (0...3).contains(number) else { return nil }
        return number
    }
    static func tenths(_ value: String?) -> Double? {
        guard let token = xmlToken(value), !token.isEmpty,
              token.utf8.allSatisfy({ (48...57).contains($0) || $0 == 43 || $0 == 45 || $0 == 46 }),
              let number = Double(token), number.isFinite else { return nil }
        return number
    }
    static func color(_ value: String?) -> UInt32? {
        guard let value = xmlToken(value), value.first == "#", [7, 9].contains(value.utf8.count),
              value.utf8.dropFirst().allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
              let color = UInt32(value.dropFirst(), radix: 16) else { return nil }
        return value.utf8.count == 7 ? 0xff000000 | color : color
    }
    static func fontSize(_ value: String?) -> MusicXMLFontSize? {
        guard let value = xmlToken(value) else { return nil }
        if let points = finiteNumber(value), points >= 0 { return .points(points) }
        return MusicXMLFontSize.Relative(rawValue: value).map(MusicXMLFontSize.relative)
    }
}
