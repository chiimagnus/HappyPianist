public enum ScoreHand: String, CaseIterable, Codable, Sendable {
    case right
    case left
    case unknown
}

public enum ScoreHandAssignmentProvenance: String, Codable, Equatable, Hashable, Sendable {
    case score
    case user
    case teacher
    case heuristic
    case unresolved
}

public struct ScoreHandAssignment: Codable, Equatable, Hashable, Sendable {
    public let hand: ScoreHand
    public let provenance: ScoreHandAssignmentProvenance
    public let confidence: Double?

    public init(
        hand: ScoreHand,
        provenance: ScoreHandAssignmentProvenance,
        confidence: Double? = nil
    ) {
        self.hand = hand
        self.provenance = provenance
        self.confidence = confidence.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
    }

    public static let unknown = ScoreHandAssignment(hand: .unknown, provenance: .unresolved)
}

public struct ScoreSourceMeasureID: Codable, Equatable, Hashable, Sendable {
    public let partID: String
    public let sourceMeasureIndex: Int
    public let sourceNumberToken: String?

    public init(partID: String, sourceMeasureIndex: Int, sourceNumberToken: String? = nil) {
        self.partID = partID
        self.sourceMeasureIndex = max(0, sourceMeasureIndex)
        self.sourceNumberToken = sourceNumberToken
    }
}

public struct ScoreMeasureOccurrenceID: Codable, Equatable, Hashable, Sendable {
    public let sourceMeasureID: ScoreSourceMeasureID
    public let occurrenceIndex: Int

    public init(sourceMeasureID: ScoreSourceMeasureID, occurrenceIndex: Int) {
        self.sourceMeasureID = sourceMeasureID
        self.occurrenceIndex = max(0, occurrenceIndex)
    }
}


public struct ScoreSourceLocation: Equatable, Hashable, Sendable {
    public let measure: ScoreMeasureOccurrenceID
    public let elementPath: [Int]?

    public init(measure: ScoreMeasureOccurrenceID, elementPath: [Int]? = nil) {
        self.measure = measure
        self.elementPath = elementPath
    }

    /// Source order only disambiguates simultaneous written positions. It is
    /// not a musical clock and does not change any source or performance ID.
    public func isAfter(_ other: Self) -> Bool {
        if measure.occurrenceIndex != other.measure.occurrenceIndex {
            return measure.occurrenceIndex > other.measure.occurrenceIndex
        }
        let a = measure.sourceMeasureID, b = other.measure.sourceMeasureID
        if a.sourceMeasureIndex != b.sourceMeasureIndex {
            return a.sourceMeasureIndex > b.sourceMeasureIndex
        }
        guard a.partID == b.partID, let path = elementPath else { return false }
        guard let boundary = other.elementPath else { return false }
        return boundary.lexicographicallyPrecedes(path)
    }
}

public struct ScorePerformanceTempoEvent: Codable, Equatable, Sendable {
    public let sourceDirectionID: ScoreDirectionSourceID?
    public let performedOccurrenceIndex: Int
    public let tick: Int
    public let quarterBPM: Double
    public let endTick: Int?
    public let endQuarterBPM: Double?

    public init(
        sourceDirectionID: ScoreDirectionSourceID?,
        performedOccurrenceIndex: Int,
        tick: Int,
        quarterBPM: Double,
        endTick: Int?,
        endQuarterBPM: Double?
    ) {
        self.sourceDirectionID = sourceDirectionID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.quarterBPM = quarterBPM
        self.endTick = endTick
        self.endQuarterBPM = endQuarterBPM
    }
}
