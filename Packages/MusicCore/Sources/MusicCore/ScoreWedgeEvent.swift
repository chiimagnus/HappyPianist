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
    public let line: ScoreLineAppearance
    public let spread: Double?
    public let niente: Bool?
    public let sourceElementID: String?

    public init(line: ScoreLineAppearance = .init(), spread: Double? = nil,
                niente: Bool? = nil, sourceElementID: String? = nil) {
        self.line = line
        self.spread = spread
        self.niente = niente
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
    public let scope: ScoreEventScope
    /// The lexical voice is retained even when it is not a numeric voice.
    public let voiceToken: String?
    public let appearance: ScoreWedgeAppearance
    public let editorial: ScoreEditorial?

    public init(
        sourceID: ScoreDirectionSourceID? = nil,
        performedOccurrenceIndex: Int = 0,
        sourceElementOrdinal: Int = 0,
        tick: Int,
        writtenTick: Int? = nil,
        kind: ScoreWedgeKind,
        scope: ScoreEventScope,
        voiceToken: String? = nil,
        appearance: ScoreWedgeAppearance = .init(),
        editorial: ScoreEditorial? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.sourceElementOrdinal = sourceElementOrdinal
        self.tick = tick
        self.writtenTick = writtenTick ?? tick
        self.kind = kind
        self.scope = scope
        self.voiceToken = voiceToken
        self.appearance = appearance
        self.editorial = editorial
    }

}
