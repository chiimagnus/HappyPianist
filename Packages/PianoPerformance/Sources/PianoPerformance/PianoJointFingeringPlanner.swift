import Foundation
import MusicCore
import ScorePerformance

/// 同一个展开后的踏板窗只记一次，最后一个候选实际开始预按后不再占搜索状态。
struct PianoDamperWindowLedger {
    static let activationBenefit = 0.08 - 0.035
    let lastAttackByWindow: [Double]

    func advance(paidWindows: Set<Int>, left: Int?, right: Int?, onset: Double)
        -> (benefit: Double, stillOpen: Set<Int>) {
        guard !paidWindows.isEmpty || left != nil || right != nil else { return (0, []) }
        var paid = paidWindows
        var activations = 0
        if let left, paid.insert(left).inserted { activations += 1 }
        if let right, paid.insert(right).inserted { activations += 1 }
        return (Double(activations) * Self.activationBenefit,
            paid.filter { lastAttackByWindow[$0] > onset })
    }
}

public extension PianoFingeringPlanner {
    enum JointSearchStatus: String, Codable, Equatable, Sendable {
        case complete
        case invalidInput
        /// No solution in this discrete model after an unpruned search, not anatomical proof.
        case noDiscreteSolution
        case searchBudgetExhausted
    }

    struct JointConstraintWitness: Codable, Equatable, Sendable {
        public struct Contact: Codable, Equatable, Sendable {
            public let occurrenceID: String
            public let midi: Int
            public let localX: Double
            public let minimumContactX: Double
            public let maximumContactX: Double
            public let onset: Double
            public let release: Double
            public let allowedHands: [ScoreHand]
        }
        public let modelID: String
        public let kind: String
        public let start: Double
        public let end: Double
        public let maximumHandSpanMeters: Double
        public let maximumContactsPerHand: Int
        public let minimumRequiredHands: Int
        public let availableHands: Int
        public let contacts: [Contact]
    }

    struct JointSearchResult: Equatable, Sendable {
        public let status: JointSearchStatus
        public let candidates: [Plan]
        public let issues: [Result]
        public let examinedTransitions: Int
        public let prunedStates: Int
        public let failedOccurrenceIDs: [String]
        public let constraintWitness: JointConstraintWitness?
        internal var voicePredecessors: [String: String] = [:]

        public init(status: JointSearchStatus, candidates: [Plan], issues: [Result],
                    examinedTransitions: Int, prunedStates: Int, failedOccurrenceIDs: [String],
                    constraintWitness: JointConstraintWitness? = nil) {
            self.status = status
            self.candidates = candidates
            self.issues = issues
            self.examinedTransitions = examinedTransitions
            self.prunedStates = prunedStates
            self.failedOccurrenceIDs = failedOccurrenceIDs
            self.constraintWitness = constraintWitness
        }
    }

    /// The supplied timings are the full mechanical occupation intervals.
    /// Hard owner constraints include all logical owners of a physical stroke.
    /// This method does not modify a score, infer seconds from ticks, or certify skin motion.
    func jointPlans(contacts timeline: PianoKeyContactTimeline,
                    keyboardLayout: PianoFingeringKeyboardLayout,
                    hardOwnerHands: [String: [ScoreHand]] = [:],
                    options: PianoFingeringSearchOptions = .init()) throws -> JointSearchResult {
        try jointPlans(contacts: timeline, keyboardLayout: keyboardLayout, hardOwnerHands: hardOwnerHands,
                       options: options, retaining: nil)
    }

    struct JointVoiceAttack {
        let part: String
        let voice: String
        let noteOn: Double
        var allowsContinuity: Bool = true
    }

