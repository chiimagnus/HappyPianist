import CryptoKit
import MusicCore
import Foundation
import ScorePerformance

/// Geometry comes from the caller's one verified piano resource, never from a staff-pitch model.
public struct PianoPerformancePlanningRequest: Equatable, Sendable {
    public let configuration: PianoPerformancePlanningConfiguration
    public let keyboardLayout: PianoFingeringKeyboardLayout
    private let verifiedHandModeKeyboard: Bool

    public init(configuration: PianoPerformancePlanningConfiguration, keyboardLayout: PianoFingeringKeyboardLayout) {
        self.configuration = configuration
        self.keyboardLayout = keyboardLayout
        verifiedHandModeKeyboard = false
    }

    /// The retained-hand mode must use the actual canonical keyboard bytes.
    public init(configuration: PianoPerformancePlanningConfiguration, keyboardGeometryBytes: Data) throws {
        let actual = SHA256.hash(data: keyboardGeometryBytes).map { String(format: "%02x", $0) }.joined()
        guard actual == configuration.keyboardSHA256 else { throw PianoPerformancePlanningFailure.invalidInput }
        self.configuration = configuration
        keyboardLayout = try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardGeometryBytes)
        verifiedHandModeKeyboard = configuration.revisitsInferredHands
    }

    public init(keyboardLayout: PianoFingeringKeyboardLayout, keyboardSHA256: String,
                leadInSeconds: Double = 1, search: PianoFingeringSearchOptions = .init(),
                candidateIndex: Int = 0) {
        self.keyboardLayout = keyboardLayout
        verifiedHandModeKeyboard = false
        configuration = .init(keyboardSHA256: keyboardSHA256, leadInSeconds: leadInSeconds,
            search: search, candidateIndex: candidateIndex)
    }

    public var isValid: Bool {
        configuration.isValid && keyboardLayout.isCanonicalPiano &&
            (!configuration.revisitsInferredHands || verifiedHandModeKeyboard)
    }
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
    public let mechanicalGates: [PianoMechanicalGate]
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

public enum PianoPerformancePlanPreparation {
    /// Canonical value digest: binds the exact score, clock, keyboard and every chosen assignment.
    private static func retention(for plan: ScorePerformancePlan) throws -> PianoPerformancePlanningConfiguration.RetainedCandidate {
        guard let planning = plan.physicalKeyPlan?.planning,
              planning.configuration.retaining == nil else { throw PianoPerformancePlanningFailure.invalidInput }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let digest = SHA256.hash(data: try encoder.encode(plan)).map { String(format: "%02x", $0) }.joined()
        return .init(index: planning.configuration.candidateIndex,
                     explorationOccurrenceIDs: planning.configuration.search.explorationOccurrenceIDs,
                     canonicalPlanSHA256: digest)
    }

    public static func prepare(_ source: ScorePerformancePlan, request: PianoPerformancePlanningRequest,
                               writtenVoices: [ScoreSourceNoteID: String] = [:],
                               damperBridges: [String: PianoFingerDamperBridge] = [:]) throws -> ScorePerformancePlan {
        try selected(source, request: request, writtenVoices: writtenVoices, all: false,
                     damperBridges: damperBridges)[0]
    }

