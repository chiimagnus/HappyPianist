import Foundation

/// The written mark is independent of the articulation used to realize playback.
public enum ScoreWrittenArticulation: String, CaseIterable, Equatable, Hashable, Sendable {
    case accent, strongAccentUp, strongAccentDown, staccato, tenuto
    case detachedLegato, staccatissimo, spiccato, stress, unstress, softAccent
    case breathComma, breathTick, breathUpbow, breathSalzedo
    case caesuraNormal, caesuraThick, caesuraShort, caesuraCurved, caesuraSingle

    public var isPause: Bool {
        switch self {
        case .breathComma, .breathTick, .breathUpbow, .breathSalzedo,
             .caesuraNormal, .caesuraThick, .caesuraShort, .caesuraCurved, .caesuraSingle:
            true
        default: false
        }
    }
}

public struct ScoreArticulationAppearance: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let rawElementToken: String
    public let attributes: [String: String]
    public let textToken: String?
    public let isPrintObjectVisible: Bool
    public let editorial: ScoreEditorial?

    public init(sourceID: ScoreNotationSourceID? = nil, rawElementToken: String,
                attributes: [String: String] = [:], textToken: String? = nil,
                isPrintObjectVisible: Bool = true, editorial: ScoreEditorial? = nil) {
        self.sourceID = sourceID
        self.rawElementToken = rawElementToken
        self.attributes = attributes
        self.textToken = textToken
        self.isPrintObjectVisible = isPrintObjectVisible
        self.editorial = editorial
    }

    /// Programmatic score construction may supply an articulation without an XML element.
    public init(articulation: ScoreArticulation) {
        self.init(rawElementToken: articulation == .marcato ? "strong-accent" : articulation.rawValue)
    }

    public var placementToken: String? { attributes["placement"] }

    public var writtenArticulation: ScoreWrittenArticulation? {
        guard placementToken == nil || placementToken == "above" || placementToken == "below" else { return nil }
        switch rawElementToken {
        case "accent": return .accent
        case "strong-accent":
            switch attributes["type"] ?? "up" {
            case "up": return .strongAccentUp
            case "down": return .strongAccentDown
            default: return nil
            }
        case "staccato": return .staccato
        case "tenuto": return .tenuto
        case "detached-legato": return .detachedLegato
        case "staccatissimo": return .staccatissimo
        case "spiccato": return .spiccato
        case "stress": return .stress
        case "unstress": return .unstress
        case "soft-accent": return .softAccent
        case "breath-mark":
            switch textToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" {
            case "", "comma": return .breathComma
            case "tick": return .breathTick
            case "upbow": return .breathUpbow
            case "salzedo": return .breathSalzedo
            default: return nil
            }
        case "caesura":
            switch textToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" {
            case "", "normal": return .caesuraNormal
            case "thick": return .caesuraThick
            case "short": return .caesuraShort
            case "curved": return .caesuraCurved
            case "single": return .caesuraSingle
            default: return nil
            }
        default: return nil
        }
    }
}

extension ScorePerformanceNotation {
    /// These two elements already retain their complete source facts for playback diagnostics.
    public var writtenPauseAppearance: ScoreArticulationAppearance? {
        guard kind == .breathMark || kind == .caesura else { return nil }
        var sourceAttributes = attributes
        if let placementToken { sourceAttributes["placement"] = placementToken }
        return .init(sourceID: sourceID, rawElementToken: rawElementToken,
                     attributes: sourceAttributes, textToken: textToken,
                     isPrintObjectVisible: isPrintObjectVisible, editorial: editorial)
    }
}