    internal func jointPlans(contacts timeline: PianoKeyContactTimeline,
                             keyboardLayout: PianoFingeringKeyboardLayout,
                             hardOwnerHands: [String: [ScoreHand]], options: PianoFingeringSearchOptions,
                             retaining: ScorePhysicalKeyPlan?, retainedHandScope: Set<String> = [],
                             voiceByOccurrence: [String: [JointVoiceAttack]] = [:],
                             usesTransitionContext: Bool = true,
                             damperBridges: [String: PianoFingerDamperBridge] = [:]) throws -> JointSearchResult {
        try Task.checkCancellation()
        guard options.isValid else {
            return .init(status: .invalidInput, candidates: [], issues: [],
                         examinedTransitions: 0, prunedStates: 0, failedOccurrenceIDs: [])
        }
        guard retainedHandScope.isEmpty || (retaining != nil &&
            retainedHandScope == Set(options.explorationOccurrenceIDs)) else {
            throw PianoPerformancePlanningFailure.invalidInput
        }
        var retainedDigits: [String: Int] = [:]
        var fastRepeat: [String: String] = [:]
        var hardOwnerHands = hardOwnerHands
        if let retaining {
            let editable = Set(options.explorationOccurrenceIDs)
            var priorKey: [Int: ScorePhysicalKeyStroke] = [:]
            for stroke in retaining.strokes {
                let key = stroke.id.description
                if retainedHandScope.contains(key) {
                    guard hardOwnerHands[key, default: []].isEmpty, stroke.fingerings.isEmpty,
                          stroke.performance?.fingeringSource == .planned,
                          ![.score, .user, .teacher].contains(stroke.sourceHandAssignment.provenance),
                          ![.score, .user, .teacher].contains(stroke.handAssignment.provenance)
                    else { throw PianoPerformancePlanningFailure.invalidInput }
                } else {
                    hardOwnerHands[key, default: []].append(stroke.handAssignment.hand)
                }
                if !editable.contains(key) { retainedDigits[key] = stroke.performance?.finger }
                // A short same-digit reattack is indivisible, even with other attacks in between.
                // An explicit member is never editable, so a chain containing one stays fixed.
                let old = priorKey.updateValue(stroke, forKey: stroke.midiNote)
                if let old,
                   old.handAssignment.hand == stroke.handAssignment.hand,
                   let a = old.performance, let b = stroke.performance,
                   a.finger == b.finger,
                   b.mechanicalGate.attackStart >= a.mechanicalGate.releaseEnd,
                   b.mechanicalGate.attackStart - a.mechanicalGate.releaseEnd < PianoMechanicalTiming.r1.attackSeconds {
                    guard editable.contains(key) == editable.contains(old.id.description) else {
                        throw PianoPerformancePlanningFailure.invalidInput
                    }
                    if !usesTransitionContext && editable.contains(key) { fastRepeat[key] = old.id.description }
                }
            }
        }
        var inputs: [JointInput] = []
        var issues: [Result] = []
        var identities = Set<String>()
        for contact in timeline.contacts {
            try Task.checkCancellation()
            func reject(_ reason: UnplannedReason) {
                issues.append(.init(occurrenceID: contact.occurrenceID, resolution: .unplanned(reason)))
            }
            guard !contact.occurrenceID.isEmpty, identities.insert(contact.occurrenceID).inserted else {
                reject(.fingeringConflict)
                continue
            }
            guard let onset = contact.onsetSeconds, let release = contact.releaseSeconds,
                  onset.isFinite, release.isFinite, onset < release else {
                reject(.missingTiming)
                continue
            }
            guard let key = keyboardLayout.key(forMIDINote: contact.midiNote) else {
                reject(.missingKey)
                continue
            }
            var fixed = hardOwnerHands[contact.occurrenceID] ?? []
            if [.score, .user, .teacher].contains(contact.handAssignment.provenance), contact.hand != .unknown {
                fixed.append(contact.hand)
            }
            fixed += contact.fingerings.filter { !$0.text.isEmpty }.compactMap {
                $0.hand == .left ? .left : $0.hand == .right ? .right : nil
            }
            guard fixed.allSatisfy({ $0 != .unknown }),
                  fixed.isEmpty || fixed.allSatisfy({ $0 == fixed[0] }) else {
                reject(.manualHandConflict)
                continue
            }
            let hands: [ScoreHand] = fixed.first.map { [$0] } ?? [.left, .right]
            var alternatives: [ResolvedContact] = []
            for hand in hands {
                guard ScorePhysicalKeyPlan.fingeringsAreCompatible(contact.fingerings, with: hand) else { continue }
                if case let .finger(finger) = manualFingering(for: contact, hand: hand) {
                    alternatives.append(.init(contact: contact, hand: hand, key: key, onsetSeconds: onset,
                                              releaseSeconds: release, manualFinger: finger))
                }
            }
            guard !alternatives.isEmpty else {
                reject(.invalidManualFingering)
                continue
            }
            let preferred: ScoreHand = contact.hand != .unknown ? contact.hand
                : contact.staff == 1 ? .right : contact.staff == 2 ? .left : .unknown
            inputs.append(.init(contact: contact, alternatives: alternatives, preferredHand: preferred,
                                onset: onset, release: release))
        }
        guard hardOwnerHands.keys.allSatisfy(identities.contains),
              options.explorationOccurrenceIDs.allSatisfy(identities.contains), issues.isEmpty else {
            return .init(status: .invalidInput, candidates: [], issues: issues,
                         examinedTransitions: 0, prunedStates: 0, failedOccurrenceIDs: issues.map(\.occurrenceID))
        }
        for sameKey in Dictionary(grouping: inputs, by: { $0.contact.midiNote }).values {
            let ordered = sameKey.sorted { $0.onset == $1.onset
                ? $0.contact.occurrenceID < $1.contact.occurrenceID : $0.onset < $1.onset }
            for (first, next) in zip(ordered, ordered.dropFirst()) where first.release > next.onset {
                issues.append(.init(occurrenceID: next.contact.occurrenceID, resolution: .unplanned(.fingeringConflict)))
            }
        }
        guard issues.isEmpty else {
            return .init(status: .invalidInput, candidates: [], issues: issues,
                         examinedTransitions: 0, prunedStates: 0, failedOccurrenceIDs: issues.map(\.occurrenceID))
        }
        let groups = Dictionary(grouping: inputs, by: \.onset).sorted { $0.key < $1.key }
        if let witness = try jointCapacityWitness(groups) {
            return .init(status: .noDiscreteSolution, candidates: [], issues: [],
                examinedTransitions: 0, prunedStates: 0,
                failedOccurrenceIDs: witness.contacts.map(\.occurrenceID), constraintWitness: witness)
        }
        let authoredBridges = damperBridges.filter { $0.value.authoredSupport != nil }
        let predictedBridges = damperBridges.filter { $0.value.authoredSupport == nil }
        let predictionWindows = Set(predictedBridges.values.map(\.window)).sorted {
            ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound)
        }
        let windowIDs = Dictionary(uniqueKeysWithValues: predictionWindows.enumerated().map { ($1, $0) })
        var lastPossibleActivation = Array(repeating: -Double.infinity, count: predictionWindows.count)
        for input in inputs {
            if let edge = predictedBridges[id(of: input)], let window = windowIDs[edge.window] {
                lastPossibleActivation[window] = max(lastPossibleActivation[window], input.onset)
            }
        }
        let damperLedger = PianoDamperWindowLedger(lastAttackByWindow: lastPossibleActivation)
        let context = usesTransitionContext ? try jointContext(groups, voices: voiceByOccurrence) : []
        var states = [JointState(left: nil, right: nil, cost: 0, path: nil, added: nil, key: "", handKey: "",
                                 explorationKey: "", explorationHandKey: "", remembered: [:], paidWindows: [])]
        var paths: [JointPath] = []
        let explorationIDs = Set(options.explorationOccurrenceIDs)
        var examined = retaining?.planning?.examinedTransitions ?? 0
        var pruned = retaining?.planning?.prunedStates ?? 0
        for (index, entry) in groups.enumerated() {
            try Task.checkCancellation()
            let (onset, rawGroup) = entry
            let links = context.isEmpty ? JointContext() : context[index]
            let group = rawGroup.sorted { $0.contact.occurrenceID < $1.contact.occurrenceID }
            let exploresGroup = group.contains { explorationIDs.contains($0.contact.occurrenceID) }
            var nextByKey: [String: JointState] = [:]
            // ponytail: 仅复用当前起音、每手相同接触集合的纯形状；前态转移与逻辑预算仍逐分支计算。
            var leftGroups: [[String]: [JointCandidateShape]] = [:]
            var rightGroups: [[String]: [JointCandidateShape]] = [:]
            stateLoop: for state in states {
                var required = retainedDigits
                var requiredHands = [String: ScoreHand]()
                if !fastRepeat.isEmpty && exploresGroup {
                    for input in group {
                        let id = input.contact.occurrenceID
                        guard let prior = fastRepeat[id] else { continue }
                        // A new onset can replace the previous hand shape after the old key rose.
                        // The retained path still owns the actual choice, not the baseline digit.
                        var cursor = state.path
                        while let index = cursor {
                            if let old = paths[index].results.first(where: { $0.occurrenceID == prior }),
                               case let .planned(hand, finger, _) = old.resolution {
                                required[id] = finger
                                if retainedHandScope.contains(id) { requiredHands[id] = hand }
                                break
                            }
                            cursor = paths[index].parent
                        }
                        guard required[id] != nil else { continue stateLoop }
                    }
                }
                let heldLeft = state.left?.assignments.filter { $0.contact.releaseSeconds > onset }.map(\.contact) ?? []
                let heldRight = state.right?.assignments.filter { $0.contact.releaseSeconds > onset }.map(\.contact) ?? []
                var allocations: [JointAllocation] = [.init(left: heldLeft, right: heldRight, newLeft: 0, newRight: 0, handCost: 0)]
                for input in group {
                    let requiredHand = requiredHands[input.contact.occurrenceID]
                    var next: [JointAllocation] = []
                    for allocation in allocations {
                        for resolved in input.alternatives where requiredHand == nil || resolved.hand == requiredHand {
                            var value = allocation
                            if resolved.hand == .left {
                                value.left.append(resolved)
                                value.newLeft += 1
                            } else {
                                value.right.append(resolved)
                                value.newRight += 1
                            }
                            let preferred = links.connectedVoice[id(of: input)].flatMap {
                                state.remembered[$0]?.hand
                            } ?? input.preferredHand
                            if preferred != .unknown, resolved.hand != preferred {
                                value.handCost += options.changedHeuristicHandCost
                            }
                            guard value.left.count <= 5, value.right.count <= 5 else { continue }
                            next.append(value)
                        }
                    }
                    allocations = next
                }
                for allocation in allocations {
                    let left = try jointShapes(contacts: allocation.left, newCount: allocation.newLeft,
                        previous: state.left, onset: onset, hand: .left,
                        retainedDigits: required, context: links, remembered: state.remembered,
                        damperBridges: authoredBridges, predictions: predictedBridges,
                        windowIDs: windowIDs, paidWindows: state.paidWindows,
                        handSwitchCost: options.changedHeuristicHandCost,
                        limit: options.maximumStatesPerHandConfiguration, pruned: &pruned, groups: &leftGroups)
                    guard !left.isEmpty else { continue }
                    let right = try jointShapes(contacts: allocation.right, newCount: allocation.newRight,
                        previous: state.right, onset: onset, hand: .right,
                        retainedDigits: required, context: links, remembered: state.remembered,
                        damperBridges: authoredBridges, predictions: predictedBridges,
                        windowIDs: windowIDs, paidWindows: state.paidWindows,
                        handSwitchCost: options.changedHeuristicHandCost,
                        limit: options.maximumStatesPerHandConfiguration, pruned: &pruned, groups: &rightGroups)
                    for l in left {
                        for r in right {
                            examined += 1
                            if examined > options.maximumTransitions {
                                return .init(status: .searchBudgetExhausted, candidates: [], issues: [],
                                    examinedTransitions: examined, prunedStates: pruned,
                                    failedOccurrenceIDs: group.map { $0.contact.occurrenceID })
                            }
                            var added: [Result]?
                            let explorationKey: String
                            let explorationHandKey: String
                            if exploresGroup {
                                let results = jointAddedResults(left: l.shape, right: r.shape, onset: onset)
                                added = results
                                let explored = results.filter { explorationIDs.contains($0.occurrenceID) }
                                    .sorted { $0.occurrenceID < $1.occurrenceID }
                                let choices = explored.map { result in
                                    if case let .planned(hand, finger, _) = result.resolution {
                                        return result.occurrenceID + "=" + hand.rawValue + ":" + String(finger)
                                    }
                                    return result.occurrenceID
                                }.joined(separator: ";")
                                let hands = explored.map { result in
                                    if case let .planned(hand, _, _) = result.resolution {
                                        return result.occurrenceID + "=" + hand.rawValue
                                    }
                                    return result.occurrenceID
                                }.joined(separator: ";")
                                explorationKey = state.explorationKey + (choices.isEmpty ? "" : ";" + choices)
                                explorationHandKey = state.explorationHandKey + (hands.isEmpty ? "" : ";" + hands)
                            } else {
                                explorationKey = state.explorationKey
                                explorationHandKey = state.explorationHandKey
                            }
                            var remembered = state.remembered
                            for occurrence in links.forget { remembered.removeValue(forKey: occurrence) }
                            for occurrence in links.forgetFinger { remembered[occurrence]?.finger = nil }
                            if !links.remember.isEmpty {
                                for shape in [l.shape, r.shape].compactMap({ $0 }) {
                                    for a in shape.assignments where a.contact.onsetSeconds == onset {
                                        let occurrence = a.contact.contact.occurrenceID
                                        if let needsFinger = links.remember[occurrence] {
                                            remembered[occurrence] = .init(hand: a.contact.hand,
                                                                          finger: needsFinger ? a.finger : nil)
                                        }
                                    }
                                }
                            }
                            let payment = damperLedger.advance(paidWindows: state.paidWindows,
                                left: l.newWindow, right: r.newWindow, onset: onset)
                            let paidWindows = payment.stillOpen
                            let windowKey = paidWindows.isEmpty ? "" : "|W:" + paidWindows.sorted()
                                .map(String.init).joined(separator: ",")
                            let key = "L:" + l.tieBreak + "|R:" + r.tieBreak + "|E:" + explorationKey
                                + jointMemoryKey(remembered) + windowKey
                            // 同一个音响窗只承担一次收益与浑浊开销，不取决于用了几只手。
                            let cost = state.cost + l.cost + r.cost + allocation.handCost
                                - payment.benefit
                            if let previous = nextByKey[key], previous.cost <= cost { continue }
                            let handKey = "L:" + l.activeKey + "|R:" + r.activeKey + "|E:" + explorationHandKey + windowKey
                            nextByKey[key] = JointState(left: l.shape, right: r.shape, cost: cost,
                                path: state.path, added: added,
                                key: key, handKey: handKey, explorationKey: explorationKey,
                                explorationHandKey: explorationHandKey, remembered: remembered, paidWindows: paidWindows)
                        }
                    }
                }
            }
            guard !nextByKey.isEmpty else {
                return .init(status: pruned > 0 ? .searchBudgetExhausted : .noDiscreteSolution,
                    candidates: [], issues: [], examinedTransitions: examined, prunedStates: pruned,
                    failedOccurrenceIDs: group.map { $0.contact.occurrenceID })
            }
            // ponytail: 先保留已请求的探索手别，再在各历史内轮转活动手别与指法；
            // 后续复杂和弦不能凭活动分配数量挤掉早先的探索手别。
            let configurations = Dictionary(grouping: nextByKey.values, by: \.handKey).values.map {
                $0.sorted(by: jointStateOrder)
            }.sorted { jointStateOrder($0[0], $1[0]) }
            let retained: [JointState]
            if explorationIDs.isEmpty {
                retained = jointRoundRobin(configurations, maximum: options.maximumStates,
                    perConfiguration: options.maximumStatesPerHandConfiguration)
            } else {
                let histories = Dictionary(grouping: configurations, by: { $0[0].explorationHandKey }).values.map {
                    jointRoundRobin($0, maximum: options.maximumStates,
                        perConfiguration: options.maximumStatesPerHandConfiguration)
                }.sorted { jointStateOrder($0[0], $1[0]) }
                retained = jointRoundRobin(histories, maximum: options.maximumStates,
                    perConfiguration: options.maximumStates)
            }
            pruned += nextByKey.count - retained.count
            states = retained.map { candidate in
                let added = candidate.added ?? jointAddedResults(
                    left: candidate.left, right: candidate.right, onset: onset)
                paths.append(.init(parent: candidate.path, results: added))
                return JointState(left: candidate.left, right: candidate.right, cost: candidate.cost,
                                  path: paths.count - 1, added: nil, key: candidate.key, handKey: candidate.handKey,
                                  explorationKey: candidate.explorationKey,
                                  explorationHandKey: candidate.explorationHandKey, remembered: candidate.remembered,
                                  paidWindows: candidate.paidWindows)
            }
        }
        var seenExplorations = Set<String>()
        let finalStates = states.sorted(by: jointStateOrder).filter {
            explorationIDs.isEmpty || seenExplorations.insert($0.explorationKey).inserted
        }
        let selected: [JointState]
        if explorationIDs.isEmpty {
            selected = Array(finalStates.prefix(options.maximumCandidates))
        } else {
            let histories = Dictionary(grouping: finalStates, by: \.explorationHandKey).values
                .sorted { jointStateOrder($0[0], $1[0]) }
            selected = jointRoundRobin(histories, maximum: options.maximumCandidates,
                perConfiguration: options.maximumCandidates)
        }
        let candidates = selected.map { state in
            var results: [Result] = []
            var cursor = state.path
            while let index = cursor {
                results.append(contentsOf: paths[index].results)
                cursor = paths[index].parent
            }
            return Plan(results: results)
        }
        var result = JointSearchResult(status: .complete, candidates: candidates, issues: [],
                                       examinedTransitions: examined, prunedStates: pruned, failedOccurrenceIDs: [])
        result.voicePredecessors = Dictionary(uniqueKeysWithValues: context.flatMap(\.connectedVoice))
        return result
    }
}

