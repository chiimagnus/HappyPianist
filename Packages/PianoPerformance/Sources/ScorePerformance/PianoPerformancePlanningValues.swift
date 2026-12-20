import Foundation

public struct PianoPerformancePlanningConfiguration: Codable, Equatable, Sendable {
    public static let currentAlgorithmID = "r1-bimanual-fingering-v3"
    public static let retainedHandAlgorithmID = "r1-retained-hand-fingering-v2"
    public static let coupledDamperAlgorithmID = PianoDamperInterpretation.jointFingeringV2.planningAlgorithmID

    public var couplesFingeringAndDamper: Bool { algorithmID == Self.coupledDamperAlgorithmID }

    public func matchesDamperInterpretation(_ interpretation: PianoDamperInterpretation?) -> Bool {
        isValid && (couplesFingeringAndDamper ? .jointFingeringV2 : nil) == interpretation
    }
    // 旧归档会从原谱重算并逐值比对；只保留仍在读取的规划身份。
    private static let archivedAlgorithmID = "r1-bimanual-fingering-v2"
    private static let archivedRetainedHandAlgorithmID = "r1-retained-hand-fingering-v1"

    public var revisitsInferredHands: Bool {
        algorithmID == Self.retainedHandAlgorithmID || algorithmID == Self.archivedRetainedHandAlgorithmID
    }

    package var usesTransitionContext: Bool {
        algorithmID == Self.currentAlgorithmID || algorithmID == Self.retainedHandAlgorithmID || couplesFingeringAndDamper
    }

    package var basisAlgorithmID: String {
        couplesFingeringAndDamper ? Self.coupledDamperAlgorithmID
            : (usesTransitionContext ? Self.currentAlgorithmID : Self.archivedAlgorithmID)
    }
    public let algorithmID: String
    public let keyboardSHA256: String
    public let leadInSeconds: Double
    public let mechanicalTiming: PianoMechanicalTiming
    public let motionLimits: PianoFingeringMotionLimits
    public let search: PianoFingeringSearchOptions
    public let candidateIndex: Int
    public let retaining: RetainedCandidate?
    public let repeatTurn: RepeatTurn?

    /// An explicitly chosen performed occurrence, not every visit to a written note.
    public struct RepeatTurn: Codable, Equatable, Sendable {
        public let releasingOccurrenceID: String
        public let usesSustain: Bool

        public init(releasingOccurrenceID: String, usesSustain: Bool) {
            self.releasingOccurrenceID = releasingOccurrenceID
            self.usesSustain = usesSustain
        }
    }

    /// Fixed baseline for a focused, same-score change. No hand or finger overrides are encoded.
    public struct RetainedCandidate: Codable, Equatable, Sendable {
        public let index: Int
        public let explorationOccurrenceIDs: [String]
        public let canonicalPlanSHA256: String

        public init(index: Int, explorationOccurrenceIDs: [String] = [], canonicalPlanSHA256: String) {
            self.index = index
            self.explorationOccurrenceIDs = explorationOccurrenceIDs
            self.canonicalPlanSHA256 = canonicalPlanSHA256
        }
    }

    public init(keyboardSHA256: String, leadInSeconds: Double = 1,
                mechanicalTiming: PianoMechanicalTiming = .r1,
                motionLimits: PianoFingeringMotionLimits = .init(),
                search: PianoFingeringSearchOptions = .init(), candidateIndex: Int = 0,
                retaining: RetainedCandidate? = nil) {
        self.init(keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
                  mechanicalTiming: mechanicalTiming, motionLimits: motionLimits, search: search,
                  candidateIndex: candidateIndex, retaining: retaining, revisitsInferredHands: false)
    }

    public init(keyboardSHA256: String, leadInSeconds: Double,
                mechanicalTiming: PianoMechanicalTiming, motionLimits: PianoFingeringMotionLimits,
                search: PianoFingeringSearchOptions, candidateIndex: Int,
                retaining: RetainedCandidate?, revisitsInferredHands: Bool) {
        self.init(algorithmID: revisitsInferredHands ? Self.retainedHandAlgorithmID : Self.currentAlgorithmID,
                  keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds, mechanicalTiming: mechanicalTiming,
                  motionLimits: motionLimits, search: search, candidateIndex: candidateIndex, retaining: retaining)
    }

    private init(algorithmID: String, keyboardSHA256: String, leadInSeconds: Double,
                 mechanicalTiming: PianoMechanicalTiming, motionLimits: PianoFingeringMotionLimits,
                 search: PianoFingeringSearchOptions, candidateIndex: Int, retaining: RetainedCandidate?,
                 repeatTurn: RepeatTurn? = nil) {
        self.algorithmID = algorithmID
        self.keyboardSHA256 = keyboardSHA256
        self.leadInSeconds = leadInSeconds
        self.mechanicalTiming = mechanicalTiming
        self.motionLimits = motionLimits
        self.search = search
        self.candidateIndex = candidateIndex
        self.retaining = retaining
        self.repeatTurn = repeatTurn
    }