    /// A local repeat interpretation must not turn the rest of the performance into a new fingering plan.
    public static func verifyRepeatTurnFingering(_ plan: ScorePerformancePlan, basis: ScorePerformancePlan?,
                                                request: PianoPerformancePlanningRequest,
                                                writtenVoices: [ScoreSourceNoteID: String]) throws {
        guard let turn = request.configuration.repeatTurn else { return }
        let configuration = request.configuration.interpretingRepeatTurn(nil)
        guard let basis, let played = plan.physicalKeyPlan?.strokes,
              let departure = basis.noteEvents.first(where: { $0.id.description == turn.releasingOccurrenceID }),
              let arrival = basis.noteEvents.first(where: {
                  $0.sourceNoteID.partID == departure.sourceNoteID.partID && $0.staff == departure.staff &&
                  $0.voice == departure.voice && $0.performedOnTick == departure.performedOffTick
              }),
              let from = played.first(where: { $0.id == departure.id }),
              let to = played.first(where: { $0.id == arrival.id }),
              from.handAssignment.hand == to.handAssignment.hand else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        let reference = try prepare(basis, request: .init(configuration: configuration, keyboardLayout: request.keyboardLayout),
                                    writtenVoices: writtenVoices)
        guard let original = reference.physicalKeyPlan?.strokes, original.count == played.count,
              zip(original, played).allSatisfy({ a, b in
                  guard a.id == b.id, let before = a.performance, let after = b.performance else { return false }
                  if a.id.description != turn.releasingOccurrenceID { return a == b }
                  return a.handAssignment == b.handAssignment && before.finger == after.finger &&
                      before.fingeringSource == after.fingeringSource &&
                      before.mechanicalGate.attackStart == after.mechanicalGate.attackStart &&
                      before.mechanicalGate.noteOn == after.mechanicalGate.noteOn
              }) else { throw PianoPerformancePlanningFailure.invalidInput }
    }

    /// Validates an already chosen performance without searching for, ranking, or replacing its fingers.
    /// The authored score preparation still owns the original logical and physical facts.
    public static func validateFrozen(_ plan: ScorePerformancePlan, against source: ScorePerformancePlan,
                                      request: PianoPerformancePlanningRequest,
                                      damperBridges: [String: PianoFingerDamperBridge] = [:]) throws {
        guard request.isValid, let original = source.physicalKeyPlan, original.planning == nil,
              let saved = plan.physicalKeyPlan, saved.planning?.configuration == request.configuration,
              saved.strokes.count == original.strokes.count else { throw PianoPerformancePlanningFailure.invalidInput }
        let suffix = "|" + original.interpretationProfileID
        let identityPrefix = String(source.id.rawValue.dropLast(suffix.count)) + "|" + request.configuration.algorithmID + ":"
        let inputIdentity = plan.id.rawValue.dropFirst(identityPrefix.count).dropLast(suffix.count)
        guard source.id.rawValue.hasSuffix(suffix), plan.id.rawValue.hasPrefix(identityPrefix),
              plan.id.rawValue.hasSuffix(suffix), inputIdentity.utf8.count == 64,
              inputIdentity.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw PianoPerformancePlanningFailure.invalidInput }