private extension PianoFingeringPlanner {
    struct JointInput {
        let contact: PianoKeyContactTimeline.Contact
        let alternatives: [ResolvedContact]
        let preferredHand: ScoreHand
        let onset: Double
        let release: Double
    }
    struct JointAllocation {
        var left: [ResolvedContact]
        var right: [ResolvedContact]
        var newLeft: Int
        var newRight: Int
        var handCost: Double
    }
    struct JointState {
        let left: Shape?
        let right: Shape?
        let cost: Double
        let path: Int?
        let added: [Result]?
        let key: String
        let handKey: String
        let explorationKey: String
        let explorationHandKey: String
        let remembered: [String: JointChoice]
        let paidWindows: Set<Int>
    }
    struct JointChoice {
        let hand: ScoreHand
        var finger: Int?
    }
    struct JointReattack {
        let previousID: String
        let pressure: Double
    }
    struct JointContext {
        var reattacks: [String: JointReattack] = [:]
        var repeatedIDs: Set<String> = []
        var connectedVoice: [String: String] = [:]
        var remember: [String: Bool] = [:]
        var forget: Set<String> = []
        var forgetFinger: Set<String> = []
    }

    func id(of input: JointInput) -> String { input.contact.occurrenceID }

    /// 只记仍有后继会读取的击键；被夹音替换的手型不等于上一次没有弹过。
    func jointContext(_ groups: [(key: Double, value: [JointInput])],
                      voices: [String: [JointVoiceAttack]]) throws -> [JointContext] {
        var output = Array(repeating: JointContext(), count: groups.count)
        var previousKey: [Int: (index: Int, input: JointInput)] = [:]
        struct Voice: Hashable { let part: String; let token: String }
        typealias VoiceEntry = (index: Int, input: JointInput, allowsContinuity: Bool)
        var voiceAttacks: [Voice: [Double: [VoiceEntry]]] = [:]
        var lastRead: [String: Int] = [:]
        var lastFingerRead: [String: Int] = [:]
        let timing = PianoMechanicalTiming.r1
        let strokeSeconds = timing.attackSeconds + timing.releaseSeconds

        func remember(_ before: (index: Int, input: JointInput), through index: Int, finger: Bool = false) {
            let occurrence = id(of: before.input)
            output[before.index].remember[occurrence] = finger || output[before.index].remember[occurrence] == true
            lastRead[occurrence] = max(lastRead[occurrence] ?? index, index)
            if finger { lastFingerRead[occurrence] = index }
        }

        for (index, group) in groups.enumerated() {
            try Task.checkCancellation()
            for input in group.value {
                if let before = previousKey.updateValue((index, input), forKey: input.contact.midiNote) {
                    let period = input.onset - before.input.onset
                    let slack = input.onset - before.input.release
                    if period > 0, slack >= 0, slack < timing.attackSeconds {
                        // 长持音也可能恰在回弹边界接上，不能只凭零余量就偏好轮指。
                        let turnover = min(1, max(0, 4 * strokeSeconds / period - 1))
                        let pressure = turnover * (1 - slack / timing.attackSeconds)
                        if pressure > 0 {
                            let occurrence = id(of: input)
                            output[index].reattacks[occurrence] = JointReattack(
                                previousID: id(of: before.input), pressure: pressure)
                            output[index].repeatedIDs.insert(occurrence)
                            remember(before, through: index, finger: true)
                        }
                    }
                }
            }

            for input in group.value {
                for facts in voices[id(of: input)] ?? [] where facts.noteOn.isFinite && !facts.voice.isEmpty {
                    let key = Voice(part: facts.part, token: facts.voice)
                    voiceAttacks[key, default: [:]][facts.noteOn, default: []]
                        .append((index, input, facts.allowsContinuity))
                }
            }
        }
        // 声部和弦按实际发声分组，不用可能因单键复奏而缩短的触键起点；
        // 未声明的书写声部不能从谱表或整数编号猜成相同声部。
        for groupsByOnset in voiceAttacks.values {
            var previous: (index: Int, input: JointInput)?
            for (_, group) in groupsByOnset.sorted(by: { $0.key < $1.key }) {
                guard group.count == 1, let next = group.first, next.allowsContinuity else {
                    previous = nil
                    continue
                }
                defer { previous = (next.index, next.input) }
                let (index, input) = (next.index, next.input)
                guard let before = previous, before.index < index,
                      before.input.contact.staff != input.contact.staff,
                      output[index].reattacks[id(of: input)] == nil,
                      abs(input.onset - before.input.release) <= strokeSeconds + 1e-9,
                      abs(input.alternatives[0].key.localX - before.input.alternatives[0].key.localX) <= 0.045,
                      input.contact.handAssignment.confidence == nil
                else { continue }
                output[index].connectedVoice[id(of: input)] = id(of: before.input)
                remember(before, through: index)
            }
        }
        for (occurrence, index) in lastRead {
            output[index].forget.insert(occurrence)
            if let digitEnd = lastFingerRead[occurrence], digitEnd < index {
                output[digitEnd].forgetFinger.insert(occurrence)
            }
        }
        return output
    }

