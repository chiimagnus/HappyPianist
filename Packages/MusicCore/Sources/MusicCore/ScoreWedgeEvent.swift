import Foundation

/// A written crescendo/diminuendo endpoint, independent of playback interpretation.
public enum ScoreWedgeKind: Equatable, Sendable {
    case crescendoStart
    case diminuendoStart
    case stop
    case `continue`
    case unsupported(String?)
}

public struct ScoreWedgeAppearance: Equatable, Sendable {
    public let placementToken: String?
    public let spreadToken: String?
    public let nienteToken: String?
    public let lineTypeToken: String?
    public let dashLengthToken: String?
    public let spaceLengthToken: String?
    public let defaultXToken: String?
    public let defaultYToken: String?
    public let relativeXToken: String?
    public let relativeYToken: String?
    public let colorToken: String?
    public let sourceElementID: String?

    public init(
        placementToken: String? = nil,
        spreadToken: String? = nil,
        nienteToken: String? = nil,
        lineTypeToken: String? = nil,
        dashLengthToken: String? = nil,
        spaceLengthToken: String? = nil,
        defaultXToken: String? = nil,
        defaultYToken: String? = nil,
        relativeXToken: String? = nil,
        relativeYToken: String? = nil,
        colorToken: String? = nil,
        sourceElementID: String? = nil
    ) {
        self.placementToken = placementToken
        self.spreadToken = spreadToken
        self.nienteToken = nienteToken
        self.lineTypeToken = lineTypeToken
        self.dashLengthToken = dashLengthToken
        self.spaceLengthToken = spaceLengthToken
        self.defaultXToken = defaultXToken
        self.defaultYToken = defaultYToken
        self.relativeXToken = relativeXToken
        self.relativeYToken = relativeYToken
        self.colorToken = colorToken
        self.sourceElementID = sourceElementID
    }
}

/// Direction identity alone is not unique when a direction contains several wedges.
public struct ScoreWedgeEndpointID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let direction: ScoreDirectionOccurrenceID
    public let elementOrdinal: Int

    public init(direction: ScoreDirectionOccurrenceID, elementOrdinal: Int) {
        self.direction = direction
        self.elementOrdinal = elementOrdinal
    }

    public var description: String {
        "\(direction.description):wedge:\(elementOrdinal)"
    }
}

public struct ScoreWedgeEvent: Equatable, Sendable {
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int
    public let sourceElementOrdinal: Int
    /// Score-local association of endpoints after traversing repeat/jump structure.
    /// Nil means the written endpoints have not been associated yet.
    public let performedSpanGroup: Int?
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }
    public var endpointID: ScoreWedgeEndpointID? {
        performedID.map { ScoreWedgeEndpointID(direction: $0, elementOrdinal: sourceElementOrdinal) }
    }

    /// Playback location. A visual-only direction offset must not move this tick.
    public let tick: Int
    /// Written musical location, before source positioning and layout.
    public let writtenTick: Int
    public let kind: ScoreWedgeKind
    public let numberToken: String?
    public let scope: ScoreEventScope
    /// The lexical voice is retained even when it is not a numeric voice.
    public let voiceToken: String?
    public let appearance: ScoreWedgeAppearance
    public let editorial: ScoreEditorial?

    public init(
        sourceID: ScoreDirectionSourceID? = nil,
        performedOccurrenceIndex: Int = 0,
        sourceElementOrdinal: Int = 0,
        performedSpanGroup: Int? = nil,
        tick: Int,
        writtenTick: Int? = nil,
        kind: ScoreWedgeKind,
        numberToken: String?,
        scope: ScoreEventScope,
        voiceToken: String? = nil,
        appearance: ScoreWedgeAppearance = .init(),
        editorial: ScoreEditorial? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.sourceElementOrdinal = sourceElementOrdinal
        self.performedSpanGroup = performedSpanGroup
        self.tick = tick
        self.writtenTick = writtenTick ?? tick
        self.kind = kind
        self.numberToken = numberToken
        self.scope = scope
        self.voiceToken = voiceToken
        self.appearance = appearance
        self.editorial = editorial
    }

    public var normalizedNumberToken: String {
        guard let numberToken else { return "1" }
        let token = numberToken.trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(token).map(String.init) ?? token
    }

    public var pairKey: ScoreWedgePairKey {
        ScoreWedgePairKey(
            partID: scope.partID,
            staff: scope.staff,
            voice: scope.voice.map(String.init) ?? voiceToken,
            numberToken: normalizedNumberToken,
            isEditorialReference: editorial?.isReference == true
        )
    }
}

public struct ScoreWedgePairKey: Equatable, Hashable, Sendable {
    public let partID: String
    public let staff: Int?
    public let voice: String?
    public let numberToken: String
    public let isEditorialReference: Bool
}
