import Foundation

public struct MusicXMLNumberLevel: Equatable, Hashable, Sendable {
    public let value: Int?
    /// Original lexical provenance; typed constructors choose matching labels from the current value.
    public let rawValue: String?
    public var isPresent: Bool { value != nil || rawValue != nil }
    public var isValid: Bool { value.map { (1...16).contains($0) } ?? !isPresent }
    public init(value: Int?, rawValue: String? = nil) { self.value = value; self.rawValue = rawValue }
    init(_ token: String?) { self.init(value: MusicXMLLexical.xmlToken(token).flatMap(Int.init), rawValue: token) }
    public func effective(default defaultValue: Int?) -> Int? { isPresent ? value : defaultValue }
}
public enum MusicXMLCurveRole: String, Equatable, Sendable {
    case start, stop, continuation = "continue", letRing = "let-ring"
}
public enum MusicXMLPlaybackCurveRole: String, Equatable, Sendable { case start, stop, continuation = "continue" }
public enum MusicXMLTieSourceElement: String, Equatable, Sendable { case sound = "tie", notation = "tied" }

public struct MusicXMLTie: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let sourceElement: MusicXMLTieSourceElement
    public let role: MusicXMLCurveRole?
    public let numberLevel: MusicXMLNumberLevel
    /// Nil is absent; an empty or whitespace value is still an explicit attribute.
    public let timeOnly: String?
    public var hasTimeOnly: Bool { timeOnly != nil }
    public let appearance: MusicXMLCurveStyle
    public let isPrintObjectVisible: Bool
    public let sourceAttributes: MusicXMLOpaqueAttributes
    var attributes: [String: String] { sourceAttributes.values }
    public let typeToken: String?
    public let numberToken: String?
    public let placementToken: String?
    public var playbackRole: MusicXMLPlaybackCurveRole? { (typeToken?.lowercased()).flatMap(MusicXMLPlaybackCurveRole.init(rawValue:)) }
    public var matchingNumber: String { MusicXMLLexical.nonempty(numberToken) ?? "1" }
    public init(sourceID: MusicXMLNotationID? = nil, sourceElement: MusicXMLTieSourceElement,
                role: MusicXMLCurveRole?, numberLevel: MusicXMLNumberLevel = .init(value: nil),
                matchingNumber: String? = nil,
                timeOnly: String? = nil, appearance: MusicXMLCurveStyle = .init(),
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.sourceElement = sourceElement; self.role = role
        self.numberLevel = numberLevel; self.timeOnly = timeOnly; self.appearance = appearance
        self.isPrintObjectVisible = sourceElement == .notation && isPrintObjectVisible
        typeToken = role?.rawValue; numberToken = matchingNumber ?? numberLevel.value.map(String.init)
        placementToken = appearance.line.style.placement?.rawValue; sourceAttributes = .init()
    }
    init(sourceID: MusicXMLNotationID?, sourceElement: MusicXMLTieSourceElement,
         attributes: [String: String], isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.sourceElement = sourceElement
        typeToken = MusicXMLLexical.nonempty(attributes["type"])
        numberToken = MusicXMLLexical.nonempty(attributes["number"])
        placementToken = MusicXMLLexical.nonempty(attributes["placement"])
        role = MusicXMLLexical.xmlToken(attributes["type"]).flatMap(MusicXMLCurveRole.init(rawValue:))
        numberLevel = .init(attributes["number"]); timeOnly = attributes["time-only"]
        appearance = .init(attributes: attributes)
        self.isPrintObjectVisible = sourceElement == .notation && isPrintObjectVisible
        sourceAttributes = .init(attributes)
    }
}
public struct MusicXMLSlur: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let role: MusicXMLCurveRole?
    public let numberLevel: MusicXMLNumberLevel
    public let appearance: MusicXMLCurveStyle
    public let isPrintObjectVisible: Bool
    public let sourceAttributes: MusicXMLOpaqueAttributes
    var attributes: [String: String] { sourceAttributes.values }
    public let typeToken: String?
    public let numberToken: String?
    public let placementToken: String?
    public var playbackRole: MusicXMLPlaybackCurveRole? { (typeToken?.lowercased()).flatMap(MusicXMLPlaybackCurveRole.init(rawValue:)) }
    public var matchingNumber: String { Self.matchingNumber(from: numberToken) }
    static func matchingNumber(from numberToken: String?) -> String {
        MusicXMLLexical.nonempty(numberToken) ?? "1"
    }
    public init(sourceID: MusicXMLNotationID? = nil, role: MusicXMLCurveRole?,
                numberLevel: MusicXMLNumberLevel = .init(value: nil),
                matchingNumber: String? = nil,
                appearance: MusicXMLCurveStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.role = role; self.numberLevel = numberLevel
        self.appearance = appearance; self.isPrintObjectVisible = isPrintObjectVisible
        typeToken = role?.rawValue; numberToken = matchingNumber ?? numberLevel.value.map(String.init)
        placementToken = appearance.line.style.placement?.rawValue; sourceAttributes = .init()
    }
    init(sourceID: MusicXMLNotationID?, attributes: [String: String], isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; typeToken = MusicXMLLexical.nonempty(attributes["type"])
        numberToken = MusicXMLLexical.nonempty(attributes["number"])
        placementToken = MusicXMLLexical.nonempty(attributes["placement"])
        role = MusicXMLLexical.xmlToken(attributes["type"]).flatMap(MusicXMLCurveRole.init(rawValue:))
        numberLevel = .init(attributes["number"]); appearance = .init(attributes: attributes)
        self.isPrintObjectVisible = isPrintObjectVisible; sourceAttributes = .init(attributes)
    }
}
public enum MusicXMLArticulation: String, CaseIterable, Hashable, Sendable {
    case staccato, accent, tenuto, marcato, staccatissimo, detachedLegato = "detached-legato"
}
public enum MusicXMLArpeggiateDirection: String, Hashable, Sendable { case up, down }
public struct MusicXMLArpeggiate: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let numberToken: String?
    public let direction: MusicXMLArpeggiateDirection?
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool
    public let sourceAttributes: MusicXMLOpaqueAttributes
    var attributes: [String: String] { sourceAttributes.values }
    public var normalizedNumberToken: String {
        let token = MusicXMLLexical.xmlToken(numberToken) ?? "1"; return Int(token).map(String.init) ?? token
    }
    public var directionToken: String? { direction?.rawValue ?? MusicXMLLexical.xmlToken(attributes["direction"]) }
    public var hasSupportedDirection: Bool { directionToken == nil || direction != nil }
    public init(sourceID: MusicXMLNotationID? = nil, numberToken: String? = nil,
                direction: MusicXMLArpeggiateDirection? = nil, style: MusicXMLStyle = .init(),
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.numberToken = numberToken; self.direction = direction
        self.style = style; self.isPrintObjectVisible = isPrintObjectVisible; sourceAttributes = .init()
    }
    init(sourceID: MusicXMLNotationID? = nil, attributes: [String: String], isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; numberToken = attributes["number"]
        direction = MusicXMLLexical.xmlToken(attributes["direction"]).flatMap(MusicXMLArpeggiateDirection.init(rawValue:))
        style = .init(attributes: attributes); self.isPrintObjectVisible = isPrintObjectVisible
        sourceAttributes = .init(attributes)
    }
}
public struct MusicXMLNonArpeggiate: Equatable, Sendable {
    public enum End: String, Sendable { case top, bottom }
    public let sourceID: MusicXMLNotationID
    public let end: End?
    public let numberLevel: MusicXMLNumberLevel
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool
    public let sourceAttributes: MusicXMLOpaqueAttributes
    var attributes: [String: String] { sourceAttributes.values }
    public var number: Int? { numberLevel.isValid ? numberLevel.effective(default: 1) : nil }
    public init(sourceID: MusicXMLNotationID, end: End?, numberLevel: MusicXMLNumberLevel = .init(value: nil),
                style: MusicXMLStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.end = end; self.numberLevel = numberLevel
        self.style = style; self.isPrintObjectVisible = isPrintObjectVisible; sourceAttributes = .init()
    }
    init(sourceID: MusicXMLNotationID, attributes: [String: String], isPrintObjectVisible: Bool) {
        self.sourceID = sourceID; end = MusicXMLLexical.xmlToken(attributes["type"]).flatMap(End.init(rawValue:))
        numberLevel = .init(attributes["number"]); style = .init(attributes: attributes)
        self.isPrintObjectVisible = isPrintObjectVisible; sourceAttributes = .init(attributes)
    }
}