    func jointMemoryKey(_ choices: [String: JointChoice]) -> String {
        guard !choices.isEmpty else { return "" }
        return "|C:" + choices.sorted { $0.key < $1.key }.map { occurrence, choice in
            "\(occurrence.utf8.count):\(occurrence)\(choice.hand.rawValue)\(choice.finger ?? 0)"
        }.joined()
    }

    struct JointPath {
        let parent: Int?
        let results: [Result]
    }
    struct JointShape {
        let shape: Shape?
        let cost: Double
        let tieBreak: String
        let activeKey: String
        let newWindow: Int?
    }
    struct JointCandidateShape {
        let shape: Shape
        let tieBreak: String
        let activeKey: String
    }

    /// ponytail: 各组及组内均已排序；每组先取一态，再轮转补充变体，始终遵守原上限。
    func jointRoundRobin(_ configurations: [[JointState]], maximum: Int, perConfiguration: Int) -> [JointState] {
        var retained: [JointState] = []
        for rank in 0..<perConfiguration {
            for configuration in configurations where configuration.indices.contains(rank) {
                guard retained.count < maximum else { return retained }
                retained.append(configuration[rank])
            }
            if retained.count == maximum { break }
        }
        return retained
    }

    func jointCapacityWitness(_ groups: [(key: Double, value: [JointInput])]) throws -> JointConstraintWitness? {
        var active: [JointInput] = []
        for (onset, incoming) in groups {
            try Task.checkCancellation()
            active.removeAll { $0.release <= onset }
            active.append(contentsOf: incoming)
            let sorted = active.sorted { $0.alternatives[0].key.localX < $1.alternatives[0].key.localX }
            func oneHandFits(_ contacts: [JointInput]) -> Bool {
                guard contacts.count <= 5 else { return false }
                guard let span = PianoFingeringKeyboardLayout.minimumContactSpan(of: contacts.map { $0.alternatives[0].key })
                else { return false }
                return span <= motionLimits.maximumHandSpanMeters
            }
            func witness(_ contacts: [JointInput], required: Int, available: Int, kind: String) -> JointConstraintWitness {
                .init(modelID: "r1-full-key-gate-key-footprint-occupancy-v1", kind: kind, start: onset,
                    end: contacts.map(\.release).min() ?? onset,
                    maximumHandSpanMeters: motionLimits.maximumHandSpanMeters,
                    maximumContactsPerHand: 5, minimumRequiredHands: required, availableHands: available,
                    contacts: contacts.map {
                        .init(occurrenceID: $0.contact.occurrenceID, midi: $0.contact.midiNote,
                            localX: $0.alternatives[0].key.localX,
                            minimumContactX: $0.alternatives[0].key.minimumContactX,
                            maximumContactX: $0.alternatives[0].key.maximumContactX,
                            onset: $0.onset, release: $0.release,
                            allowedHands: $0.alternatives.map(\.hand))
                    })
            }
            for hand in [ScoreHand.left, .right] {
                let fixed = sorted.filter { $0.alternatives.count == 1 && $0.alternatives[0].hand == hand }
                if !oneHandFits(fixed) {
                    return witness(fixed, required: max(2, (fixed.count + 4) / 5), available: 1,
                        kind: "fixed-" + hand.rawValue + "-capacity")
                }
            }
            if sorted.count > 10 {
                return witness(sorted, required: (sorted.count + 4) / 5, available: 2, kind: "two-hand-finger-capacity")
            }
            // Exhaust every two-hand X-envelope partition (at most 2^10); no center-point rejection.
            let fitsTwo = (0..<(1 << sorted.count)).contains { mask in
                let left = sorted.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
                let right = sorted.enumerated().filter { mask & (1 << $0.offset) == 0 }.map(\.element)
                return oneHandFits(left) && oneHandFits(right)
            }
            if !fitsTwo { return witness(sorted, required: 3, available: 2, kind: "two-hand-footprint-capacity") }
        }
        return nil
    }

