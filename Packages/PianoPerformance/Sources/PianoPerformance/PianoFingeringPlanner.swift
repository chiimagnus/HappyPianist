import Foundation
import MusicCore
import ScorePerformance

/// A bounded, deterministic dynamic-programming planner for one transport contact line.
public struct PianoFingeringPlanner: Sendable {
    public enum UnplannedReason: String, Equatable, Sendable {
        case missingTiming
        case missingKey
        case unknownHand
        case manualHandConflict
        case invalidManualFingering
        case ambiguousManualFingering
        case fingeringConflict
        case tooManySimultaneousNotes
        case spanExceeded
        case noSolution
    }

    public enum Resolution: Equatable, Sendable {
        case planned(hand: ScoreHand, finger: Int, source: PianoFingeringSource)
        case unplanned(UnplannedReason)
    }

    public struct Result: Equatable, Identifiable, Sendable {
        public let occurrenceID: String
        public let resolution: Resolution

        public var id: String {
            occurrenceID
        }

        public init(occurrenceID: String, resolution: Resolution) {
            self.occurrenceID = occurrenceID
            self.resolution = resolution
        }
    }

    public struct Plan: Equatable, Sendable {
        public let results: [Result]

        public init(results: [Result]) {
            self.results = results.sorted { $0.occurrenceID < $1.occurrenceID }
        }

        public func result(forOccurrenceID occurrenceID: String) -> Result? {
            results.first { $0.occurrenceID == occurrenceID }
        }
    }

    // ponytail: 工作量按窗口约束；每手最多 5 个活动接触、120 个候选。48 组分窗锁定前窗仍持键的末态，未覆盖更远的全局最优。
    private static let maximumGroupsPerPhrase = 48
    private static let phraseBreakSeconds: TimeInterval = 0.8
    private static let neutralFingerSpacingMeters = 0.02
    private static let fingerPreferenceCost = 0.04
    let motionLimits: PianoFingeringMotionLimits

    public init(motionLimits: PianoFingeringMotionLimits = PianoFingeringMotionLimits()) {
        self.motionLimits = motionLimits
    }

    public func plan(
        contacts contactTimeline: PianoKeyContactTimeline,
        keyboardLayout: PianoFingeringKeyboardLayout
    ) throws -> Plan {
        try Task.checkCancellation()

        var resolutionByOccurrenceID: [String: Resolution] = [:]
        var resolvedContacts: [ResolvedContact] = []

        for contact in contactTimeline.contacts {
            try Task.checkCancellation()
            guard let onsetSeconds = contact.onsetSeconds, let releaseSeconds = contact.releaseSeconds,
                  onsetSeconds.isFinite, releaseSeconds.isFinite, releaseSeconds >= onsetSeconds else {
                resolutionByOccurrenceID[contact.occurrenceID] = .unplanned(.missingTiming)
                continue
            }
            guard let key = keyboardLayout.key(forMIDINote: contact.midiNote) else {
                resolutionByOccurrenceID[contact.occurrenceID] = .unplanned(.missingKey)
                continue
            }

            switch resolvedHand(for: contact) {
            case let .unplanned(reason):
                resolutionByOccurrenceID[contact.occurrenceID] = .unplanned(reason)
            case let .resolved(hand):
                switch manualFingering(for: contact, hand: hand) {
                case let .unplanned(reason):
                    resolutionByOccurrenceID[contact.occurrenceID] = .unplanned(reason)
                case let .finger(finger):
                    resolvedContacts.append(ResolvedContact(
                        contact: contact,
                        hand: hand,
                        key: key,
                        onsetSeconds: onsetSeconds,
                        releaseSeconds: releaseSeconds,
                        manualFinger: finger
                    ))
                }
            }
        }

        for hand in [ScoreHand.left, .right] {
            let contacts = resolvedContacts.filter { $0.hand == hand }
            try plan(
                contacts: contacts,
                hand: hand,
                into: &resolutionByOccurrenceID
            )
        }

        return Plan(results: contactTimeline.contacts.map { contact in
            Result(
                occurrenceID: contact.occurrenceID,
                resolution: resolutionByOccurrenceID[contact.occurrenceID] ?? .unplanned(.noSolution)
            )
        })
    }

