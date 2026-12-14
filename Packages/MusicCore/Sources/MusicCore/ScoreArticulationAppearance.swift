import Foundation

/// The written mark is independent of the articulation used to realize playback.
public enum ScoreWrittenArticulation: String, CaseIterable, Equatable, Hashable, Sendable {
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
    public let writtenArticulation: ScoreWrittenArticulation?
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool
    public let editorial: ScoreEditorial?
    public let pitchGesture: ScorePitchGestureAppearance?

    public init(sourceID: ScoreNotationSourceID? = nil, writtenArticulation: ScoreWrittenArticulation?,
                style: ScoreWrittenStyle = .init(), isPrintObjectVisible: Bool = true,
                editorial: ScoreEditorial? = nil, pitchGesture: ScorePitchGestureAppearance? = nil) {
        self.sourceID = sourceID
        self.writtenArticulation = writtenArticulation
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
        self.editorial = editorial
        self.pitchGesture = writtenArticulation?.isPitchGesture == true ? (pitchGesture ?? .init()) : nil
    }

    public init(articulation: ScoreArticulation) {
        let written: ScoreWrittenArticulation = switch articulation {
        case .accent: .accent
        case .marcato: .strongAccentUp
        case .staccato: .staccato
        case .tenuto: .tenuto
        case .detachedLegato: .detachedLegato
        case .staccatissimo: .staccatissimo
        }
        self.init(writtenArticulation: written)
    }
}