    func jointShapes(contacts: [ResolvedContact], newCount: Int, previous: Shape?, onset: Double,
                     hand: ScoreHand, retainedDigits: [String: Int], context: JointContext,
                     remembered: [String: JointChoice], damperBridges: [String: PianoFingerDamperBridge],
                     predictions: [String: PianoFingerDamperBridge], windowIDs: [ClosedRange<Double>: Int],
                     paidWindows: Set<Int>, handSwitchCost: Double,
                     limit: Int, pruned: inout Int,
                     groups: inout [[String]: [JointCandidateShape]]) throws -> [JointShape] {
        guard newCount > 0 else {
            return [.init(shape: previous, cost: 0, tieBreak: jointShapeKey(previous),
                          activeKey: jointActiveKey(previous, onset: onset), newWindow: nil)]
        }
        let identities = contacts.map { $0.contact.occurrenceID }.sorted()
        let generated: [JointCandidateShape]
        if let existing = groups[identities] {
            generated = existing
        } else {
            if case let .candidate(group) = candidateGroup(
                from: .init(onsetSeconds: onset, contacts: contacts), hand: hand) {
                generated = group.candidates.map {
                    .init(shape: $0, tieBreak: jointShapeKey($0), activeKey: jointActiveKey($0, onset: onset))
                }
            } else {
                generated = []
            }
            groups[identities] = generated
        }
        guard !generated.isEmpty else { return [] }
        var candidates: [JointShape] = []
        for candidate in generated {
            try Task.checkCancellation()
            let shape = candidate.shape
            guard retainedDigits.isEmpty || shape.assignments.allSatisfy({ assignment in
                let key = assignment.contact.contact.occurrenceID
                return retainedDigits[key].map { $0 == assignment.finger } ?? true
            }) else { continue }
            let transition: Double
            if let previous {
                guard let value = transitionCost(from: previous, to: shape, hand: hand,
                    contextualReattacks: context.repeatedIDs, damperBridges: damperBridges) else { continue }
                guard !previous.assignments.contains(where: { before in
                    before.contact.releaseSeconds == onset && shape.assignments.contains { after in
                        after.contact.onsetSeconds == onset && before.finger == after.finger
                            && !PianoMechanicalGate.permitsFingerTransfer(
                                from: before.contact.contact.midiNote, at: before.contact.releaseSeconds,
                                to: after.contact.contact.midiNote, at: onset)
                    }
                }) else { continue }
                transition = value
            } else {
                transition = 0
            }
            // 在每手截断前计入下一击自己的复奏代价；合成双手时不重复计入。
            var reattackCost = 0.0
            if !context.reattacks.isEmpty {
                for a in shape.assignments where a.contact.onsetSeconds == onset {
                    guard let link = context.reattacks[a.contact.contact.occurrenceID],
                          let prior = remembered[link.previousID] else { continue }
                    let sameHand = prior.hand == hand
                    reattackCost += Self.repeatPreference(sameFinger: sameHand && prior.finger == a.finger,
                                                         recoveryPressure: link.pressure)
                    if !sameHand { reattackCost += handSwitchCost }
                }
            }
            let newWindow = jointPrediction(from: previous, to: shape, hand: hand, predictions: predictions)
                .flatMap { windowIDs[$0] }.flatMap { paidWindows.contains($0) ? nil : $0 }
            candidates.append(.init(shape: shape, cost: shape.staticCost + transition + reattackCost,
                                    tieBreak: candidate.tieBreak, activeKey: candidate.activeKey,
                                    newWindow: newWindow))
        }
        func potential(_ state: JointShape) -> Double {
            state.cost - (state.newWindow == nil ? 0 : PianoDamperWindowLedger.activationBenefit)
        }
        candidates.sort {
            let a = potential($0), b = potential($1)
            return a == b ? $0.tieBreak < $1.tieBreak : a < b
        }
        guard candidates.count > limit else { return candidates }
        guard candidates.contains(where: { $0.newWindow != nil }) else {
            pruned += candidates.count - limit
            return Array(candidates.prefix(limit))
        }
        // 联合计账前保留该手的两种选择；即使单手只剩一槽，也不能提前假定另一手没踩板。
        // 双手配对后仍受原有的全局状态与转移预算限制。
        var signatures = Set<Int?>()
        let representatives = candidates.filter { signatures.insert($0.newWindow).inserted }
        let reserved = Set(representatives.map(\.tieBreak))
        let capacity = max(limit, representatives.count)
        let retained = Array((representatives + candidates.filter { !reserved.contains($0.tieBreak) }).prefix(capacity))
        pruned += candidates.count - retained.count
        return retained
    }