    private func plan(
        contacts: [ResolvedContact],
        hand: ScoreHand,
        into resolutionByOccurrenceID: inout [String: Resolution]
    ) throws {
        let groups = grouped(contacts)
        var activeContacts: [ResolvedContact] = []
        var pendingGroups: [CandidateGroup] = []
        var pendingReleaseSeconds = -Double.infinity
        var precedingShape: Shape?

        func isUnplanned(_ contact: ResolvedContact) -> Bool {
            if case .some(.unplanned(_)) = resolutionByOccurrenceID[contact.contact.occurrenceID] {
                return true
            }
            return false
        }

        func recordUnplanned(_ contacts: [ResolvedContact], reason: UnplannedReason) {
            for contact in contacts where isUnplanned(contact) == false {
                resolutionByOccurrenceID[contact.contact.occurrenceID] = .unplanned(reason)
            }
        }

        func resolvePendingGroups() throws {
            guard pendingGroups.isEmpty == false else { return }
            defer {
                pendingGroups.removeAll(keepingCapacity: true)
                pendingReleaseSeconds = -Double.infinity
            }
            try Task.checkCancellation()
            guard let shapes = try bestShapes(for: pendingGroups, hand: hand, precedingShape: precedingShape) else {
                for group in pendingGroups {
                    recordUnplanned(group.candidates.first?.assignments.map(\.contact) ?? [], reason: .noSolution)
                }
                precedingShape = nil
                return
            }
            for shape in shapes {
                for assignment in shape.assignments where assignment.contact.onsetSeconds == shape.onsetSeconds {
                    let source = assignment.contact.contact.performance?.fingeringSource
                        ?? (assignment.contact.manualFinger == nil ? PianoFingeringSource.planned : .score)
                    resolutionByOccurrenceID[assignment.contact.contact.occurrenceID] = .planned(
                        hand: hand,
                        finger: assignment.finger,
                        source: source
                    )
                }
            }
            precedingShape = shapes.last
        }

        for attackGroup in groups {
            try Task.checkCancellation()
            activeContacts.removeAll { $0.releaseSeconds <= attackGroup.onsetSeconds }
            activeContacts.append(contentsOf: attackGroup.contacts)
            let group = ContactGroup(onsetSeconds: attackGroup.onsetSeconds, contacts: activeContacts)
            if pendingGroups.isEmpty == false,
               attackGroup.contacts.contains(where: { $0.contact.carriedIn }) ||
                group.onsetSeconds > pendingReleaseSeconds + Self.phraseBreakSeconds ||
                pendingGroups.count == Self.maximumGroupsPerPhrase
            {
                try resolvePendingGroups()
            }
            if group.contacts.contains(where: isUnplanned) {
                try resolvePendingGroups()
                recordUnplanned(group.contacts, reason: .noSolution)
                precedingShape = nil
                continue
            }
            switch candidateGroup(from: group, hand: hand) {
            case let .candidate(candidateGroup):
                pendingGroups.append(candidateGroup)
                pendingReleaseSeconds = max(pendingReleaseSeconds,
                    group.contacts.map(\.releaseSeconds).max() ?? group.onsetSeconds)
            case let .unplanned(reason):
                try resolvePendingGroups()
                recordUnplanned(group.contacts, reason: reason)
                precedingShape = nil
            }
        }
        try resolvePendingGroups()
    }

    private func grouped(_ contacts: [ResolvedContact]) -> [ContactGroup] {
        let ordered = contacts.sorted {
            if $0.onsetSeconds != $1.onsetSeconds { return $0.onsetSeconds < $1.onsetSeconds }
            if $0.key.localX != $1.key.localX { return $0.key.localX < $1.key.localX }
            return $0.contact.occurrenceID < $1.contact.occurrenceID
        }
        var groups: [ContactGroup] = []
        for contact in ordered {
            if let index = groups.indices.last, groups[index].onsetSeconds == contact.onsetSeconds {
                groups[index].contacts.append(contact)
            } else {
                groups.append(ContactGroup(onsetSeconds: contact.onsetSeconds, contacts: [contact]))
            }
        }
        return groups
    }

