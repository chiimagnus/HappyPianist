/// Engraving endpoints, independent of controller events or transposition.
public struct ScoreDirectionLineEndpoint: Equatable, Sendable {
    public enum Family: String, Hashable, Sendable {
        case pedal, octaveShift = "octave-shift", bracket, dashes
    }
    public enum Role: Equatable, Sendable { case start, continuation, stop }
    public enum PedalAction: Equatable, Sendable {
        case start, sostenuto, resume, change, continuation, stop, discontinue
    }
    public enum LineEnd: Equatable, Sendable { case up, down, both, arrow, none }
    public struct SourceKey: Hashable, Sendable {
        public let direction: ScoreDirectionSourceID
        public let elementOrdinal: Int

        public init(direction: ScoreDirectionSourceID, elementOrdinal: Int) {
            self.direction = direction
            self.elementOrdinal = elementOrdinal
        }
    }

    public let occurrenceID: ScoreDirectionOccurrenceID
    public let elementOrdinal: Int
    public let family: Family
    public let role: Role?
    public let tick: Int
    public let measureStartTick: Int
    public let scope: ScoreEventScope
    public let voiceToken: String?
    public let displayStaff: Int
    public let appearance: ScoreLineAppearance
    public let pedalAction: PedalAction?
    public let octaveDirection: ScoreWrittenPointMark.OctaveDirection?
    public let printsLine: Bool?
    public let lineEnd: LineEnd?
    public let endLength: Double?
    public let editorial: ScoreEditorial?
    public let sourceLocation: ScoreSourceLocation?

    public init(occurrenceID: ScoreDirectionOccurrenceID, elementOrdinal: Int,
                family: Family, role: Role?, tick: Int, measureStartTick: Int, scope: ScoreEventScope,
                voiceToken: String? = nil, displayStaff: Int,
                appearance: ScoreLineAppearance = .init(), pedalAction: PedalAction? = nil,
                octaveDirection: ScoreWrittenPointMark.OctaveDirection? = nil,
                printsLine: Bool? = nil, lineEnd: LineEnd? = nil, endLength: Double? = nil,
                editorial: ScoreEditorial? = nil, sourceLocation: ScoreSourceLocation? = nil) {
        self.occurrenceID = occurrenceID
        self.elementOrdinal = elementOrdinal
        self.family = family
        self.role = role
        self.tick = tick
        self.measureStartTick = measureStartTick
        self.scope = scope
        self.voiceToken = voiceToken
        self.displayStaff = displayStaff
        self.appearance = appearance
        self.pedalAction = pedalAction
        self.octaveDirection = octaveDirection
        self.printsLine = printsLine
        self.lineEnd = lineEnd
        self.endLength = endLength
        self.editorial = editorial
        self.sourceLocation = sourceLocation
    }

    public var sourceKey: SourceKey {
        .init(direction: occurrenceID.sourceID, elementOrdinal: elementOrdinal)
    }
}

/// The input already includes source association and traversal continuity.
public struct ScoreDirectionLinePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let endpoints: [ScoreDirectionLineEndpoint]
        public init(endpoints: [ScoreDirectionLineEndpoint]) { self.endpoints = endpoints }
    }

    public let sourceSpans: [Span]
    public let performedSpans: [Span]
    public let unresolvedSourceEndpoints: [ScoreDirectionLineEndpoint]

    public init(sourceSpans: [Span] = [], performedSpans: [Span] = [],
                unresolvedSourceEndpoints: [ScoreDirectionLineEndpoint] = []) {
        self.sourceSpans = sourceSpans
        self.performedSpans = performedSpans
        self.unresolvedSourceEndpoints = unresolvedSourceEndpoints
    }
}
