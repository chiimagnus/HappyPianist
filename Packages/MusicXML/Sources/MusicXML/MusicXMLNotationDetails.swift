import Foundation

public enum MusicXMLPerformanceNotationKind: String, CaseIterable, Hashable, Sendable {
    case slur, trillMark = "trill-mark", mordent, invertedMordent = "inverted-mordent", turn
    case invertedTurn = "inverted-turn", tremolo, glissando, accidentalMark = "accidental-mark"
    case breathMark = "breath-mark", caesura, other
}
public enum MusicXMLNotationRole: String, Sendable {
    case start, stop, continuation = "continue", single, unmeasured
}
public enum MusicXMLNoteLineKind: String, Hashable, Sendable { case glissando, slide, wavyLine = "wavy-line" }
public enum MusicXMLAccidentalMarkAttachment: Equatable, Sendable {
    case note
    case ornament(MusicXMLNotationID?)
}
public enum MusicXMLOrnament: Equatable, Sendable {
    case trill
    case mordent(isInverted: Bool, isLong: Bool, approach: MusicXMLPlacement?, departure: MusicXMLPlacement?)
    case turn(isInverted: Bool, isSlashed: Bool, isDelayed: Bool)
    case verticalTurn(isInverted: Bool)
    case shake, haydn, schleifer
    case other(smuflName: String)
}
public struct MusicXMLTremolo: Equatable, Sendable {
    public let role: MusicXMLNotationRole?
    /// Parsed integer declaration, without applying a notation or playback support range.
    public let strokes: Int?
    public let smuflName: String?
    public var writtenStrokeCount: Int? { strokes.flatMap { (0...8).contains($0) ? $0 : nil } }
    public var isDoubleEndpoint: Bool { role == .start || role == .stop }
    public init(role: MusicXMLNotationRole?, strokes: Int?, smuflName: String? = nil) {
        self.role = role; self.strokes = strokes; self.smuflName = smuflName
    }
}
public struct MusicXMLWrittenAccidentalMark: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let attachment: MusicXMLAccidentalMarkAttachment
    public let accidental: MusicXMLAccidental
    public let size: MusicXMLNoteSize?
    public let parenthesized: Bool
    public let bracketed: Bool
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool
    public init(sourceID: MusicXMLNotationID? = nil, attachment: MusicXMLAccidentalMarkAttachment,
                accidental: MusicXMLAccidental, size: MusicXMLNoteSize? = nil,
                parenthesized: Bool = false, bracketed: Bool = false,
                style: MusicXMLStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.attachment = attachment; self.accidental = accidental; self.size = size
        self.parenthesized = parenthesized; self.bracketed = bracketed; self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
    }
}
public struct MusicXMLPerformanceNotation: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let kind: MusicXMLPerformanceNotationKind
    public let rawElementToken: String
    public let role: MusicXMLNotationRole?
    public let numberLevel: MusicXMLNumberLevel
    public let placement: MusicXMLPlacement?
    public let textToken: String?
    public let line: MusicXMLLineStyle
    public let ornament: MusicXMLOrnament?
    public let tremolo: MusicXMLTremolo?
    public let pauseAppearance: MusicXMLArticulationAppearance?
    public let writtenAccidentalMark: MusicXMLWrittenAccidentalMark?
    public let noteLineSymbol: MusicXMLNoteLineSymbol?
    public let hasSupportedNoteLineAppearance: Bool
    public let accidental: MusicXMLAccidental?
    public let accidentalMarkAttachment: MusicXMLAccidentalMarkAttachment?
    public let editorial: MusicXMLEditorial?
    public let isPrintObjectVisible: Bool
    public let sourceAttributes: MusicXMLOpaqueAttributes
    public let typeToken: String?
    public let numberToken: String?
    public let placementToken: String?
    /// Playback declarations retain the existing tolerant lexical rules separately
    /// from the case-sensitive written roles and appearance above.
    public let playbackRole: MusicXMLNotationRole?
    public let playbackMatchingNumber: String
    public let playbackPlacement: MusicXMLPlacement?
    public let playbackAccidentalAlter: Int?
    public var playbackTremoloMarks: Int? { tremolo?.strokes }
    var attributes: [String: String] { sourceAttributes.values }
    public var noteLineKind: MusicXMLNoteLineKind? { MusicXMLNoteLineKind(rawValue: rawElementToken) }
    public var diagnosticKindToken: String { kind == .other ? rawElementToken : kind.rawValue }
    public var writtenTremoloStrokeCount: Int? { tremolo?.writtenStrokeCount }
    public var isDoubleTremoloEndpoint: Bool { tremolo?.isDoubleEndpoint == true }

    public init(sourceID: MusicXMLNotationID? = nil, kind: MusicXMLPerformanceNotationKind,
                rawElementToken: String? = nil, role: MusicXMLNotationRole? = nil,
                numberLevel: MusicXMLNumberLevel = .init(value: nil), text: String? = nil,
                playbackMatchingNumber: String? = nil,
                line: MusicXMLLineStyle = .init(), ornament: MusicXMLOrnament? = nil,
                tremolo: MusicXMLTremolo? = nil, accidental: MusicXMLAccidental? = nil,
                pauseAppearance: MusicXMLArticulationAppearance? = nil,
                writtenAccidentalMark: MusicXMLWrittenAccidentalMark? = nil,
                accidentalMarkAttachment: MusicXMLAccidentalMarkAttachment? = nil,
                editorial: MusicXMLEditorial? = nil, isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID; self.kind = kind; self.rawElementToken = rawElementToken ?? kind.rawValue
        self.role = role; self.numberLevel = numberLevel; self.textToken = text; self.line = line
        self.ornament = ornament; self.tremolo = tremolo; self.accidental = accidental
        playbackRole = role ?? (kind == .tremolo ? tremolo?.role ?? .single : nil)
        self.playbackMatchingNumber = playbackMatchingNumber ?? numberLevel.value.map(String.init) ?? "1"
        playbackPlacement = line.style.placement == .above || line.style.placement == .below
            ? line.style.placement : nil
        playbackAccidentalAlter = kind == .accidentalMark ? Self.accidentalAlter(for: accidental?.kind) : nil
        self.pauseAppearance = kind == .breathMark || kind == .caesura ? pauseAppearance : nil
        self.writtenAccidentalMark = kind == .accidentalMark ? writtenAccidentalMark : nil
        noteLineSymbol = line.style.smuflName.flatMap(MusicXMLNoteLineSymbol.init(rawValue:))
        hasSupportedNoteLineAppearance = MusicXMLNoteLineKind(rawValue: self.rawElementToken) != nil
            && (!line.declaredFields.contains(.lineType) || line.lineType != nil)
            && (line.style.smuflName == nil || noteLineSymbol != nil)
        self.accidentalMarkAttachment = accidentalMarkAttachment; self.editorial = editorial
        self.isPrintObjectVisible = isPrintObjectVisible; self.placement = line.style.placement
        typeToken = role?.rawValue; numberToken = numberLevel.rawValue ?? numberLevel.value.map(String.init)
        placementToken = line.style.placement?.rawValue; sourceAttributes = .init()
    }
    init(sourceID: MusicXMLNotationID?, kind: MusicXMLPerformanceNotationKind, rawElementToken: String,
         typeToken: String?, numberToken: String?, placementToken: String?, textToken: String?,
         attributes: [String:String], isPrintObjectVisible: Bool = true,
         accidentalMarkAttachment: MusicXMLAccidentalMarkAttachment? = nil, editorial: MusicXMLEditorial? = nil) {
        self.sourceID = sourceID; self.kind = kind; self.rawElementToken = rawElementToken
        self.typeToken = typeToken; self.numberToken = numberToken; self.placementToken = placementToken
        let playbackType = Self.playbackToken(typeToken)
        playbackRole = playbackType.flatMap(MusicXMLNotationRole.init(rawValue:))
            ?? (kind == .tremolo && playbackType == nil ? .single : nil)
        playbackMatchingNumber = Self.playbackToken(numberToken) ?? "1"
        playbackPlacement = Self.playbackToken(placementToken).flatMap(MusicXMLPlacement.init(rawValue:))
        let accidentalToken = Self.playbackToken(textToken)
        let accidentalKind: MusicXMLAccidentalKind? = accidentalToken == "double-flat"
            ? .doubleFlat : accidentalToken.flatMap(MusicXMLAccidentalKind.init(rawValue:))
        playbackAccidentalAlter = kind == .accidentalMark ? Self.accidentalAlter(for: accidentalKind) : nil
        role = typeToken.flatMap(MusicXMLNotationRole.init(rawValue:)); numberLevel = .init(numberToken)
        if MusicXMLNoteLineKind(rawValue: rawElementToken) != nil {
            placement = placementToken.map { MusicXMLPlacement(rawValue: $0) ?? .unsupported($0) }
        } else { placement = placementToken.flatMap(MusicXMLPlacement.init(rawValue:)) }
        self.textToken = textToken
        var line = MusicXMLLineStyle(attributes: attributes); line.style.placement = placement
        self.line = line; self.isPrintObjectVisible = isPrintObjectVisible
        self.accidentalMarkAttachment = accidentalMarkAttachment; self.editorial = editorial
        self.sourceAttributes = .init(attributes)
        ornament = Self.decodeOrnament(rawElementToken, attributes: attributes)
        if kind == .tremolo {
            let strokes = Self.playbackToken(textToken).flatMap(Int.init)
            tremolo = .init(role: typeToken == nil ? .single : role, strokes: strokes, smuflName: attributes["smufl"])
        } else { tremolo = nil }
        accidental = kind == .accidentalMark ? .init(token: textToken, attributes: attributes, isExplicit: true) : nil
        if kind == .breathMark || kind == .caesura {
            var pauseAttributes = attributes
            if let placementToken { pauseAttributes["placement"] = placementToken }
            pauseAppearance = .init(sourceID: sourceID, rawElementToken: rawElementToken,
                attributes: pauseAttributes, textToken: textToken,
                isPrintObjectVisible: isPrintObjectVisible, editorial: editorial)
        } else { pauseAppearance = nil }
        writtenAccidentalMark = Self.decodeAccidentalMark(sourceID: sourceID, kind: kind,
            attachment: accidentalMarkAttachment, text: textToken, placement: placementToken,
            attributes: attributes, editorial: editorial, visible: isPrintObjectVisible)
        noteLineSymbol = attributes["smufl"].flatMap(MusicXMLNoteLineSymbol.init(rawValue:))
        hasSupportedNoteLineAppearance = MusicXMLNoteLineKind(rawValue: rawElementToken) != nil
            && (attributes["line-type"] == nil || attributes["line-type"].flatMap(MusicXMLLineType.init(rawValue:)) != nil)
            && (attributes["smufl"] == nil || noteLineSymbol != nil)
    }
    private static func playbackToken(_ token: String?) -> String? {
        MusicXMLLexical.nonempty(token)?.lowercased()
    }
    private static func accidentalAlter(for kind: MusicXMLAccidentalKind?) -> Int? {
        switch kind {
        case .natural: 0
        case .sharp: 1
        case .flat: -1
        case .doubleSharp, .sharpSharp: 2
        case .doubleFlat: -2
        default: nil
        }
    }
    private static func decodeAccidentalMark(sourceID: MusicXMLNotationID?, kind: MusicXMLPerformanceNotationKind,
        attachment: MusicXMLAccidentalMarkAttachment?, text: String?, placement: String?,
        attributes: [String:String], editorial: MusicXMLEditorial?, visible: Bool) -> MusicXMLWrittenAccidentalMark? {
        guard kind == .accidentalMark, let attachment, let text,
              placement == nil || placement == "above" || placement == "below",
              [nil, "yes", "no"].contains(attributes["parentheses"]),
              [nil, "yes", "no"].contains(attributes["bracket"]) else { return nil }
        let size = attributes["size"].flatMap(MusicXMLNoteSize.init(rawValue:))
            ?? (attributes["size"] == nil ? editorial?.size : nil)
        guard attributes["size"] == nil || size != nil else { return nil }
        var style = MusicXMLStyle(attributes: attributes)
        style.placement = placement.flatMap(MusicXMLPlacement.init(rawValue:))
        return .init(sourceID: sourceID, attachment: attachment,
            accidental: .init(token: text, attributes: attributes, isExplicit: true),
            size: size,
            parenthesized: attributes["parentheses"].map { $0 == "yes" } ?? editorial?.parentheses ?? false,
            bracketed: attributes["bracket"].map { $0 == "yes" } ?? editorial?.bracket ?? false,
            style: style, isPrintObjectVisible: visible)
    }
    private static func decodeOrnament(_ name: String, attributes: [String:String]) -> MusicXMLOrnament? {
        switch name {
        case "trill-mark": return .trill
        case "mordent", "inverted-mordent":
            guard attributes["long"] == nil || MusicXMLLexical.yesNo(attributes["long"]) != nil else { return nil }
            let approach = attributes["approach"].flatMap(MusicXMLPlacement.init(rawValue:))
            let departure = attributes["departure"].flatMap(MusicXMLPlacement.init(rawValue:))
            guard attributes["approach"] == nil || approach != nil,
                  attributes["departure"] == nil || departure != nil else { return nil }
            return .mordent(isInverted: name == "inverted-mordent", isLong: attributes["long"] == "yes",
                            approach: approach, departure: departure)
        case "turn", "inverted-turn", "delayed-turn", "delayed-inverted-turn":
            guard attributes["slash"] == nil || MusicXMLLexical.yesNo(attributes["slash"]) != nil else { return nil }
            return .turn(isInverted: name == "inverted-turn" || name == "delayed-inverted-turn",
                         isSlashed: attributes["slash"] == "yes", isDelayed: name.hasPrefix("delayed-"))
        case "vertical-turn": return .verticalTurn(isInverted: false)
        case "inverted-vertical-turn": return .verticalTurn(isInverted: true)
        case "shake": return .shake
        case "haydn": return .haydn
        case "schleifer": return .schleifer
        case "other-ornament": return attributes["smufl"].map { .other(smuflName: $0) }
        default: return nil
        }
    }
}