    func candidateGroup(
        from group: ContactGroup,
        hand: ScoreHand
    ) -> CandidateGroupResult {
        guard group.contacts.count <= 5 else { return .unplanned(.tooManySimultaneousNotes) }
        let sortedContacts = group.contacts.sorted {
            if $0.key.localX != $1.key.localX { return $0.key.localX < $1.key.localX }
            return $0.contact.occurrenceID < $1.contact.occurrenceID
        }
        guard Set(sortedContacts.map { $0.contact.midiNote }).count == sortedContacts.count else {
            return .unplanned(.fingeringConflict)
        }
        guard let span = PianoFingeringKeyboardLayout.minimumContactSpan(of: sortedContacts.map(\.key)),
              span <= motionLimits.maximumHandSpanMeters
        else {
            return .unplanned(.spanExceeded)
        }

        var partials = [FingerVector(fingers: [], usedFingers: [])]
        for (index, contact) in sortedContacts.enumerated() {
            let previousChordIndex = sortedContacts[..<index].lastIndex { $0.onsetSeconds == contact.onsetSeconds }
            let availableFingers = contact.manualFinger.map { [$0] } ?? Array(1 ... 5)
            var next: [FingerVector] = []
            for partial in partials {
                for finger in availableFingers where partial.usedFingers.contains(finger) == false {
                    // Only notes with the same original attack form an ordered chord.
                    if let previousChordIndex,
                       hand == .right ? finger <= partial.fingers[previousChordIndex]
                        : finger >= partial.fingers[previousChordIndex]
                    {
                        continue
                    }
                    next.append(FingerVector(
                        fingers: partial.fingers + [finger],
                        usedFingers: partial.usedFingers.union([finger])
                    ))
                }
            }
            partials = next
        }
        guard partials.isEmpty == false else { return .unplanned(.fingeringConflict) }

        let candidates = partials.map { vector in
            let assignments = zip(sortedContacts, vector.fingers).map {
                Assignment(contact: $0.0, finger: $0.1)
            }
            return Shape(
                assignments: assignments,
                onsetSeconds: group.onsetSeconds,
                releaseSeconds: assignments.map { $0.contact.releaseSeconds }.max() ?? group.onsetSeconds,
                anchorX: assignments.map { assignment in
                    assignment.contact.key.localX - fingerOffset(for: assignment.finger, hand: hand)
                }.reduce(0, +) / Double(assignments.count),
                staticCost: staticCost(assignments: assignments, onsetSeconds: group.onsetSeconds, hand: hand)
            )
        }
        return .candidate(CandidateGroup(onsetSeconds: group.onsetSeconds, candidates: candidates))
    }