        let mechanical = try mechanicalTimeline(for: source, configuration: request.configuration)
        let gates = Dictionary(uniqueKeysWithValues: mechanical.gates.map { ($0.occurrenceID, $0) })
        let contacts = Dictionary(uniqueKeysWithValues: mechanical.contacts.contacts.map { ($0.occurrenceID, $0) })
        let planner = PianoFingeringPlanner(motionLimits: request.configuration.motionLimits)
        var assigned: [PianoFingeringPlanner.ResolvedContact] = []
        for (initial, frozen) in zip(original.strokes, saved.strokes) {
            try Task.checkCancellation()
            let occurrence = initial.id.description
            let hand = frozen.handAssignment.hand
            guard let performance = frozen.performance, let gate = gates[occurrence],
                  let contact = contacts[occurrence], let key = request.keyboardLayout.key(forMIDINote: initial.midiNote),
                  hand == .left || hand == .right, (1...5).contains(performance.finger),
                  case let .finger(writtenFinger) = planner.manualFingering(for: contact, hand: hand),
                  writtenFinger == nil || writtenFinger == performance.finger,
                  frozen == chosenStroke(initial, hand: hand, finger: performance.finger,
                    fingeringSource: writtenFinger == nil ? .planned : .score, gate: gate,
                    configuration: request.configuration)
            else { throw PianoPerformancePlanningFailure.invalidInput }
            assigned.append(.init(contact: contact, hand: hand, key: key, onsetSeconds: gate.attackStart,
                                  releaseSeconds: gate.releaseEnd, manualFinger: performance.finger))
        }
        try planner.validateFrozenContacts(assigned)
        if request.configuration.couplesFingeringAndDamper {
            guard try coupledIdentity(configuration: request.configuration, strokes: saved.strokes,
                                      bridges: damperBridges) == inputIdentity else {
                throw PianoPerformancePlanningFailure.invalidInput
            }
        } else if !damperBridges.isEmpty {
            throw PianoPerformancePlanningFailure.invalidInput
        }
    }

    private static func coupledIdentity(configuration: PianoPerformancePlanningConfiguration,
                                        strokes: [ScorePhysicalKeyStroke],
                                        bridges: [String: PianoFingerDamperBridge]) throws -> String {
        struct Input: Encodable {
            let configuration: PianoPerformancePlanningConfiguration
            let strokes: [ScorePhysicalKeyStroke]
            let bridges: [String: PianoFingerDamperBridge]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(Input(configuration: configuration, strokes: strokes, bridges: bridges))
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func mechanicalTimeline(for source: ScorePerformancePlan,
        configuration: PianoPerformancePlanningConfiguration) throws -> PianoMechanicalContactTimeline {
        let tempo = ScoreTempoMap(performanceEvents: source.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: source, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
        let native = PianoKeyContactTimeline(plan: source, timeline: timeline, schedule: schedule)
        guard native.contacts.count == source.physicalKeyPlan?.strokes.count else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        return try PianoMechanicalContactTimeline(nativeContacts: native,
            leadInSeconds: configuration.leadInSeconds, timing: configuration.mechanicalTiming)
    }

    private static func chosenStroke(_ stroke: ScorePhysicalKeyStroke, hand: ScoreHand, finger: Int,
                                     fingeringSource: PianoFingeringSource, gate: PianoMechanicalGate,
                                     configuration: PianoPerformancePlanningConfiguration) -> ScorePhysicalKeyStroke {
        let assignment = hand == stroke.handAssignment.hand ? stroke.handAssignment
            : ScoreHandAssignment(hand: hand, provenance: .heuristic)
        return .init(id: stroke.id, attackEventIDs: stroke.attackEventIDs,
            midiNote: stroke.midiNote, velocity: stroke.velocity, onTick: stroke.onTick,
            physicalReleaseTick: stroke.physicalReleaseTick, owners: stroke.owners,
            handAssignment: assignment, handSourceEventID: stroke.handSourceEventID,
            fingerings: stroke.fingerings, rearmForEventID: stroke.rearmForEventID,
            provenance: stroke.provenance + [.init(kind: .interpretationProfile,
                sourceIdentity: stroke.id.description,
                detail: "joint-hand-fingering:" + configuration.basisAlgorithmID)],
            sourceHandAssignment: stroke.sourceHandAssignment,
            performance: .init(finger: finger, fingeringSource: fingeringSource, mechanicalGate: gate))
    }

    /// Revisit inferred digits only. Rebuild the same basis on replay; no per-note overrides.
    public static func retainedPlans(source: ScorePerformancePlan, keyboard: PianoFingeringKeyboardLayout,
                                     basis: ScorePerformancePlan, focus: [String],
                                     writtenVoices: [ScoreSourceNoteID: String] = [:]) throws -> [ScorePerformancePlan] {
        let configuration = try retainedConfiguration(basis: basis, focus: focus, revisitsInferredHands: false)
        return try selected(source, request: .init(configuration: configuration, keyboardLayout: keyboard),
                            writtenVoices: writtenVoices, all: true)
    }

    /// Reconsider hand and digit only for the declared inferred scope. The returned
    /// plan replays via prepare from its own configuration and original score.
    public static func retainedHandPlans(source: ScorePerformancePlan, keyboardGeometryBytes: Data,
                                         basis: ScorePerformancePlan, focus: [String],
                                         writtenVoices: [ScoreSourceNoteID: String] = [:]) throws -> [ScorePerformancePlan] {
        let configuration = try retainedConfiguration(basis: basis, focus: focus, revisitsInferredHands: true)
        let request = try PianoPerformancePlanningRequest(configuration: configuration,
                                                           keyboardGeometryBytes: keyboardGeometryBytes)
        return try selected(source, request: request, writtenVoices: writtenVoices, all: true)
    }

    private static func retainedConfiguration(basis: ScorePerformancePlan, focus: [String],
                                              revisitsInferredHands: Bool) throws -> PianoPerformancePlanningConfiguration {
        guard let old = basis.physicalKeyPlan, let prior = old.planning?.configuration,
              eligible(focus, in: old) else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        let s = prior.search
        let search = PianoFingeringSearchOptions(maximumStates: s.maximumStates,
            maximumStatesPerHandConfiguration: s.maximumStatesPerHandConfiguration,
            maximumCandidates: s.maximumCandidates, maximumTransitions: s.maximumTransitions,
            changedHeuristicHandCost: s.changedHeuristicHandCost, explorationOccurrenceIDs: focus)
        return prior.retaining(try retention(for: basis), search: search, revisitsInferredHands: revisitsInferredHands)
    }

    private static func eligible(_ focus: [String], in physical: ScorePhysicalKeyPlan) -> Bool {
        guard !focus.isEmpty else { return false }
        let automatic = physical.strokes.compactMap {
            $0.performance?.fingeringSource == .planned && $0.fingerings.isEmpty ? $0.id.description : nil
        }
        return Set(focus).isSubset(of: Set(automatic))
    }

    private static func selected(_ source: ScorePerformancePlan,
                                 request: PianoPerformancePlanningRequest, writtenVoices: [ScoreSourceNoteID: String],
                                 all: Bool,
                                 damperBridges: [String: PianoFingerDamperBridge] = [:]) throws -> [ScorePerformancePlan] {
        try Task.checkCancellation()
        guard request.isValid, let physical = source.physicalKeyPlan, physical.planning == nil,
              source.physicalKeyValidationIssues.isEmpty else { throw PianoPerformancePlanningFailure.invalidInput }
        let configuration = request.configuration
        guard configuration.couplesFingeringAndDamper || damperBridges.isEmpty else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        var retained: ScorePhysicalKeyPlan?
        if let origin = configuration.retaining {
            let search = configuration.search
            let baseSearch = PianoFingeringSearchOptions(maximumStates: search.maximumStates,
                maximumStatesPerHandConfiguration: search.maximumStatesPerHandConfiguration,
                maximumCandidates: search.maximumCandidates, maximumTransitions: search.maximumTransitions,
                changedHeuristicHandCost: search.changedHeuristicHandCost,
                explorationOccurrenceIDs: origin.explorationOccurrenceIDs)
            let baseline = try prepare(source, request: .init(
                configuration: configuration.rebuildingBasis(index: origin.index, search: baseSearch),
                keyboardLayout: request.keyboardLayout), writtenVoices: writtenVoices)
            guard try retention(for: baseline) == origin, let previous = baseline.physicalKeyPlan,
                  eligible(search.explorationOccurrenceIDs, in: previous)
            else { throw PianoPerformancePlanningFailure.invalidInput }
            retained = previous
        }
        let mechanical = try mechanicalTimeline(for: source, configuration: configuration)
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
        let retainedHandScope = configuration.revisitsInferredHands
            ? Set(configuration.search.explorationOccurrenceIDs) : []
        for stroke in physical.strokes where retainedHandScope.contains(stroke.id.description) {
            guard stroke.fingerings.isEmpty, stroke.owners.allSatisfy({ owner in
                guard let note = notes[owner.noteEventID] else { return false }
                return note.fingerings.isEmpty && ![.score, .user, .teacher].contains(note.handAssignment.provenance)
            }) else { throw PianoPerformancePlanningFailure.invalidInput }
        }
        var voices: [String: [PianoFingeringPlanner.JointVoiceAttack]] = [:]
        if configuration.usesTransitionContext && !writtenVoices.isEmpty {
            let onsets = Dictionary(uniqueKeysWithValues: mechanical.gates.map { ($0.occurrenceID, $0.noteOn) })
            let soundingAttacks = Dictionary(grouping: mechanical.gates, by: \.noteOn)
            for stroke in physical.strokes {
                let id = stroke.id.description
                guard let onset = onsets[id] else { continue }
                // 同时有独立键或多个书写来源时，不用旋律连贯性压过双手分工。
                let isolated = soundingAttacks[onset]?.count == 1 &&
                    stroke.attackEventIDs.count == 1 && stroke.owners.count == 1
                let writtenAttacks = stroke.attackEventIDs.compactMap { eventID -> PianoFingeringPlanner.JointVoiceAttack? in
                    guard let note = notes[eventID], let token = writtenVoices[note.sourceNoteID] else { return nil }
                    return .init(part: note.sourceNoteID.partID, voice: token, noteOn: onset,
                                 allowsContinuity: isolated)
                }
                // 一个物理键可对应多个书写声部；不猜哪个声部延续，也不跳过它去连接两边。
                if !writtenAttacks.isEmpty { voices[id] = writtenAttacks }
            }
        }
        let result = try PianoFingeringPlanner(motionLimits: configuration.motionLimits).jointPlans(
            contacts: mechanical.contacts, keyboardLayout: request.keyboardLayout,
            hardOwnerHands: hardOwners, options: configuration.search, retaining: retained,
            retainedHandScope: retainedHandScope, voiceByOccurrence: voices,
            usesTransitionContext: configuration.usesTransitionContext, damperBridges: damperBridges)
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
        let indices = all ? Array(result.candidates.indices) : [configuration.candidateIndex]
        let basis = configuration
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let voiceIdentity = result.voicePredecessors.isEmpty ? nil : try encoder.encode(result.voicePredecessors)
        return try indices.map { index -> ScorePerformancePlan in
            try Task.checkCancellation()
            let configuration = basis.selecting(index)
            let chosen = Dictionary(uniqueKeysWithValues: result.candidates[configuration.candidateIndex].results.map {
                ($0.occurrenceID, $0.resolution)
            })
            let gates = Dictionary(uniqueKeysWithValues: mechanical.gates.map { ($0.occurrenceID, $0) })
            let strokes = try physical.strokes.map { stroke -> ScorePhysicalKeyStroke in
                guard case let .planned(hand, finger, fingeringSource) = chosen[stroke.id.description],
                      let gate = gates[stroke.id.description] else { throw PianoPerformancePlanningFailure.invalidInput }
                return chosenStroke(stroke, hand: hand, finger: finger, fingeringSource: fingeringSource,
                                    gate: gate, configuration: configuration)
            }
            if configuration.revisitsInferredHands {
                guard let retained, retained.strokes.count == strokes.count,
                      zip(retained.strokes, strokes).allSatisfy({ old, new in
                          old.id == new.id && (retainedHandScope.contains(old.id.description) || old == new)
                      }) else { throw PianoPerformancePlanningFailure.invalidInput }
            }
            var identityInput = try encoder.encode(configuration)
            // 只绑定搜索实际采用的连续性边。不参与排序的标签不改变身份，旧归档哈希不变。
            if let voiceIdentity {
                identityInput.append(0x0A)
                identityInput.append(voiceIdentity)
            }
            let inputIdentity = configuration.couplesFingeringAndDamper
                ? try coupledIdentity(configuration: configuration, strokes: strokes, bridges: damperBridges)
                : SHA256.hash(data: identityInput).map { String(format: "%02x", $0) }.joined()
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
}


private extension PianoFingeringPlanner {
    func validateFrozenContacts(_ contacts: [ResolvedContact]) throws {
        for hand in [ScoreHand.left, .right] {
            let byOnset = Dictionary(grouping: contacts.filter { $0.hand == hand }, by: \.onsetSeconds)
            var active: [ResolvedContact] = []
            var lastByDigit: [Int: ResolvedContact] = [:]
            for onset in byOnset.keys.sorted() {
                try Task.checkCancellation()
                let next = byOnset[onset] ?? []
                active.removeAll { $0.releaseSeconds <= onset }
                for contact in next {
                    guard let finger = contact.manualFinger else { throw PianoPerformancePlanningFailure.invalidInput }
                    if let prior = lastByDigit[finger],
                       !PianoMechanicalGate.permitsFingerTransfer(from: prior.contact.midiNote,
                         at: prior.releaseSeconds, to: contact.contact.midiNote, at: onset) {
                        throw PianoPerformancePlanningFailure.invalidInput
                    }
                    lastByDigit[finger] = contact
                }
                active.append(contentsOf: next)
                guard case .candidate = candidateGroup(from: .init(onsetSeconds: onset, contacts: active), hand: hand)
                else { throw PianoPerformancePlanningFailure.invalidInput }
            }
        }
    }
}