public enum MusicXMLWrittenArticulation: String, CaseIterable, Hashable, Sendable {
    case accent, strongAccentUp, strongAccentDown, staccato, tenuto
    case detachedLegato, staccatissimo, spiccato, stress, unstress, softAccent
    case breathComma, breathTick, breathUpbow, breathSalzedo
    case caesuraNormal, caesuraThick, caesuraShort, caesuraCurved, caesuraSingle
    case scoop, plop, doit, falloff

    public var isPitchGesture: Bool {
        switch self {
        case .scoop, .plop, .doit, .falloff: true
        default: false
        }
    }
}
public struct MusicXMLArticulationAppearance: Equatable, Sendable {
    public let sourceID: MusicXMLNotationID?
    public let writtenArticulation: MusicXMLWrittenArticulation?
    public let pitchGesture: MusicXMLPitchGestureAppearance?
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool
    public let editorial: MusicXMLEditorial?
    public let rawElementToken: String?
    public let textToken: String?
    public init(sourceID: MusicXMLNotationID? = nil, writtenArticulation: MusicXMLWrittenArticulation?,
                style: MusicXMLStyle = .init(), isPrintObjectVisible: Bool = true, editorial: MusicXMLEditorial? = nil,
                pitchGesture: MusicXMLPitchGestureAppearance? = nil) {
        self.sourceID = sourceID; self.writtenArticulation = writtenArticulation; self.style = style
        self.pitchGesture = writtenArticulation?.isPitchGesture == true ? (pitchGesture ?? .init()) : nil
        self.isPrintObjectVisible = isPrintObjectVisible; self.editorial = editorial
        rawElementToken = nil; textToken = nil
    }
    init(sourceID: MusicXMLNotationID? = nil, rawElementToken: String, attributes: [String:String] = [:],
         textToken: String? = nil, isPrintObjectVisible: Bool = true, editorial: MusicXMLEditorial? = nil) {
        self.sourceID = sourceID; self.rawElementToken = rawElementToken; self.textToken = textToken
        var style = MusicXMLStyle(attributes: attributes)
        style.placement = MusicXMLLexical.xmlToken(attributes["placement"]).flatMap(MusicXMLPlacement.init(rawValue:))
        self.style = style; self.isPrintObjectVisible = isPrintObjectVisible; self.editorial = editorial
        let shape = Self.decode(rawElementToken, attributes: attributes, text: textToken)
        pitchGesture = shape?.isPitchGesture == true ? MusicXMLPitchGestureAppearance(attributes: attributes) : nil
        writtenArticulation = shape?.isPitchGesture == true && pitchGesture == nil ? nil : shape
    }
    private static func decode(_ name: String, attributes: [String:String], text: String?) -> MusicXMLWrittenArticulation? {
        let placement = MusicXMLLexical.xmlToken(attributes["placement"])
        guard placement == nil || placement == "above" || placement == "below" else { return nil }
        switch name {
        case "accent": return .accent
        case "strong-accent":
            switch attributes["type"] ?? "up" { case "up": return .strongAccentUp; case "down": return .strongAccentDown; default: return nil }
        case "staccato": return .staccato
        case "tenuto": return .tenuto
        case "detached-legato": return .detachedLegato
        case "staccatissimo": return .staccatissimo
        case "spiccato": return .spiccato
        case "stress": return .stress
        case "unstress": return .unstress
        case "soft-accent": return .softAccent
        case "scoop": return .scoop
        case "plop": return .plop
        case "doit": return .doit
        case "falloff": return .falloff
        case "breath-mark":
            switch MusicXMLLexical.trim(text) ?? "" {
            case "", "comma": return .breathComma; case "tick": return .breathTick
            case "upbow": return .breathUpbow; case "salzedo": return .breathSalzedo; default: return nil
            }
        case "caesura":
            switch MusicXMLLexical.trim(text) ?? "" {
            case "", "normal": return .caesuraNormal; case "thick": return .caesuraThick
            case "short": return .caesuraShort; case "curved": return .caesuraCurved
            case "single": return .caesuraSingle; default: return nil
            }
        default: return nil
        }
    }
}
public struct MusicXMLFermataAppearance: Equatable, Sendable {
    public enum Shape: String, Sendable {
        case normal, angled, square, doubleAngled = "double-angled", doubleSquare = "double-square"
        case doubleDot = "double-dot", halfCurve = "half-curve", curlew
    }
    public enum Orientation: String, Sendable { case upright, inverted }
    public let shape: Shape?
    public let orientation: Orientation?
    public let hasExplicitOrientation: Bool
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool
    public let shapeToken: String?
    var attributes: [String:String] { style.sourceAttributes.values }
    public var isRenderable: Bool { shape != nil && orientation != nil }
    public init(shape: Shape? = .normal, orientation: Orientation? = .upright,
                hasExplicitOrientation: Bool = true,
                style: MusicXMLStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.shape = shape; self.orientation = orientation; self.hasExplicitOrientation = hasExplicitOrientation
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible; shapeToken = nil
    }
    init(shapeToken: String, attributes: [String:String] = [:], isPrintObjectVisible: Bool = true) {
        let trimmed = shapeToken.trimmingCharacters(in: .whitespacesAndNewlines)
        shape = trimmed.isEmpty ? .normal : Shape(rawValue: trimmed)
        if let type = attributes["type"] { orientation = Orientation(rawValue: type.trimmingCharacters(in: .whitespacesAndNewlines)) }
        else { orientation = attributes["placement"] == "below" ? .inverted : .upright }
        hasExplicitOrientation = attributes["type"] != nil
        style = .init(attributes: attributes); self.isPrintObjectVisible = isPrintObjectVisible
        self.shapeToken = shapeToken
    }
}

