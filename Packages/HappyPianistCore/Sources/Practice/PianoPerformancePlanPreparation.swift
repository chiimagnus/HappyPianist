import CryptoKit
import MusicCore
import Foundation
import MusicXML

public struct PianoPerformancePlanningConfiguration: Codable, Equatable, Sendable {
    public static let currentAlgorithmID = "r1-bimanual-fingering-v2"
    public let algorithmID: String
    public let keyboardSHA256: String
    public let leadInSeconds: Double
    public let mechanicalTiming: PianoMechanicalContactTimeline.Timing
    public let motionLimits: PianoFingeringPlanner.MotionLimits
    public let search: PianoFingeringPlanner.JointSearchOptions
    public let candidateIndex: Int

    public init(keyboardSHA256: String, leadInSeconds: Double = 1,
                mechanicalTiming: PianoMechanicalContactTimeline.Timing = .r1,
                motionLimits: PianoFingeringPlanner.MotionLimits = .init(),
                search: PianoFingeringPlanner.JointSearchOptions = .init(), candidateIndex: Int = 0) {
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

/// Geometry comes from the caller's one verified piano resource, never from a staff-pitch model.
public struct PianoPerformancePlanningRequest: Equatable, Sendable {
    public let configuration: PianoPerformancePlanningConfiguration
    public let keyboardLayout: PianoFingeringKeyboardLayout

    public init(configuration: PianoPerformancePlanningConfiguration, keyboardLayout: PianoFingeringKeyboardLayout) {
        self.configuration = configuration
        self.keyboardLayout = keyboardLayout
    }

    public init(keyboardLayout: PianoFingeringKeyboardLayout, keyboardSHA256: String,
                leadInSeconds: Double = 1, search: PianoFingeringPlanner.JointSearchOptions = .init(),
                candidateIndex: Int = 0) {
        self.keyboardLayout = keyboardLayout
        configuration = .init(keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
            search: search, candidateIndex: candidateIndex)
    }

    public var isValid: Bool { configuration.isValid && keyboardLayout.isCanonicalPiano }
}

public struct PianoPerformancePlanningRecord: Codable, Equatable, Sendable {
    public let configuration: PianoPerformancePlanningConfiguration
    public let examinedTransitions: Int
    public let prunedStates: Int
    public let availableCandidates: Int
}

/// A chosen performance decision. Source MusicXML fingerings remain separately on the stroke.
public struct ScorePhysicalKeyPerformance: Codable, Equatable, Sendable {
    public let finger: Int
    public let fingeringSource: PianoFingeringPlanner.Source
    public let mechanicalGate: PianoMechanicalContactTimeline.Gate
}

public struct PianoPerformancePlanningDiagnostic: Codable, Sendable {
    public let status: PianoFingeringPlanner.JointSearchStatus
    public let configuration: PianoPerformancePlanningConfiguration
    public let sourcePlanID: ScorePerformancePlanID
    public let sourceIdentity: ScorePerformanceSourceIdentity
    public let examinedTransitions: Int
    public let prunedStates: Int
    public let failedOccurrenceIDs: [String]
    public let constraintWitness: PianoFingeringPlanner.JointConstraintWitness?
    public let logicalNotes: [ScorePerformanceNoteEvent]
    public let physicalStrokes: [ScorePhysicalKeyStroke]
    public let mechanicalGates: [PianoMechanicalContactTimeline.Gate]
}

public enum PianoPerformancePlanningFailure: Error, LocalizedError, Sendable {
    case invalidInput
    case search(PianoPerformancePlanningDiagnostic)
    case unavailableCandidate(Int, Int)
    case invalidPlan([ScorePerformanceApproximation])

    public var errorDescription: String? {
        switch self {
        case .invalidInput: "R1 planning requires one valid source plan, verified keyboard and current explicit planning inputs."
        case let .search(result):
            "R1 joint hand/fingering search: \(result.status.rawValue); transitions=\(result.examinedTransitions); pruned=\(result.prunedStates); occurrences=\(result.failedOccurrenceIDs.prefix(8).joined(separator: ","))"
        case let .unavailableCandidate(index, count):
            "R1 joint candidate \(index) is unavailable; the bounded search returned \(count) complete candidates."
        case let .invalidPlan(issues):
            "R1 planned physical ownership is inconsistent: " + issues.map(\.reason).joined(separator: ";")
        }
    }
}

enum PianoPerformancePlanPreparation {
    static func prepare(_ source: ScorePerformancePlan, guides: [PianoHighlightGuide], steps: [PracticeStep],
                        request: PianoPerformancePlanningRequest) throws -> ScorePerformancePlan {
        try Task.checkCancellation()
        guard request.isValid, let physical = source.physicalKeyPlan, physical.planning == nil,
              source.physicalKeyValidationIssues.isEmpty else { throw PianoPerformancePlanningFailure.invalidInput }
        let configuration = request.configuration
        let tempo = MusicXMLTempoMap(performanceEvents: source.tempoEvents)
        let timeline = AutoplayPerformanceTimeline.build(plan: source, guideProjection: guides,
            stepProjection: steps, tempoMap: tempo, practiceHandMode: .both)
        let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
        let native = PianoKeyContactTimeline(plan: source, timeline: timeline, schedule: schedule,
            guideProjection: guides, stepProjection: steps)
        guard native.contacts.count == physical.strokes.count else { throw PianoPerformancePlanningFailure.invalidInput }
        let mechanical = try PianoMechanicalContactTimeline(nativeContacts: native,
            leadInSeconds: configuration.leadInSeconds, timing: configuration.mechanicalTiming)
        let notes = Dictionary(uniqueKeysWithValues: source.noteEvents.map { ($0.id, $0) })
        let hardOwners = Dictionary(uniqueKeysWithValues: physical.strokes.map { stroke in
            let hands = stroke.owners.compactMap { owner -> ScoreHand? in
                guard let note = notes[owner.noteEventID], note.handAssignment.hand != .unknown,
                      [ScoreHandAssignmentProvenance.score, .user, .teacher].contains(note.handAssignment.provenance)
                else { return nil }
                return note.handAssignment.hand
            }
            return (stroke.id.description, hands)
        })
        let result = try PianoFingeringPlanner(motionLimits: configuration.motionLimits).jointPlans(
            contacts: mechanical.contacts, keyboardLayout: request.keyboardLayout,
            hardOwnerHands: hardOwners, options: configuration.search)
        guard result.status == .complete else {
            let failed = Set(result.failedOccurrenceIDs)
            let witnessStrokes = physical.strokes.filter { failed.contains($0.id.description) }
            let ownerIDs = Set(witnessStrokes.flatMap { $0.owners.map(\.noteEventID) })
            throw PianoPerformancePlanningFailure.search(.init(status: result.status, configuration: configuration,
                sourcePlanID: source.id, sourceIdentity: source.sourceScoreIdentity,
                examinedTransitions: result.examinedTransitions, prunedStates: result.prunedStates,
                failedOccurrenceIDs: result.failedOccurrenceIDs, constraintWitness: result.constraintWitness,
                logicalNotes: source.noteEvents.filter { ownerIDs.contains($0.id) },
                physicalStrokes: witnessStrokes,
                mechanicalGates: mechanical.gates.filter { failed.contains($0.occurrenceID) }))
        }
        guard result.candidates.indices.contains(configuration.candidateIndex) else {
            throw PianoPerformancePlanningFailure.unavailableCandidate(configuration.candidateIndex, result.candidates.count)
        }
        let chosen = Dictionary(uniqueKeysWithValues: result.candidates[configuration.candidateIndex].results.map {
            ($0.occurrenceID, $0.resolution)
        })
        let gates = Dictionary(uniqueKeysWithValues: mechanical.gates.map { ($0.occurrenceID, $0) })
        let strokes = try physical.strokes.map { stroke -> ScorePhysicalKeyStroke in
            guard case let .planned(hand, finger, fingeringSource) = chosen[stroke.id.description],
                  let gate = gates[stroke.id.description] else { throw PianoPerformancePlanningFailure.invalidInput }
            let assignment = hand == stroke.handAssignment.hand ? stroke.handAssignment
                : ScoreHandAssignment(hand: hand, provenance: .heuristic)
            return .init(id: stroke.id, attackEventIDs: stroke.attackEventIDs,
                midiNote: stroke.midiNote, velocity: stroke.velocity, onTick: stroke.onTick,
                physicalReleaseTick: stroke.physicalReleaseTick, owners: stroke.owners,
                handAssignment: assignment, handSourceEventID: stroke.handSourceEventID,
                fingerings: stroke.fingerings, rearmForEventID: stroke.rearmForEventID,
                provenance: stroke.provenance + [.init(kind: .interpretationProfile,
                    sourceIdentity: stroke.id.description,
                    detail: "joint-hand-fingering:" + configuration.algorithmID)],
                sourceHandAssignment: stroke.sourceHandAssignment,
                performance: .init(finger: finger, fingeringSource: fingeringSource, mechanicalGate: gate))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let inputIdentity = SHA256.hash(data: try encoder.encode(configuration)).map { String(format: "%02x", $0) }.joined()
        let suffix = "|" + physical.interpretationProfileID
        guard source.id.rawValue.hasSuffix(suffix) else { throw PianoPerformancePlanningFailure.invalidInput }
        let planID = String(source.id.rawValue.dropLast(suffix.count))
            + "|" + configuration.algorithmID + ":" + inputIdentity + suffix
        let plan = ScorePerformancePlan(id: .init(rawValue: planID), sourceScoreIdentity: source.sourceScoreIdentity,
            order: source.order, resolution: source.resolution, noteEvents: source.noteEvents,
            tempoEvents: source.tempoEvents, controllerEvents: source.controllerEvents,
            annotations: source.annotations, approximations: source.approximations,
            physicalKeyPlan: .init(interpretationProfileID: physical.interpretationProfileID, strokes: strokes,
                issues: physical.issues, planning: .init(configuration: configuration,
                    examinedTransitions: result.examinedTransitions, prunedStates: result.prunedStates,
                    availableCandidates: result.candidates.count)))
        let issues = plan.physicalKeyValidationIssues
        guard issues.isEmpty else { throw PianoPerformancePlanningFailure.invalidPlan(issues) }
        return plan
    }
}
