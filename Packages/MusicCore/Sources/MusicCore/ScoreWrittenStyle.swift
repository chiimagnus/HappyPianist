/// Written geometry and typography, independent of any interchange syntax.
/// Position and line distances use tenths of a staff space; renderers perform
/// their own coordinate conversion at the point where geometry is assembled.
public struct ScoreWrittenPosition: Equatable, Hashable, Sendable {
    public var defaultX: Double?
    public var defaultY: Double?
    public var relativeX: Double?
    public var relativeY: Double?

    public init(defaultX: Double? = nil, defaultY: Double? = nil,
                relativeX: Double? = nil, relativeY: Double? = nil) {
        self.defaultX = defaultX
        self.defaultY = defaultY
        self.relativeX = relativeX
        self.relativeY = relativeY
    }
}

public enum ScoreSystemDisplay: Equatable, Hashable, Sendable { case onlyTop, onlyBottom, alsoTop, alsoBottom }

public enum ScorePlacement: Equatable, Hashable, Sendable {
    case above, below
    case unsupported(String)
}
public enum ScoreHorizontalAlignment: String, Equatable, Hashable, Sendable { case left, center, right }
public enum ScoreVerticalAlignment: String, Equatable, Hashable, Sendable { case top, middle, bottom, baseline }
public enum ScoreFontStyle: String, Equatable, Hashable, Sendable { case normal, italic }
public enum ScoreFontWeight: String, Equatable, Hashable, Sendable { case normal, bold }
public enum ScoreTextDirection: String, Equatable, Hashable, Sendable {
    case leftToRight, rightToLeft, leftToRightOverride, rightToLeftOverride
}
public enum ScoreTextEnclosure: String, Equatable, Hashable, Sendable {
    case rectangle, square, oval, circle, bracket, invertedBracket
    case triangle, diamond, pentagon, hexagon, heptagon, octagon, nonagon, decagon, none
}
public enum ScoreFontSize: Equatable, Hashable, Sendable {
    public enum Relative: String, Equatable, Hashable, Sendable {
        case xxSmall, xSmall, small, medium, large, xLarge, xxLarge
    }
    case points(Double)
    case relative(Relative)
}

/// Visual facts used by the notation engine, including explicit unknown
/// placement and reset states. Original format syntax stays with the source document.
public struct ScoreWrittenStyle: Equatable, Hashable, Sendable {
    public enum Field: Equatable, Hashable, Sendable {
        case defaultX, defaultY, relativeX, relativeY, color, placement, fontFamilies, fontSize, fontStyle, fontWeight, justification, horizontalAlignment, verticalAlignment, enclosure, letterSpacing, lineHeight, rotation, underline, overline, lineThrough, preservesWhitespace, language, textDirection, symbolSize, smuflName
    }

    private struct Value: Equatable, Hashable, Sendable {
        private var explicitFields: Set<Field>
        /// A declared nil resets inheritance; an absent field leaves it unchanged.
        var declaredFields: Set<Field> {
            get {
                var result = explicitFields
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
                if symbolSize != nil { result.insert(.symbolSize) }
                if smuflName != nil { result.insert(.smuflName) }
                return result
            }
            set { explicitFields = newValue }
        }
        var position: ScoreWrittenPosition
        /// Unpremultiplied ARGB: bits 24...31 alpha, 16...23 red, 8...15 green, 0...7 blue.
        /// An opaque RGB color has alpha 255. A declared nil resets inherited color.
        var color: UInt32?
        var placement: ScorePlacement?
        var fontFamilies: [String]?
        var fontSize: ScoreFontSize?
        var fontStyle: ScoreFontStyle?
        var fontWeight: ScoreFontWeight?
        var justification: ScoreHorizontalAlignment?
        var horizontalAlignment: ScoreHorizontalAlignment?
        var verticalAlignment: ScoreVerticalAlignment?
        var enclosure: ScoreTextEnclosure?
        var letterSpacing: Double?
        var lineHeight: Double?
        var rotation: Double?
        var underline: Int?
        var overline: Int?
        var lineThrough: Int?
        var preservesWhitespace: Bool?
        var language: String?
        var textDirection: ScoreTextDirection?
        var symbolSize: ScoreNoteSize?
        var smuflName: String?