public enum MusicXMLTupletRole: String, Sendable { case start, stop, continuation = "continue" }
public enum MusicXMLTupletDisplayMode: String, Sendable { case actual, both, none }
public enum MusicXMLTupletLineShape: String, Sendable { case straight, curved }
/// Typed edits update the corresponding presence flag; nil removes the current declaration.
/// A subsequent explicit flag assignment can override that inferred presence.
public struct MusicXMLTupletPortion: Equatable, Sendable {
    public var number: Int? { didSet { hasNumber = number != nil } }
    public var noteType: MusicXMLNoteType? { didSet { hasType = noteType != nil } }
    public var hasNumber: Bool
    public var hasType: Bool
    /// Original source text, preserved when the typed value is edited.
    public internal(set) var numberToken: String? {
        didSet { number = MusicXMLLexical.xmlToken(numberToken).flatMap(Int.init).flatMap { $0 >= 0 ? $0 : nil }; hasNumber = numberToken != nil }
    }
    /// Original source text, preserved when the typed value is edited.
    public internal(set) var typeToken: String? {
        didSet { noteType = typeToken.flatMap(MusicXMLNoteType.init(rawValue:)); hasType = typeToken != nil }
    }
    public var numberStyle: MusicXMLStyle
    public var typeStyle: MusicXMLStyle
    public var dotStyles: [MusicXMLStyle]
    var numberAttributes: [String:String] {
        get { numberStyle.sourceAttributes.values }
        set { numberStyle = .init(attributes: newValue) }
    }
    var typeAttributes: [String:String] {
        get { typeStyle.sourceAttributes.values }
        set { typeStyle = .init(attributes: newValue) }
    }
    var dotAttributes: [[String:String]] {
        get { dotStyles.map(\.sourceAttributes.values) }
        set { dotStyles = newValue.map(MusicXMLStyle.init(attributes:)) }
    }
    public var dotCount: Int { dotStyles.count }
    public init(number: Int? = nil, noteType: MusicXMLNoteType? = nil,
                hasNumber: Bool = false, hasType: Bool = false, dotCount: Int = 0,
                numberStyle: MusicXMLStyle = .init(), typeStyle: MusicXMLStyle = .init(),
                dotStyles: [MusicXMLStyle]? = nil) {
        self.number = number; self.noteType = noteType
        self.hasNumber = hasNumber || number != nil; self.hasType = hasType || noteType != nil
        numberToken = nil; typeToken = nil; self.numberStyle = numberStyle; self.typeStyle = typeStyle
        self.dotStyles = dotStyles ?? Array(repeating: .init(), count: max(0, dotCount))
    }
}
public struct MusicXMLTuplet: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let role: MusicXMLTupletRole?
    public let numberLevel: MusicXMLNumberLevel
    public let bracket: Bool?
    public let placement: MusicXMLPlacement?
    public let showNumber: MusicXMLTupletDisplayMode?
    public let showType: MusicXMLTupletDisplayMode?
    public let lineShape: MusicXMLTupletLineShape?
    public let actual: MusicXMLTupletPortion?
    public let normal: MusicXMLTupletPortion?
    public let isPrintObjectVisible: Bool
    public let typeToken: String?
    public let numberToken: String?
    public let bracketToken: String?
    public let placementToken: String?
    public let showNumberToken: String?
    public let showTypeToken: String?
    public let lineShapeToken: String?
    public init(sourceID: MusicXMLNotationID? = nil, role: MusicXMLTupletRole?,
                numberLevel: MusicXMLNumberLevel = .init(value: nil), matchingNumber: String? = nil,
                bracket: Bool? = nil, placement: MusicXMLPlacement? = nil, showNumber: MusicXMLTupletDisplayMode? = nil,
                showType: MusicXMLTupletDisplayMode? = nil, lineShape: MusicXMLTupletLineShape? = nil,
                actual: MusicXMLTupletPortion? = nil, normal: MusicXMLTupletPortion? = nil,
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.role = role; self.numberLevel = numberLevel
        self.bracket = bracket; self.placement = placement; self.showNumber = showNumber
        self.showType = showType; self.lineShape = lineShape; self.actual = actual; self.normal = normal
        self.isPrintObjectVisible = isPrintObjectVisible
        typeToken = role?.rawValue; numberToken = matchingNumber ?? numberLevel.value.map(String.init)
        bracketToken = bracket.map { $0 ? "yes" : "no" }; placementToken = placement?.rawValue
        showNumberToken = showNumber?.rawValue; showTypeToken = showType?.rawValue; lineShapeToken = lineShape?.rawValue
    }
    /// Omission uses actual; an unsupported explicit declaration retains the hidden display fallback.
    public var resolvedShowNumber: MusicXMLTupletDisplayMode { showNumber ?? (showNumberToken == nil ? .actual : .none) }
    public var resolvedShowType: MusicXMLTupletDisplayMode { showType ?? .none }
    public var resolvedLineShape: MusicXMLTupletLineShape { lineShape ?? .straight }

    public var traversalRole: MusicXMLTupletRole? {
        (MusicXMLLexical.nonempty(typeToken)?.lowercased()).flatMap(MusicXMLTupletRole.init(rawValue:))
    }
    public var matchingNumber: String { MusicXMLLexical.nonempty(numberToken) ?? "1" }
    public var unsupportedDisplayTokens: [String] {
        var tokens: [String] = []
        if showNumber == nil, let token = showNumberToken { tokens.append(token) }
        if showType == nil, let token = showTypeToken { tokens.append(token) }
        for portion in [actual, normal].compactMap({ $0 }) {
            if portion.hasType, portion.noteType == nil, let token = portion.typeToken { tokens.append(token) }
            if portion.hasNumber, portion.number == nil, let token = portion.numberToken { tokens.append(token) }
        }
        if lineShape == nil, let token = lineShapeToken { tokens.append(token) }
        return tokens
    }

    init(sourceID: MusicXMLNotationID?, typeToken: String?, numberToken: String?,
                bracketToken: String?, placementToken: String?, showNumberToken: String? = nil,
                showTypeToken: String? = nil, lineShapeToken: String? = nil,
                actual: MusicXMLTupletPortion? = nil, normal: MusicXMLTupletPortion? = nil,
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.typeToken = typeToken; self.numberToken = numberToken
        self.bracketToken = bracketToken; self.placementToken = placementToken
        self.showNumberToken = showNumberToken; self.showTypeToken = showTypeToken; self.lineShapeToken = lineShapeToken
        self.actual = actual; self.normal = normal; self.isPrintObjectVisible = isPrintObjectVisible
        role = MusicXMLLexical.xmlToken(typeToken).flatMap(MusicXMLTupletRole.init(rawValue:)); numberLevel = .init(numberToken)
        bracket = MusicXMLLexical.yesNo(bracketToken)
        placement = MusicXMLLexical.xmlToken(placementToken).flatMap(MusicXMLPlacement.init(rawValue:))
        showNumber = MusicXMLLexical.xmlToken(showNumberToken).flatMap(MusicXMLTupletDisplayMode.init(rawValue:))
        showType = MusicXMLLexical.xmlToken(showTypeToken).flatMap(MusicXMLTupletDisplayMode.init(rawValue:))
        lineShape = MusicXMLLexical.xmlToken(lineShapeToken).flatMap(MusicXMLTupletLineShape.init(rawValue:))
    }
}
public enum MusicXMLStem: Equatable, Sendable {
    case unspecified, up, down, none, double
    case unsupported(sourceToken: String)
    public init(sourceToken: String?) {
        guard let sourceToken else { self = .unspecified; return }
        self = switch sourceToken {
        case "up": .up; case "down": .down
        case "none": .none; case "double": .double; default: .unsupported(sourceToken: sourceToken)
        }
    }
}
public enum MusicXMLBeamValue: Equatable, Sendable {
    case begin, `continue`, end, forwardHook, backwardHook
    case unsupported(sourceToken: String)
    public init(sourceToken: String) {
        self = switch sourceToken {
        case "begin": .begin; case "continue": .`continue`; case "end": .end
        case "forward hook": .forwardHook; case "backward hook": .backwardHook
        default: .unsupported(sourceToken: sourceToken)
        }
    }
}
public enum MusicXMLBeamFan: String, Sendable { case accel, rit, none }
public struct MusicXMLBeam: Equatable, Sendable {
    public let numberToken: String?
    public let value: MusicXMLBeamValue
    public let repeaterToken: String?
    public let fanToken: String?
    public let colorToken: String?
    public let idToken: String?
    public var level: Int? { numberToken == nil ? 1 : MusicXMLLexical.xmlToken(numberToken).flatMap(Int.init) }
    public var repeater: Bool? { MusicXMLLexical.yesNo(repeaterToken) }
    public var fan: MusicXMLBeamFan? { MusicXMLLexical.xmlToken(fanToken).flatMap(MusicXMLBeamFan.init(rawValue:)) }
    public var hasUnsupportedFan: Bool {
        guard let fan else { return fanToken != nil }
        return fan != .none && value != .begin && value != .continue
    }
    public var color: UInt32? { MusicXMLLexical.color(colorToken) }
    public init(numberToken: String?, value: MusicXMLBeamValue, repeaterToken: String?, fanToken: String?,
                colorToken: String? = nil, idToken: String? = nil) {
        self.numberToken = numberToken; self.value = value; self.repeaterToken = repeaterToken
        self.fanToken = fanToken; self.colorToken = colorToken; self.idToken = idToken
    }
}