    public func interpretingRepeatTurn(_ turn: RepeatTurn?) -> Self {
        Self(algorithmID: algorithmID, keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
             mechanicalTiming: mechanicalTiming, motionLimits: motionLimits, search: search,
             candidateIndex: candidateIndex, retaining: retaining, repeatTurn: turn)
    }

    public func couplingFingeringAndDamper() -> Self {
        Self(algorithmID: Self.coupledDamperAlgorithmID, keyboardSHA256: keyboardSHA256,
             leadInSeconds: leadInSeconds, mechanicalTiming: mechanicalTiming, motionLimits: motionLimits,
             search: search, candidateIndex: candidateIndex, retaining: retaining, repeatTurn: repeatTurn)
    }

    package func selecting(_ index: Int) -> Self {
        Self(algorithmID: algorithmID, keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
             mechanicalTiming: mechanicalTiming, motionLimits: motionLimits, search: search,
             candidateIndex: index, retaining: retaining, repeatTurn: repeatTurn)
    }

    package func rebuildingBasis(index: Int, search: PianoFingeringSearchOptions) -> Self {
        Self(algorithmID: basisAlgorithmID, keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
             mechanicalTiming: mechanicalTiming, motionLimits: motionLimits, search: search,
             candidateIndex: index, retaining: nil, repeatTurn: repeatTurn)
    }

    package func retaining(_ origin: RetainedCandidate, search: PianoFingeringSearchOptions,
                           revisitsInferredHands: Bool) -> Self {
        let algorithm = revisitsInferredHands
            ? (usesTransitionContext ? Self.retainedHandAlgorithmID : Self.archivedRetainedHandAlgorithmID)
            : basisAlgorithmID
        return Self(algorithmID: algorithm, keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
                    mechanicalTiming: mechanicalTiming, motionLimits: motionLimits, search: search,
                    candidateIndex: 0, retaining: origin, repeatTurn: repeatTurn)
    }

    public var isValid: Bool {
        func digest(_ value: String) -> Bool {
            value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        return (algorithmID == Self.currentAlgorithmID || algorithmID == Self.archivedAlgorithmID
                || (revisitsInferredHands && retaining != nil)
                || (couplesFingeringAndDamper && retaining == nil && search.explorationOccurrenceIDs.isEmpty))
            && digest(keyboardSHA256)
            && leadInSeconds.isFinite && leadInSeconds >= mechanicalTiming.attackSeconds
            && mechanicalTiming == .r1 && motionLimits == .init()
            && search.isValid && (0..<search.maximumCandidates).contains(candidateIndex)
            && (repeatTurn.map { !$0.releasingOccurrenceID.isEmpty && !couplesFingeringAndDamper
                && retaining == nil && search.explorationOccurrenceIDs.isEmpty } ?? true)
            && (retaining.map { (0..<search.maximumCandidates).contains($0.index)
                && $0.explorationOccurrenceIDs == $0.explorationOccurrenceIDs.sorted()
                && PianoFingeringSearchOptions(explorationOccurrenceIDs: $0.explorationOccurrenceIDs).isValid
                && digest($0.canonicalPlanSHA256) && !search.explorationOccurrenceIDs.isEmpty
                && search.explorationOccurrenceIDs == search.explorationOccurrenceIDs.sorted() } ?? true)
    }
}

public struct PianoPerformancePlanningRecord: Codable, Equatable, Sendable {
    public let configuration: PianoPerformancePlanningConfiguration
    public let examinedTransitions: Int
    public let prunedStates: Int
    public let availableCandidates: Int

    public init(configuration: PianoPerformancePlanningConfiguration, examinedTransitions: Int,
                prunedStates: Int, availableCandidates: Int) {
        self.configuration = configuration
        self.examinedTransitions = examinedTransitions
        self.prunedStates = prunedStates
        self.availableCandidates = availableCandidates
    }
}

/// A chosen performance decision. Source fingerings remain separately on the stroke.
public struct ScorePhysicalKeyPerformance: Codable, Equatable, Sendable {
    public let finger: Int
    public let fingeringSource: PianoFingeringSource
    public let mechanicalGate: PianoMechanicalGate

    public init(finger: Int, fingeringSource: PianoFingeringSource, mechanicalGate: PianoMechanicalGate) {
        self.finger = finger
        self.fingeringSource = fingeringSource
        self.mechanicalGate = mechanicalGate
    }
}