    func jointPrediction(from previous: Shape?, to current: Shape, hand: ScoreHand,
                         predictions: [String: PianoFingerDamperBridge]) -> ClosedRange<Double>? {
        guard !predictions.isEmpty, let previous else { return nil }
        let from = previous.assignments.filter { $0.contact.onsetSeconds == previous.onsetSeconds }
        let to = current.assignments.filter { $0.contact.onsetSeconds == current.onsetSeconds }
        guard from.count == 1, to.count == 1, let a = from.first, let b = to.first,
              a.contact.contact.midiNote != b.contact.contact.midiNote,
              let bridge = predictions[b.contact.contact.occurrenceID] else { return nil }
        return bridge.activatedPrediction(after: a.contact.contact.occurrenceID,
                                           hand: hand, fromFinger: a.finger, toFinger: b.finger)
    }

    func jointStateOrder(_ lhs: JointState, _ rhs: JointState) -> Bool {
        lhs.cost == rhs.cost ? lhs.key < rhs.key : lhs.cost < rhs.cost
    }

    func jointShapeKey(_ shape: Shape?) -> String {
        guard let shape else { return "-" }
        return shape.assignments.map { "\($0.contact.contact.occurrenceID)=\($0.finger)" }.sorted().joined(separator: ";")
    }

    func jointActiveKey(_ shape: Shape?, onset: Double) -> String {
        (shape?.assignments.filter { $0.contact.releaseSeconds > onset }
            .map { $0.contact.contact.occurrenceID }.sorted() ?? []).joined(separator: ";")
    }

    func jointAddedResults(left: Shape?, right: Shape?, onset: Double) -> [Result] {
        [left, right].compactMap { $0 }.flatMap { shape in
            shape.assignments.filter { $0.contact.onsetSeconds == onset }.map { assignment in
                Result(occurrenceID: assignment.contact.contact.occurrenceID,
                    resolution: .planned(hand: assignment.contact.hand, finger: assignment.finger,
                        source: assignment.contact.manualFinger == nil ? .planned : .score))
            }
        }
    }
}
