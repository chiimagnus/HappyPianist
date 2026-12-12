import Foundation

public enum PianoFingeringSource: String, Codable, Equatable, Sendable {
    case score
    case planned
}

public struct PianoFingeringMotionLimits: Codable, Equatable, Sendable {
    public let maximumHandSpanMeters: Double

    /// An engineering contact-span model, not a universal anatomical reach limit.
    public init(maximumHandSpanMeters: Double = 0.20) {
        self.maximumHandSpanMeters = maximumHandSpanMeters.isFinite ? max(0, maximumHandSpanMeters) : 0
    }
}

/// These bounds limit search; the engineering contact-span gate remains unchanged.
public struct PianoFingeringSearchOptions: Codable, Equatable, Sendable {
    public let maximumStates: Int
    public let maximumStatesPerHandConfiguration: Int
    public let maximumCandidates: Int
    public let maximumTransitions: Int
    public let changedHeuristicHandCost: Double
    public let explorationOccurrenceIDs: [String]

    public init(maximumStates: Int = 128, maximumStatesPerHandConfiguration: Int = 16,
                maximumCandidates: Int = 8, maximumTransitions: Int = 5_000_000,
                changedHeuristicHandCost: Double = 0.5, explorationOccurrenceIDs: [String] = []) {
        self.maximumStates = maximumStates
        self.maximumStatesPerHandConfiguration = maximumStatesPerHandConfiguration
        self.maximumCandidates = maximumCandidates
        self.maximumTransitions = maximumTransitions
        self.changedHeuristicHandCost = changedHeuristicHandCost
        self.explorationOccurrenceIDs = explorationOccurrenceIDs.sorted()
    }

    public var isValid: Bool {
        (1...1_024).contains(maximumStates)
            && (1...maximumStates).contains(maximumStatesPerHandConfiguration)
            && (1...maximumStates).contains(maximumCandidates)
            && (1...50_000_000).contains(maximumTransitions)
            && changedHeuristicHandCost.isFinite && changedHeuristicHandCost >= 0
            && explorationOccurrenceIDs.count <= 32
            && Set(explorationOccurrenceIDs).count == explorationOccurrenceIDs.count
            && explorationOccurrenceIDs.allSatisfy { !$0.isEmpty }
    }
}