        init(position: ScoreWrittenPosition = .init(), color: UInt32? = nil,
                    placement: ScorePlacement? = nil, fontFamilies: [String]? = nil,
                    fontSize: ScoreFontSize? = nil, fontStyle: ScoreFontStyle? = nil,
                    fontWeight: ScoreFontWeight? = nil,
                    justification: ScoreHorizontalAlignment? = nil,
                    horizontalAlignment: ScoreHorizontalAlignment? = nil,
                    verticalAlignment: ScoreVerticalAlignment? = nil,
                    enclosure: ScoreTextEnclosure? = nil,
                    letterSpacing: Double? = nil, lineHeight: Double? = nil,
                    rotation: Double? = nil, underline: Int? = nil, overline: Int? = nil,
                    lineThrough: Int? = nil, preservesWhitespace: Bool? = nil,
                    language: String? = nil, textDirection: ScoreTextDirection? = nil,
                    symbolSize: ScoreNoteSize? = nil, smuflName: String? = nil,
                    declaredFields: Set<Field> = []) {
            self.explicitFields = declaredFields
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
            self.symbolSize = symbolSize
            self.smuflName = smuflName
        }

        var isEmpty: Bool { self == Self() }

        func merging(_ explicit: Self) -> Self {
            let incomingFields = explicit.declaredFields
            func value<T>(_ field: Field, _ incoming: T?, _ existing: T?) -> T? {
                incomingFields.contains(field) ? incoming : existing
            }
            return .init(position: .init(
                    defaultX: value(.defaultX, explicit.position.defaultX, position.defaultX),
                    defaultY: value(.defaultY, explicit.position.defaultY, position.defaultY),
                    relativeX: value(.relativeX, explicit.position.relativeX, position.relativeX),
                    relativeY: value(.relativeY, explicit.position.relativeY, position.relativeY)),
                  color: value(.color, explicit.color, color),
                  placement: value(.placement, explicit.placement, placement),
                  fontFamilies: value(.fontFamilies, explicit.fontFamilies, fontFamilies),
                  fontSize: value(.fontSize, explicit.fontSize, fontSize),
                  fontStyle: value(.fontStyle, explicit.fontStyle, fontStyle),
                  fontWeight: value(.fontWeight, explicit.fontWeight, fontWeight),
                  justification: value(.justification, explicit.justification, justification),
                  horizontalAlignment: value(.horizontalAlignment, explicit.horizontalAlignment, horizontalAlignment),
                  verticalAlignment: value(.verticalAlignment, explicit.verticalAlignment, verticalAlignment),
                  enclosure: value(.enclosure, explicit.enclosure, enclosure),
                  letterSpacing: value(.letterSpacing, explicit.letterSpacing, letterSpacing),
                  lineHeight: value(.lineHeight, explicit.lineHeight, lineHeight),
                  rotation: value(.rotation, explicit.rotation, rotation),
                  underline: value(.underline, explicit.underline, underline),
                  overline: value(.overline, explicit.overline, overline),
                  lineThrough: value(.lineThrough, explicit.lineThrough, lineThrough),
                  preservesWhitespace: value(.preservesWhitespace, explicit.preservesWhitespace, preservesWhitespace),
                  language: value(.language, explicit.language, language),
                  textDirection: value(.textDirection, explicit.textDirection, textDirection),
                  symbolSize: value(.symbolSize, explicit.symbolSize, symbolSize),
                  smuflName: value(.smuflName, explicit.smuflName, smuflName),
                  declaredFields: declaredFields.union(incomingFields))
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.declaredFields == rhs.declaredFields && lhs.position == rhs.position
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
                && lhs.symbolSize == rhs.symbolSize
                && lhs.smuflName == rhs.smuflName
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(declaredFields)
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
            hasher.combine(symbolSize)
            hasher.combine(smuflName)
        }

