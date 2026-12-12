import Foundation

public struct PianoPerformancePlanningConfiguration: Codable, Equatable, Sendable {
    public static let currentAlgorithmID = "r1-bimanual-fingering-v2"
    public let algorithmID: String
    public let keyboardSHA256: String
    public let leadInSeconds: Double
    public let mechanicalTiming: PianoMechanicalTiming
    public let motionLimits: PianoFingeringMotionLimits
    public let search: PianoFingeringSearchOptions
    public let candidateIndex: Int

    public init(keyboardSHA256: String, leadInSeconds: Double = 1,
                mechanicalTiming: PianoMechanicalTiming = .r1,
                motionLimits: PianoFingeringMotionLimits = .init(),
                search: PianoFingeringSearchOptions = .init(), candidateIndex: Int = 0) {
        algorithmID = Self.currentAlgorithmID
        self.keyboardSHA256 = keyboardSHA256
        self.leadInSeconds = leadInSeconds
        self.mechanicalTiming = mechanicalTiming
        self.motionLimits = motionLimits
        self.search = search
        self.candidateIndex = candidateIndex
    }

    public var isValid: Bool {
        algorithmID == Self.currentAlgorithmID
            && keyboardSHA256.count == 64 && keyboardSHA256.allSatisfy { $0.isHexDigit && !$0.isUppercase }
            && leadInSeconds.isFinite && leadInSeconds >= mechanicalTiming.attackSeconds
            && mechanicalTiming == .r1 && motionLimits == .init()
            && search.isValid && (0..<search.maximumCandidates).contains(candidateIndex)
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
