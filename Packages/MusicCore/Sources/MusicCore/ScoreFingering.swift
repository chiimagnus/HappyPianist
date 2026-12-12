import Foundation

public struct ScoreFingeringSourceID: Codable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let sourceNoteID: ScoreSourceNoteID
    public let sourceOrdinal: Int

    public var description: String {
        "\(sourceNoteID.description):fingering:\(max(0, sourceOrdinal))"
    }

    public init(
        sourceNoteID: ScoreSourceNoteID,
        sourceOrdinal: Int
    ) {
        self.sourceNoteID = sourceNoteID
        self.sourceOrdinal = sourceOrdinal
    }
}

/// Written presentation is not part of the persisted performance contract.
public struct ScoreFingeringAppearance: Equatable, Sendable {
    /// Declared placement identity is retained in style for grouping.
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool
    /// Effective vertical placement, independent of the declared grouping label.
    public let resolvedPlacement: ScorePlacement?

    public init(style: ScoreWrittenStyle = .init(),
                isPrintObjectVisible: Bool = true, resolvedPlacement: ScorePlacement? = nil) {
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
        self.resolvedPlacement = switch resolvedPlacement ?? style.placement {
        case .above: .above
        case .below: .below
        case .unsupported, nil: nil
        }
    }
}

/// A written fingering and its presentation stay together even without a source ID.
/// Only `fingering` belongs to the persisted performance contract.
public struct ScoreWrittenFingering: Equatable, Sendable {
    public let fingering: ScoreFingering
    public let appearance: ScoreFingeringAppearance

    public init(fingering: ScoreFingering, appearance: ScoreFingeringAppearance = .init()) {
        self.fingering = fingering
        self.appearance = appearance
    }
}

public enum ScoreFingeringOption: Codable, Equatable, Hashable, Sendable {
    case unspecified
    case enabled
    case disabled
    case unsupported(sourceToken: String)

}

public enum ScoreFingeringHand: Codable, Equatable, Hashable, Sendable {
    case unspecified
    case left
    case right
    case unsupported(sourceToken: String)

}

public enum ScoreFingeringProvenance: String, Codable, Equatable, Hashable, Sendable {
    case score
    case teacher
    case user
}

public struct ScoreFingering: Codable, Equatable, Hashable, Sendable {
    public let sourceID: ScoreFingeringSourceID?
    public let text: String
    public let substitution: ScoreFingeringOption
    public let alternate: ScoreFingeringOption
    public let placementToken: String?
    public let hand: ScoreFingeringHand
    public let provenance: ScoreFingeringProvenance

    public init(
        sourceID: ScoreFingeringSourceID? = nil,
        text: String,
        substitution: ScoreFingeringOption = .unspecified,
        alternate: ScoreFingeringOption = .unspecified,
        placementToken: String? = nil,
        hand: ScoreFingeringHand = .unspecified,
        provenance: ScoreFingeringProvenance
    ) {
        self.sourceID = sourceID
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.substitution = substitution
        self.alternate = alternate
        let placement = placementToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.placementToken = placement?.isEmpty == false ? placement : nil
        self.hand = hand
        self.provenance = provenance
    }
}

extension Collection<ScoreFingering> {
    public var fingeringDisplayText: String? {
        let values = map(\.text).filter { $0.isEmpty == false }
        return values.isEmpty ? nil : values.joined(separator: "–")
    }
}