        var hasStoredValue: Bool {
            !explicitFields.isEmpty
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
            || symbolSize != nil
            || smuflName != nil
        }
    }

    // An empty buffer is the all-default value; a populated buffer holds one typed value.
    private var storage: ContiguousArray<Value>
    private var value: Value { storage.isEmpty ? .init() : storage[0] }

    private init(_ value: Value) {
        storage = value.hasStoredValue ? [value] : []
    }

    private mutating func ensureValue() {
        if storage.isEmpty { storage.append(.init()) }
    }

    /// A declared nil resets inheritance; an absent field leaves it unchanged.
    public var declaredFields: Set<Field> {
        get { value.declaredFields }
        set { ensureValue(); storage[0].declaredFields = newValue }
    }
    public var position: ScoreWrittenPosition {
        get { storage.isEmpty ? .init() : storage[0].position }
        set { ensureValue(); storage[0].position = newValue }
    }
    /// Unpremultiplied ARGB: bits 24...31 alpha, 16...23 red, 8...15 green, 0...7 blue.
    /// An opaque RGB color has alpha 255. A declared nil resets inherited color.
    public var color: UInt32? {
        get { storage.isEmpty ? nil : storage[0].color }
        set { ensureValue(); storage[0].color = newValue }
    }
    public var placement: ScorePlacement? {
        get { storage.isEmpty ? nil : storage[0].placement }
        set { ensureValue(); storage[0].placement = newValue }
    }
    public var fontFamilies: [String]? {
        get { storage.isEmpty ? nil : storage[0].fontFamilies }
        set { ensureValue(); storage[0].fontFamilies = newValue }
    }
    public var fontSize: ScoreFontSize? {
        get { storage.isEmpty ? nil : storage[0].fontSize }
        set { ensureValue(); storage[0].fontSize = newValue }
    }
    public var fontStyle: ScoreFontStyle? {
        get { storage.isEmpty ? nil : storage[0].fontStyle }
        set { ensureValue(); storage[0].fontStyle = newValue }
    }
    public var fontWeight: ScoreFontWeight? {
        get { storage.isEmpty ? nil : storage[0].fontWeight }
        set { ensureValue(); storage[0].fontWeight = newValue }
    }
    public var justification: ScoreHorizontalAlignment? {
        get { storage.isEmpty ? nil : storage[0].justification }
        set { ensureValue(); storage[0].justification = newValue }
    }
    public var horizontalAlignment: ScoreHorizontalAlignment? {
        get { storage.isEmpty ? nil : storage[0].horizontalAlignment }
        set { ensureValue(); storage[0].horizontalAlignment = newValue }
    }
    public var verticalAlignment: ScoreVerticalAlignment? {
        get { storage.isEmpty ? nil : storage[0].verticalAlignment }
        set { ensureValue(); storage[0].verticalAlignment = newValue }
    }
    public var enclosure: ScoreTextEnclosure? {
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
    public var textDirection: ScoreTextDirection? {
        get { storage.isEmpty ? nil : storage[0].textDirection }
        set { ensureValue(); storage[0].textDirection = newValue }
    }
    public var symbolSize: ScoreNoteSize? {
        get { storage.isEmpty ? nil : storage[0].symbolSize }
        set { ensureValue(); storage[0].symbolSize = newValue }
    }
    public var smuflName: String? {
        get { storage.isEmpty ? nil : storage[0].smuflName }
        set { ensureValue(); storage[0].smuflName = newValue }
    }

    public init() {
        storage = []
    }

    public init(position: ScoreWrittenPosition = .init(), color: UInt32? = nil,
                placement: ScorePlacement? = nil, fontFamilies: [String]? = nil,
                fontSize: ScoreFontSize? = nil, fontStyle: ScoreFontStyle? = nil,
                fontWeight: ScoreFontWeight? = nil,
                justification: ScoreHorizontalAlignment? = nil,
                horizontalAlignment: ScoreHorizontalAlignment? = nil,
                verticalAlignment: ScoreVerticalAlignment? = nil,
                enclosure: ScoreTextEnclosure? = nil,
                letterSpacing: Double? = nil, lineHeight: Double? = nil,
                rotation: Double? = nil, underline: Int? = nil, overline: Int? = nil,
                lineThrough: Int? = nil, preservesWhitespace: Bool? = nil,
                language: String? = nil, textDirection: ScoreTextDirection? = nil,
                symbolSize: ScoreNoteSize? = nil, smuflName: String? = nil,
                declaredFields: Set<Field> = []) {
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
            symbolSize: symbolSize,
            smuflName: smuflName,
            declaredFields: declaredFields
        ))
    }

    public var isEmpty: Bool { value.isEmpty }

    public func merging(_ explicit: Self) -> Self {
        Self(value.merging(explicit.value))
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
    public func hash(into hasher: inout Hasher) { value.hash(into: &hasher) }
}