    private func bestShapes(
        for phrase: [CandidateGroup],
        hand: ScoreHand,
        precedingShape: Shape?
    ) throws -> [Shape]? {
        guard let first = phrase.first else { return [] }
        let predecessor = precedingShape.flatMap { shape in
            shape.assignments.contains { $0.contact.releaseSeconds > first.onsetSeconds } ? shape : nil
        }
        var states: [State] = []
        for candidate in first.candidates {
            try Task.checkCancellation()
            let entryCost: Double?
            if let predecessor {
                entryCost = transitionCost(from: predecessor, to: candidate, hand: hand)
            } else {
                entryCost = 0
            }
            states.append(State(cost: entryCost.map { candidate.staticCost + $0 } ?? .infinity, previousIndex: nil))
        }
        guard states.contains(where: { $0.cost.isFinite }) else { return nil }
        var stateRows = [states]

        for groupIndex in phrase.indices.dropFirst() {
            try Task.checkCancellation()
            let group = phrase[groupIndex]
            let previousGroup = phrase[groupIndex - 1]
            var nextStates: [State] = []
            for candidate in group.candidates {
                try Task.checkCancellation()
                var bestState: State?
                for (previousIndex, previousState) in states.enumerated() {
                    guard previousState.cost.isFinite else { continue }
                    guard let transitionCost = transitionCost(
                        from: previousGroup.candidates[previousIndex],
                        to: candidate,
                        hand: hand
                    ) else {
                        continue
                    }
                    let state = State(
                        cost: previousState.cost + candidate.staticCost + transitionCost,
                        previousIndex: previousIndex
                    )
                    if bestState == nil || state.cost < bestState!.cost {
                        bestState = state
                    }
                }
                // Preserve candidate indices while discarding only unreachable paths.
                nextStates.append(bestState ?? State(cost: .infinity, previousIndex: nil))
            }
            guard nextStates.contains(where: { $0.cost.isFinite }) else { return nil }
            states = nextStates
            stateRows.append(states)
        }

        guard let finalIndex = states.indices.min(by: { states[$0].cost < states[$1].cost }),
              states[finalIndex].cost.isFinite else { return nil }
        var shapes = Array(repeating: first.candidates[0], count: phrase.count)
        var candidateIndex = finalIndex
        for groupIndex in phrase.indices.reversed() {
            shapes[groupIndex] = phrase[groupIndex].candidates[candidateIndex]
            guard groupIndex > phrase.startIndex else { break }
            guard let previousIndex = stateRows[groupIndex][candidateIndex].previousIndex else { return nil }
            candidateIndex = previousIndex
        }
        return shapes
    }

    private func staticCost(
        assignments: [Assignment],
        onsetSeconds: TimeInterval,
        hand: ScoreHand
    ) -> Double {
        let attacks = assignments.filter { $0.contact.onsetSeconds == onsetSeconds }
        var cost = attacks.enumerated().reduce(0.0) { cost, item in
            let preferredFinger = hand == .right ? item.offset + 1 : attacks.count - item.offset
            let orderCost = attacks.count == 1 ? 0 : Double(abs(item.element.finger - preferredFinger)) * Self.fingerPreferenceCost
            let blackThumbCost = item.element.contact.key.kind == .black && item.element.finger == 1 ? 0.12 : 0
            return cost + orderCost + blackThumbCost
        }
        // ponytail: 20 mm 沿用指偏移启发式；压拢与伸展同为软偏好，不代表人体或网格可达上限。
        // 包含仍持键的所有指对，并保留间距方向，避免把反向跨指误算成自然展开。
        for (index, low) in assignments.enumerated() {
            for high in assignments.dropFirst(index + 1) {
                let keySpan = high.contact.key.localX - low.contact.key.localX
                let neutralSpan = fingerOffset(for: high.finger, hand: hand)
                    - fingerOffset(for: low.finger, hand: hand)
                let deviationUnits = (keySpan - neutralSpan) / Self.neutralFingerSpacingMeters
                cost += deviationUnits * deviationUnits * Self.fingerPreferenceCost
            }
        }
        return cost
    }