public enum MusicXMLFingeringOption: Equatable, Hashable, Sendable {
    case unspecified, enabled, disabled
    case unsupported(sourceToken: String)
    public init(sourceToken: String?) {
        let token = MusicXMLLexical.trim(sourceToken)?.lowercased() ?? ""
        self = switch token { case "": .unspecified; case "yes": .enabled; case "no": .disabled; default: .unsupported(sourceToken: token) }
    }
}
public enum MusicXMLFingeringHand: Equatable, Hashable, Sendable {
    case unspecified, left, right
    case unsupported(sourceToken: String)
    public init(sourceToken: String?) {
        let token = MusicXMLLexical.trim(sourceToken)?.lowercased() ?? ""
        self = switch token {
        case "": .unspecified; case "left","l","lh": .left; case "right","r","rh": .right
        default: .unsupported(sourceToken: token)
        }
    }
}
public struct MusicXMLFingeringAppearance: Equatable, Hashable, Sendable {
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool

    /// The declared placement stays distinct for grouping; display follows the
    /// existing case-insensitive fingering placement rule.
    public var resolvedPlacement: MusicXMLPlacement? {
        switch style.placement?.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "above": .above
        case "below": .below
        default: nil
        }
    }

    public init(style: MusicXMLStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.style = style; self.isPrintObjectVisible = isPrintObjectVisible
    }
    init(attributes: [String:String], isPrintObjectVisible: Bool) {
        var style = MusicXMLStyle(attributes: attributes)
        style.placement = MusicXMLLexical.nonempty(attributes["placement"]).map {
            MusicXMLPlacement(rawValue: $0) ?? .unsupported($0)
        }
        self.style = style; self.isPrintObjectVisible = isPrintObjectVisible
    }
}
public struct MusicXMLFingering: Equatable, Hashable, Sendable {
    public let sourceID: MusicXMLFingeringID?
    public let text: String
    public let substitution: MusicXMLFingeringOption
    public let alternate: MusicXMLFingeringOption
    public let hand: MusicXMLFingeringHand
    public let appearance: MusicXMLFingeringAppearance
    public var placement: MusicXMLPlacement? { appearance.style.placement }
    public var placementToken: String? { placement?.rawValue }
    public init(sourceID: MusicXMLFingeringID? = nil, text: String,
                substitution: MusicXMLFingeringOption = .unspecified, alternate: MusicXMLFingeringOption = .unspecified,
                hand: MusicXMLFingeringHand = .unspecified, appearance: MusicXMLFingeringAppearance = .init()) {
        self.sourceID = sourceID; self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.substitution = substitution; self.alternate = alternate; self.hand = hand
        self.appearance = appearance
    }
}