public struct ScoreLineAppearance: Equatable, Sendable {
    public enum Field: Equatable, Hashable, Sendable { case lineType, width, dashLength, spaceLength }
    private var explicitFields: Set<Field>
    public var declaredFields: Set<Field> {
        get {
            var result = explicitFields
            if lineType != nil { result.insert(.lineType) }
            if width != nil { result.insert(.width) }
            if dashLength != nil { result.insert(.dashLength) }
            if spaceLength != nil { result.insert(.spaceLength) }
            return result
        }
        set { explicitFields = newValue }
    }
    public var style: ScoreWrittenStyle
    public var lineType: ScoreWrittenLineType?
    public var width: Double?
    public var dashLength: Double?
    public var spaceLength: Double?

    public init(style: ScoreWrittenStyle = .init(), lineType: ScoreWrittenLineType? = nil,
                width: Double? = nil, dashLength: Double? = nil, spaceLength: Double? = nil,
                declaredFields: Set<Field> = []) {
        self.explicitFields = declaredFields
        self.style = style
        self.lineType = lineType
        self.width = width
        self.dashLength = dashLength
        self.spaceLength = spaceLength
    }

    public func merging(_ explicit: Self) -> Self {
        let incomingFields = explicit.declaredFields
        return .init(style: style.merging(explicit.style),
              lineType: incomingFields.contains(.lineType) ? explicit.lineType : lineType,
              width: incomingFields.contains(.width) ? explicit.width : width,
              dashLength: incomingFields.contains(.dashLength) ? explicit.dashLength : dashLength,
              spaceLength: incomingFields.contains(.spaceLength) ? explicit.spaceLength : spaceLength,
              declaredFields: declaredFields.union(incomingFields))
    }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.declaredFields == rhs.declaredFields && lhs.style == rhs.style
            && lhs.lineType == rhs.lineType && lhs.width == rhs.width
            && lhs.dashLength == rhs.dashLength && lhs.spaceLength == rhs.spaceLength
    }
}

public struct ScoreCurveAppearance: Equatable, Sendable {
    public var line: ScoreLineAppearance
    public var isOver: Bool?
    public var controlX: Double?
    public var controlY: Double?
    public var secondControlX: Double?
    public var secondControlY: Double?

    public init(line: ScoreLineAppearance = .init(), isOver: Bool? = nil,
                controlX: Double? = nil, controlY: Double? = nil,
                secondControlX: Double? = nil, secondControlY: Double? = nil) {
        self.line = line
        self.isOver = isOver
        self.controlX = controlX
        self.controlY = controlY
        self.secondControlX = secondControlX
        self.secondControlY = secondControlY
    }
}