    func transitionCost(from previous: Shape, to current: Shape, hand: ScoreHand,
                        contextualReattacks: Set<String> = [],
                        damperBridges: [String: PianoFingerDamperBridge] = [:]) -> Double? {
        for held in previous.assignments where held.contact.releaseSeconds > current.onsetSeconds {
            guard let continuation = current.assignments.first(where: {
                $0.contact.contact.occurrenceID == held.contact.contact.occurrenceID
            }), continuation.finger == held.finger else { return nil }
        }
        // Occupancy is enforced here; continuous skin reach remains a clip-validation responsibility.
        let availableSeconds = max(0.01, current.onsetSeconds - previous.onsetSeconds)
        let travel = abs(current.anchorX - previous.anchorX)
        // ponytail: 20 mm 中性指距只能排序，均值不是实际腕位；速度硬门归连续轨迹的真实 FK 所有者。
        var cost = travel / availableSeconds * 0.02

        var currentAttackCount = 0
        var currentAttackIndex = 0
        for index in current.assignments.indices where
                current.assignments[index].contact.onsetSeconds == current.onsetSeconds {
            currentAttackCount += 1
            currentAttackIndex = index
            let currentAssignment = current.assignments[index]
            guard !contextualReattacks.contains(currentAssignment.contact.contact.occurrenceID),
                  let previousAssignment = previous.assignments.first(where: {
                $0.contact.contact.midiNote == currentAssignment.contact.contact.midiNote
            }) else {
                continue
            }
            cost += Self.repeatPreference(sameFinger: previousAssignment.finger == currentAssignment.finger)
        }

        guard currentAttackCount == 1 else { return cost }
        var previousAttackIndex: Int?
        for index in previous.assignments.indices where
                previous.assignments[index].contact.onsetSeconds == previous.onsetSeconds {
            guard previousAttackIndex == nil else { return cost }
            previousAttackIndex = index
        }
        guard let previousAttackIndex else { return cost }
        let previousAssignment = previous.assignments[previousAttackIndex]
        let currentAssignment = current.assignments[currentAttackIndex]
        let interval = currentAssignment.contact.contact.midiNote - previousAssignment.contact.contact.midiNote
        let previousFinger = orientedFinger(previousAssignment.finger, hand: hand)
        let currentFinger = orientedFinger(currentAssignment.finger, hand: hand)
        // Keyboard order is mirrored, but the thumb remains physical finger 1 on either hand.
        let thumbUnder = [3, 4].contains(previousAssignment.finger) && currentAssignment.finger == 1
        let overThumb = previousAssignment.finger == 1 && [3, 4].contains(currentAssignment.finger)
        let movingOutward = hand == .right ? interval > 0 : interval < 0
        let preferredCrossover = movingOutward ? thumbUnder : overThumb
        let next = currentAssignment.contact.contact.occurrenceID
        let previousID = previousAssignment.contact.contact.occurrenceID
        // 有踏板的候选仍走上方同一机械约束；只比较可听接续下的同指重新落键。
        // 代价包含一次踩板的清晰度开销，不能把湿的同指横移当成无代价。
        let bridge = damperBridges[next].flatMap { $0.from == previousID ? $0 : nil }
        let writtenSustain = bridge?.authoredSupport == .fullSustain
        let predictedSustain = bridge?.authoredSupport == nil && bridge?.usesPedal(
            fromHand: hand, fromFinger: previousAssignment.finger, toHand: hand, toFinger: currentAssignment.finger
        ) == true
        // 谱内的满踏已经承担声音接续；手指仍完全释放后才换键，只减轻干奏的连续顺指偏好。
        let directionWeight = writtenSustain ? 0.55 : 1
        let inversionCost = predictedSustain ? 0.035 : 0.08 * directionWeight
        cost += Double(abs(currentFinger - previousFinger)) * 0.015
        if interval > 0 {
            if currentFinger == previousFinger + 1 {
                cost -= 0.16 * directionWeight
            } else if preferredCrossover {
                // A crossing receives a smaller bonus than a sequential finger.
                cost -= 0.14 * directionWeight
            } else if currentFinger <= previousFinger {
                cost += inversionCost
            } else {
                cost += Double(currentFinger - previousFinger - 1) * 0.04 * directionWeight
            }
        } else if interval < 0 {
            if currentFinger == previousFinger - 1 {
                cost -= 0.16 * directionWeight
            } else if preferredCrossover {
                // A crossing receives a smaller bonus than a sequential finger.
                cost -= 0.14 * directionWeight
            } else if currentFinger >= previousFinger {
                cost += inversionCost
            } else {
                cost += Double(previousFinger - currentFinger - 1) * 0.04 * directionWeight
            }
        }
        return cost
    }

    static func repeatPreference(sameFinger: Bool, recoveryPressure: Double = 0) -> Double {
        // 余量影响选择，不是切换速度硬门，也不让松键前的音符变为可编辑。
        sameFinger ? -0.12 + 0.40 * recoveryPressure : 0.08
    }

    private func fingerOffset(for finger: Int, hand: ScoreHand) -> Double {
        let offset = Double(finger - 3) * Self.neutralFingerSpacingMeters
        return hand == .right ? offset : -offset
    }

    private func orientedFinger(_ finger: Int, hand: ScoreHand) -> Int {
        hand == .right ? finger : 6 - finger
    }

    private func resolvedHand(for contact: PianoKeyContactTimeline.Contact) -> HandResolution {
        let manualHands = contact.fingerings.filter { !$0.text.isEmpty }.compactMap { fingering -> ScoreHand? in
            switch fingering.hand {
            case .left: return .left
            case .right: return .right
            case .unspecified, .unsupported: return nil
            }
        }
        let distinctManualHands = manualHands.reduce(into: [ScoreHand]()) { result, hand in
            if result.contains(hand) == false { result.append(hand) }
        }

        switch contact.hand {
        case .left, .right:
            guard distinctManualHands.allSatisfy({ $0 == contact.hand }) else {
                return .unplanned(.manualHandConflict)
            }
            return .resolved(contact.hand)
        case .unknown:
            if distinctManualHands.count == 1, let hand = distinctManualHands.first {
                return .resolved(hand)
            }
            if distinctManualHands.count > 1 {
                return .unplanned(.manualHandConflict)
            }
            switch contact.staff {
            case 1: return .resolved(.right)
            case 2: return .resolved(.left)
            default: return .unplanned(.unknownHand)
            }
        }
    }

    func manualFingering(
        for contact: PianoKeyContactTimeline.Contact,
        hand: ScoreHand
    ) -> ManualFingering {
        if let performance = contact.performance, !(1...5).contains(performance.finger) {
            return .unplanned(.invalidManualFingering)
        }
        let manual = contact.fingerings.filter { !$0.text.isEmpty }
        guard !manual.isEmpty else { return .finger(contact.performance?.finger) }
        var values: [Int] = []
        for fingering in manual {
            switch fingering.hand {
            case .left where hand != .left, .right where hand != .right:
                return .unplanned(.manualHandConflict)
            case .unsupported:
                return .unplanned(.invalidManualFingering)
            case .left, .right, .unspecified:
                guard let value = Int(fingering.text), (1 ... 5).contains(value) else {
                    return .unplanned(.invalidManualFingering)
                }
                values.append(value)
            }
        }
        let distinctValues = values.reduce(into: [Int]()) { result, value in
            if result.contains(value) == false { result.append(value) }
        }
        guard distinctValues.count == 1, let value = distinctValues.first else {
            return .unplanned(.ambiguousManualFingering)
        }
        if let performance = contact.performance, performance.finger != value {
            return .unplanned(.fingeringConflict)
        }
        return .finger(value)
    }
}

extension PianoFingeringPlanner {
    struct ResolvedContact: Sendable {
        let contact: PianoKeyContactTimeline.Contact
        let hand: ScoreHand
        let key: PianoFingeringKeyboardLayout.Key
        let onsetSeconds: TimeInterval
        let releaseSeconds: TimeInterval
        let manualFinger: Int?
    }

    struct ContactGroup: Sendable {
        let onsetSeconds: TimeInterval
        var contacts: [ResolvedContact]
    }

    struct CandidateGroup: Sendable {
        let onsetSeconds: TimeInterval
        let candidates: [Shape]
    }

    struct FingerVector {
        let fingers: [Int]
        let usedFingers: Set<Int>
    }

    struct Assignment: Sendable {
        let contact: ResolvedContact
        let finger: Int

        init(contact: ResolvedContact, finger: Int) {
            self.contact = contact
            self.finger = finger
        }
    }

    struct Shape: Sendable {
        let assignments: [Assignment]
        let onsetSeconds: TimeInterval
        let releaseSeconds: TimeInterval
        let anchorX: Double
        let staticCost: Double
    }

    struct State {
        let cost: Double
        let previousIndex: Int?
    }

    enum HandResolution {
        case resolved(ScoreHand)
        case unplanned(UnplannedReason)
    }

    enum ManualFingering {
        case finger(Int?)
        case unplanned(UnplannedReason)
    }

    enum CandidateGroupResult {
        case candidate(CandidateGroup)
        case unplanned(UnplannedReason)
    }
}
