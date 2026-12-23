import PianoPerformance
import simd

extension RecitalEventMotion {
    struct HandGesture {
        private let hand: Hand
        private let plan: [Goal]
        private let clock: [Double]
        private let repeating: [ClosedRange<Double>]
        private let followingAttacks: [Int?]

        init(hand: Hand, plan: [Goal], clock: [Double], repeating: [ClosedRange<Double>]) {
            self.hand = hand
            self.plan = plan
            self.clock = clock
            self.repeating = repeating
            var next: Int?
            followingAttacks = Array(clock.indices.reversed().map { index -> Int? in
                let following = next
                if plan[index].supportTargets.contains(where: { $0.event.start == clock[index] }) { next = index }
                return following
            }.reversed())
        }

        func initialPose(update: inout PalmUpdate) throws -> State {
            let goal = plan[0]
            var seed = goal.seed
            seed.limit(hand)
            let palm = try palmPose(hand, goal, seed, at: goal.t, .lead, &update)
            return try fingerPose(hand, goal, palm, palm, steps: 10)
        }

        func section(from start: Int, through end: Int, following next: Int) -> Section {
            .init(hand: hand, plan: plan, clock: clock, start: start, end: end, next: next,
                  followingAttack: followingAttacks[start],
                  coasting: repeating.contains { $0.contains(clock[start]) && $0.contains(clock[end]) })
        }

        struct Section {
            private let hand: Hand
            private let plan: [Goal]
            private let clock: [Double]
            private let start, end, next: Int
            private let followingAttack: Int?
            private let coasting: Bool
            private let pressureFinger: Int?
            let retainsSupport: Bool

            init(hand: Hand, plan: [Goal], clock: [Double], start: Int, end: Int, next: Int,
                 followingAttack: Int?, coasting: Bool) {
                self.hand = hand
                self.plan = plan
                self.clock = clock
                self.start = start
                self.end = end
                self.next = next
                self.followingAttack = followingAttack
                self.coasting = coasting
                pressureFinger = isolatedPressure(plan, from: start, to: end)
                retainsSupport = plan[start].supportTargets.contains { old in
                    old.duty == .hold && plan[start + 1].supportTargets.contains { following in
                        following.event.id == old.event.id && following.duty == .hold
                    }
                }
            }

            private var offsets: ClosedRange<Int> { 1...end - start }
            private var elapsed: Double { clock[end] - clock[start] }
            var canCarryPressure: Bool { pressureFinger != nil }
            var pressureEvent: Event? { pressureFinger.flatMap { plan[start].targets[$0]?.event } }

            func alternatives(from initial: State, incoming previous: Vars, update: inout PalmUpdate,
                              checkBudget: () throws -> Void) throws -> [HandSegment] {
                let transport = (start...end).contains { plan[$0].needsTravel }
                var choices: [PalmChoice] = transport ? [.lead, .nearSide] : [.stay, .followKeyTravel]
                if handoffDuties(plan[end], from: clock[start]) != nil { choices.append(.shareSupport) }
                if !plan[end].sharedSupportTargets.isEmpty { choices.append(.respondToReach) }
                // Coasting does not displace the ordinary candidates:
                // another finger of this hand can need a new support.
                if coasting || plan[start].catchingUp { choices.insert(.continueTravel, at: 0) }
                var attack: (target: State, time: Double, turn: PalmSegment?)?
                let mayTravel = plan[start].supportTargets.allSatisfy { $0.event.release <= clock[end] }
                if let targeting = followingAttack, targeting >= end, !coasting,
                   plan[start].supportTargets.allSatisfy({ $0.event.release <= clock[targeting] }) {
                    let previousKeys = Set(plan[start].targets.compactMap { target -> Int? in
                        guard let target, target.duty != .free else { return nil }
                        return target.event.midi
                    })
                    let newKeys = plan[targeting].supportTargets.filter {
                        $0.event.start == clock[targeting] && !previousKeys.contains($0.event.midi)
                    }
                    let seconds = clock[targeting] - clock[start]
                    let delta = plan[targeting].nominal - initial.p
                    let heading = V(delta.x, 0, delta.z)
                    // Find the real next downward stroke, even when it
                    // lies beyond the very next fitting seam.
                    if let width = newKeys.map(\.key.width).min(),
                       simd_length(heading) > width,
                       seconds <= approachHorizon + elapsed + simd_length(heading) / 1.18 {
                        let target = try palmPose(hand, plan[targeting], initial, at: clock[start], .lead, &update)
                        let ordinary = try palmPose(hand, plan[end], initial, at: clock[start], .lead, &update)
                        let turn = turnTowardAttack(hand, from: initial, incoming: previous, ordinary: ordinary,
                            target: target, seconds: seconds, elapsed: elapsed, keyWidth: width)
                        attack = (target, clock[targeting], turn)
                        if turn != nil { choices.append(.prepareTurn) }
                    }
                }
                var result: [HandSegment] = []
                let held = plan[start].supportTargets.map(\.event.id)
                // Until the key starts to rise, an established support
                // is still valid if the only change is a future target.
                let closesHeldEdge = plan[end].targets.contains { $0?.duty.closesHeldEdge == true }
                if !held.isEmpty, (0..<7).allSatisfy({ previous[$0] == 0 }),
                   (start...end).allSatisfy({ i in
                       let required = plan[i].targets.compactMap { $0 }.filter { $0.duty != .free || $0.followsRearm }
                       return required.map(\.event.id) == held &&
                           required.allSatisfy { $0.duty == .hold || (i == end && $0.duty.closesHeldEdge) }
                   }) {
                    let preparing = (start...end).contains { i in
                        !plan[i].upcoming.isEmpty || plan[i].targets.contains { $0?.duty == .free }
                    }
                    result.append(.init(poses: Array(repeating: initial, count: end - start + 1), outgoing: .zero,
                                        supportOnlyFallback: closesHeldEdge || preparing))
                }
                for choice in choices {
                    try checkBudget()
                    guard let arm = try palmTrack(choice, transport: transport, turn: attack?.turn,
                                                  from: initial, incoming: previous,
                                                  update: &update, checkBudget: checkBudget) else { continue }
                    let span = try articulate(along: arm.poses, continueReference: false)
                    if !result.contains(where: { other in
                        !other.supportOnlyFallback && other.outgoing == arm.outgoing &&
                            zip(other.poses, span).allSatisfy({ $0.x == $1.x })
                    }) {
                        result.append(.init(poses: span, outgoing: arm.outgoing))
                    }
                }
                if let attack, mayTravel {
                    let until = attack.time - clock[end]
                    let available = attack.time - clock[start]
                    // Compare every available continuation, including a
                    // still palm, against the same musical deadline.
                    // This is travel time, not a claim of physical contact.
                    for i in result.indices {
                        let ready = result[i].poses.last!
                        let travel = armCost(hand, ready.x, attack.target.x) * armTimeMargin
                        result[i].approach = max(0, travel - until) / available
                    }
                }
                for index in result.indices {
                    result[index].supportLoss = supportLoss(along: result[index].poses)
                }
                return result
            }

            private func palmTrack(_ choice: PalmChoice, transport: Bool, turn: PalmSegment?,
                                   from initial: State, incoming previous: Vars, update: inout PalmUpdate,
                                   checkBudget: () throws -> Void) throws -> (poses: [State], outgoing: Vars)? {
                let guide: PalmChoice = choice == .prepareTurn ? .lead :
                    (choice == .respondToReach ? (transport ? .lead : .stay) : choice)
                var endArm = try palmPose(hand, plan[end], initial, at: clock[start], guide, &update)
                if choice == .respondToReach {
                    let supporting = try coordinatedSupport(hand, plan[end], endArm, &update)
                    guard supporting.x != endArm.x else { return nil }
                    endArm = supporting
                }
                var outgoing = Vars.zero
                if choice == .prepareTurn {
                    guard let turn else { return nil }
                    endArm.x = turn.last
                    endArm.refreshArm(hand)
                    outgoing = turn.outgoing
                } else if choice == .continueTravel {
                    guard let linear = PalmSegment.coasting(first: initial.x, velocity: previous, over: elapsed,
                                                            following: clock[next] - clock[end],
                                                            lower: hand.lower, upper: hand.upper) else { return nil }
                    endArm.x = linear.last
                    endArm.refreshArm(hand)
                    outgoing = linear.outgoing
                } else if choice == .stay {
                    // To stop, brake over the real interval rather
                    // than replacing the previous velocity outright.
                    let displacement = previous * (elapsed * 0.5)
                    for j in 0..<7 { endArm.x[j] = initial.x[j] + displacement[j] }
                    endArm.limitArm(hand)
                } else {
                    endArm = connectedPalm(hand, from: initial, toward: endArm, over: elapsed)
                    if next > end {
                        let dt = clock[next] - clock[end]
                        var future = try palmPose(hand, plan[next], endArm, at: clock[end], guide, &update)
                        if choice == .respondToReach {
                            try checkBudget()
                            future = try coordinatedSupport(hand, plan[next], future, &update)
                        }
                        for j in 0..<7 {
                            let v = PalmSegment.tangent(chord: (endArm.x[j] - initial.x[j]) / elapsed,
                                                        next: (future.x[j] - endArm.x[j]) / dt)
                            let low = max((endArm.x[j] - hand.upper[j]) * 3 / elapsed,
                                          (hand.lower[j] - endArm.x[j]) * 3 / dt)
                            let high = min((endArm.x[j] - hand.lower[j]) * 3 / elapsed,
                                           (hand.upper[j] - endArm.x[j]) * 3 / dt)
                            outgoing[j] = clamp(v, low, high)
                        }
                    }
                }
                let wanted = PalmSegment(first: initial.x, last: endArm.x, incoming: previous,
                                         outgoing: outgoing, seconds: elapsed)
                return try fitPalmCurve(hand, wanted, initial, clock: clock, start: start, end: end,
                                        following: clock[next] - clock[end], checkBudget: checkBudget)
            }

            private func articulate(along arm: [State], continueReference: Bool) throws -> [State] {
                var span = [arm[0]]
                for i in offsets {
                    let goal = plan[start + i], previous = span.last!
                    var local = arm[i]
                    for j in 7..<27 { local.x[j] = previous.x[j] }
                    var reference = local
                    if !continueReference {
                        for finger in 0..<5 where goal.targets[finger]?.followsKey != true {
                            reference.setDigitAngles(goal.seed.digitAngles(finger), for: finger)
                        }
                    }
                    let fitted = try fingerPose(hand, goal, local, reference, steps: 8)
                    span.append(connectedFingers(from: previous, toward: fitted,
                                                 over: clock[start + i] - clock[start + i - 1]))
                }
                return span
            }

            func continuingSupport(_ segment: HandSegment, checkBudget: () throws -> Void) throws -> HandSegment? {
                guard retainsSupport else { return nil }
                try checkBudget()
                let span = try articulate(along: segment.poses, continueReference: true)
                guard zip(span, segment.poses).contains(where: { $0.x != $1.x }) else { return nil }
                return .init(poses: span, outgoing: segment.outgoing, approach: segment.approach,
                             supportLoss: supportLoss(along: span))
            }

            // Reuse the same arm and digit endpoints, but time their shape change to the
            // mechanical descent rather than wall time. A moving arm needs its own approach.
            func rephasingPressure(_ segment: HandSegment, incoming: Vars, endingAt: State? = nil,
                                   compensatingChord: Bool = false, checkBudget: () throws -> Void) throws -> HandSegment? {
                guard let finger = pressureFinger, end - start > 1,
                      (0..<7).allSatisfy({ incoming[$0] == 0 }),
                      !segment.supportOnlyFallback, segment.poses.count == end - start + 1,
                      let first = segment.poses.first, let last = endingAt ?? segment.poses.last,
                      first.x != last.x else { return nil }
                let depth = plan[start...end].map { Double($0.targets[finger]!.keyDepth) }
                let travel = depth.last! - depth[0]
                guard travel.isFinite, travel > 0 else { return nil }
                var phase = depth.map { ($0 - depth[0]) / travel }
                if compensatingChord {
                    var excess = Array(repeating: 0.0, count: phase.count)
                    for i in offsets {
                        try checkBudget()
                        let a = clock[start + i - 1], dt = clock[start + i] - a
                        // Measure how far the encoded chord runs ahead of the actual
                        // easing. Split the correction between the bordering poses
                        // without moving the prepared entry or terminal support.
                        for sample in 1..<256 {
                            let u = Double(sample) / 256
                            let t = a + dt * u
                            let actual = Double(Float(RecitalKeyMotion.easedTravel((t - clock[start]) / elapsed)))
                            let ahead = (1 - u) * phase[i - 1] + u * phase[i] - (actual - depth[0]) / travel
                            if i == offsets.lowerBound {
                                excess[i] = max(excess[i], ahead / u)
                            } else if i == offsets.upperBound {
                                excess[i - 1] = max(excess[i - 1], ahead / (1 - u))
                            } else {
                                excess[i - 1] = max(excess[i - 1], ahead)
                                excess[i] = max(excess[i], ahead)
                            }
                        }
                    }
                    guard excess.contains(where: { $0 > 0 }) else { return nil }
                    phase = zip(phase, excess).map { $0 - $1 / 2 }
                }
                guard zip(phase, phase.dropFirst()).allSatisfy({ $0 <= $1 }) else { return nil }
                var poses = [first]
                for i in offsets {
                    try checkBudget()
                    var next = last
                    if i < offsets.upperBound {
                        next.x = first.x + (last.x - first.x) * phase[i]
                        next.refreshArm(hand)
                    }
                    guard canConnect(hand, poses.last!, next, clock[start + i] - clock[start + i - 1])
                    else { return nil }
                    poses.append(next)
                }
                guard segment.outgoing != .zero || zip(poses, segment.poses).contains(where: { $0.x != $1.x })
                else { return nil }
                return .init(poses: poses, outgoing: .zero, approach: segment.approach,
                             supportLoss: supportLoss(along: poses))
            }

            func carryingPressure(from initial: State, incoming: Vars, clearanceShare: Double,
                                  update: inout PalmUpdate, checkBudget: () throws -> Void) throws -> HandSegment? {
                guard let finger = pressureFinger, var candidate = try carriedPressure(
                    hand, plan, finger: finger, from: start, to: end, initial: initial, incoming: incoming,
                    clearanceShare: clearanceShare, update: &update, checkBudget: checkBudget
                ) else { return nil }
                candidate.supportLoss = supportLoss(along: candidate.poses)
                return candidate
            }

            func formLoss(_ segment: HandSegment, at offset: Int) -> Double {
                handFormLoss(hand, segment.poses[offset], plan[start + offset])
            }

            private func supportLoss(along span: [State]) -> SupportLoss {
                offsets.reduce(into: SupportLoss()) { total, i in
                    let t = start + i
                    total.accumulate(requiredSupportLoss(hand, plan[t], span[i]),
                                     over: clock[t] - clock[t - 1])
                }
            }
        }
    }
}

extension RecitalEventMotion {
    private static func bendAngles(_ x: Vars, _ first: Int) -> V {
        V(x[first], x[first + 2], x[first + 3])
    }

    private struct ReachFeedback {
        let target: Target
        let pad: V
        let displacement: V
        // Normalized beside the actual cap width: small visual misses don't
        // order the shoulder to reposition for every passing note.
        let effort: Double
    }

    private static func reachFeedback(_ h: Hand, _ g: Goal, _ pose: State,
                                      includePreparation: Bool = true) -> [ReachFeedback] {
        var held = Set<Int>()
        let steering = g.targets.compactMap { target -> Target? in
            guard let target, includePreparation ? target.followsKey : target.bearsKey else { return nil }
            held.insert(target.event.finger)
            return target
        } + (includePreparation ? g.upcoming.filter {
            !held.contains($0.event.finger) && $0.phase < approachHorizon
        } : [])
        return steering.compactMap { target in
            let f = target.event.finger - 1
            let pad = pose.forward(h,f).samples(h.digits[f], target.normal).hit
            let rel = target.turn.inverse.act(pad - target.cap.origin)
            guard let e = try? target.bearingError(at: pad) else { return nil }
            let pressing = target.followsKey
            let anticipation = pressing ? 1 : 1 - smooth(target.phase / approachHorizon)
            let clearance = pressing ? 0.0025 : (0.005 + 0.013 * (1 - anticipation))
            let rise = e.rise + clearance
            let sideSlack = target.key.width * (pressing ? 0.16 : 0.28)
            let eSide = max(0, e.edge - sideSlack)
            let ySlack = target.key.width * 0.22
            let eUp = rise - clamp(rise, -ySlack, ySlack)
            let request = e.inward * eSide + e.normal * eUp
            // A held digit may be quite comfortable already; its constraint
            // must still oppose a correction demanded by a different finger.
            let direction = pressing ? V.zero : (target.center - pad)
            let lead = pressing ? V.zero : V(
                (direction.x - clamp(direction.x, -target.key.width, target.key.width)) * 0.3,
                0,
                (direction.z - clamp(direction.z, -target.key.width, target.key.width)) * 0.3)
            let limit = max(target.key.width, 0.001)
            let aim = (request + lead) * anticipation
            guard allFinite(rel), allFinite(aim) else { return nil }
            return .init(target: target, pad: pad, displacement: aim,
                         effort: simd_length(aim) / limit)
        }
    }

    private static func allFinite(_ x: V) -> Bool { x.x.isFinite && x.y.isFinite && x.z.isFinite }

    private static let comfortableReach = 0.10

    struct SupportLoss {
        var established = 0.0
        var total = 0.0

        mutating func accumulate(_ loss: Self, over seconds: Double = 1) {
            established += loss.established * seconds
            total += loss.total * seconds
        }
    }

    static func requiredSupportLoss(_ hand: Hand, _ goal: Goal, _ pose: State) -> SupportLoss {
        reachFeedback(hand, goal, pose, includePreparation: false).reduce(into: SupportLoss()) { loss, contact in
            let miss = max(0, contact.effort - comfortableReach)
            let penalty = miss * miss
            loss.total += penalty
            if goal.contestedBearing && contact.target.event.strike < goal.t { loss.established += penalty }
        }
    }

    /// A loose key request belongs to the character controller. Give the
    /// digit first use of its joints; only residual that needs shared
    /// support orders a new palm/arm target. Old holding digits remain
    /// involved when the arriving digit wants to borrow the arm.
    static func coordinatedSupport(_ h: Hand, _ g: Goal, _ palm: State,
                                   _ update: inout PalmUpdate) throws -> State {
        guard !g.sharedSupportTargets.isEmpty else { return palm }
        var ref = palm
        // Keep the current articulation of a bearing finger as the
        // starting point; use the relaxed form only for unoccupied digits.
        for f in 0..<5 where g.targets[f]?.followsKey != true {
            let j = 7 + 4*f
            for i in j..<(j+4) { ref.x[i] = g.seed.x[i] }
        }
        func playingSupport(_ candidate: State) throws -> State {
            try fingerPose(h, g, candidate, ref, steps: 4, recoverPassiveForm: false)
        }
        var state = try playingSupport(ref)
        let reference = palm.x
        var measures = reachFeedback(h, g, state)
        if measures.allSatisfy({ $0.effort < comfortableReach }) { return palm }
        // A future finger does not own any current key. Compare continuing
        // support on the same cap before lending the shared arm to it.
        let old = Dictionary(uniqueKeysWithValues: measures.compactMap { role in
            role.target.duty == .hold ? (role.target.event.id, role.effort) : nil
        })
        func score(_ es: [ReachFeedback], _ s: State) -> Double {
            let roles = es.reduce(0.0) { sum, e in
                let w = e.target.duty == .hold ? 1.45 : (e.target.followsKey ? 1 : 0.50)
                return sum + w * (sqrt(1 + e.effort * e.effort) - 1)
            }
            let center = simd_length(s.p - palm.p) / max(0.018, h.l2 * 0.070)
            return roles + 0.17 * center * center + 0.45 * handFormLoss(h, s, g)
        }
        var best = score(measures, state)
        // Only these two outer iterations may reconsider the support
        // endpoint. Existing C1 planning then moves to it, one tangent.
        for _ in 0..<2 {
            if measures.allSatisfy({ $0.effort < comfortableReach }) { break }
            update.reset(reference - state.x)
            let arm = ArmFrame(h,state.x)
            for measure in measures {
                let target = measure.target
                let axes = [keyAxis,-down,V(0,0,1)]
                let size = max(0.012,target.key.width)
                let isOld = target.duty == .hold
                for axis in axes {
                    let row = arm.jacobian(h,measure.pad,axis)
                    let sigma = size * (isOld ? 0.53 : (target.followsKey ? 0.75 : 1.35))
                    update.add(row, simd_dot(measure.displacement,axis), sigma)
                }
            }
            let across = h.digits[4].pivots[0] - h.digits[1].pivots[0]
            let along = h.digits[2].pivots[0] - h.wrist
            for line in [across,along] {
                let up = -down, edge = arm.qH.act(line)
                let row = arm.jacobian(h,arm.wrist+edge,up)-arm.jacobian(h,arm.wrist,up)
                let keep = simd_dot(palm.q.act(line)-edge,up)
                update.add(row,keep,0.013+0.030*g.carry)
            }
            let change = update.step(h,state)
            var proposed = state
            for j in 0..<7 { proposed.x[j] += change[j] * 0.75 }
            proposed.limitArm(h)
            let after = try playingSupport(proposed)
            let newMeasures = reachFeedback(h,g,after)
            guard newMeasures.count == measures.count,
                  newMeasures.allSatisfy({ role in
                      guard let original = old[role.target.event.id] else { return true }
                      return role.effort <= max(comfortableReach, original)
                  }) else { break }
            let cost = score(newMeasures, after)
            guard cost < best else { break }
            state = after
            measures = newMeasures
            best = cost
        }
        var next = palm
        for j in 0..<7 { next.x[j] = state.x[j] }
        next.refreshArm(h)
        return next
    }

    private static func handFormLoss(_ hand: Hand, _ state: State, _ goal: Goal) -> Double {
        let palm = hand.form.orientationLoss(state.q, goal)
        return (1..<5).reduce(palm) { subtotal, finger in
            let j = 7 + finger * 4
            let arc = FingerArc(reference: bendAngles(goal.seed.x, j))
            return subtotal + arc.loss(bendAngles(state.x, j))
        }
    }

    private enum PalmChoice: Equatable {
        case prepareTurn
        case stay, lead, nearSide, followKeyTravel, continueTravel, shareSupport, respondToReach
    }

    struct PalmRegion {
        var low: V
        var high: V

        init(low: V, high: V) {
            self.low = low
            self.high = high
        }

        init(points: [V]) {
            low = points.reduce(V(repeating: .infinity), simd_min)
            high = points.reduce(V(repeating: -.infinity), simd_max)
        }

        func overlap(_ other: PalmRegion) -> PalmRegion? {
            let a = simd_max(low, other.low), b = simd_min(high, other.high)
            guard (0..<3).allSatisfy({ a[$0] <= b[$0] }) else { return nil }
            return .init(low: a, high: b)
        }

        func project(_ p: V) -> V { simd_min(high, simd_max(low, p)) }
    }

    /// A proposed palm range considers the real key cap and the position
    /// of the pad in the current palm frame, not the uncurled bind pose.
    /// The range encloses a few natural bend/spread templates; it's a
    /// search guide, never proof that the hand fits or the score cannot.
    static func palmRegion(_ hand: Hand, _ goal: Goal, at palm: State) -> PalmRegion? {
        palmRegion(hand, shape: goal.seed, targets: goal.targets.compactMap { $0?.bearsKey == true ? $0 : nil }, at: palm)
    }

    private static func palmRegion(_ hand: Hand, shape seed: State, targets: [Target], at palm: State) -> PalmRegion? {
        var combined: PalmRegion?
        for target in targets {
            let f = target.event.finger - 1
            let j = 7 + 4 * f
            let digit = hand.digits[f]
            let skin = PalmRegion(points: target.cap.outline.map { target.cap.origin + target.turn.act($0) })
            var offsets = [V]()
            for scale in [0.55, 1.0, 1.15] {
                for spread in [hand.lower[j + 1] / 2, seed.x[j + 1], hand.upper[j + 1] / 2] {
                    var shape = palm
                    for bend in [j,j + 2,j + 3] {
                        shape.x[bend] = clamp(seed.x[bend] * scale, hand.lower[bend], hand.upper[bend])
                    }
                    shape.x[j + 1] = clamp(spread, hand.lower[j + 1], hand.upper[j + 1])
                    let hit = shape.forward(hand, f).samples(digit, target.normal).hit
                    offsets.append(hit - palm.p)
                }
            }
            let reach = PalmRegion(points: offsets)
            let range = PalmRegion(low: skin.low - reach.high, high: skin.high - reach.low)
            if let previous = combined {
                guard let common = previous.overlap(range) else { return nil }
                combined = common
            } else {
                combined = range
            }
        }
        return combined
    }

    struct SupportedHandoff {
        let bearing: V
        let turn: Q

        func carry(_ point: V) -> V { bearing + turn.act(point - bearing) }
    }

    /// Keep the incoming stroke distinct from the earlier bearing stroke
    /// through the actual key's descent. At the old release boundary the
    /// previous support still guides the approach, but owns no new contact.
    static func handoffDuties(_ goal: Goal, from start: Double) -> (held: Target, incoming: Target)? {
        let precise = goal.targets.compactMap { $0 }
        let arriving = goal.sharedSupportTargets.filter {
            start < $0.event.start || $0.event.handDuty(at: start) == .press
        }
        for next in arriving.sorted(by: { $0.event.start < $1.event.start }) {
            guard arriving.filter({ $0.event.start == next.event.start }).count == 1 else { continue }
            let anchors = precise.filter {
                $0.event.finger != next.event.finger && $0.event.start < next.event.start &&
                $0.event.handDuty(at: start).requiresContact && goal.t <= $0.event.release
            }
            if anchors.count == 1, let held = anchors.first { return (held, next) }
        }
        return nil
    }

    /// Propose a small movement of the *whole* hand around a finger
    /// that is still bearing. This is only a palm guide: both actual
    /// contacts and the path between them must pass the native review.
    static func supportedHandoff(_ hand: Hand, _ goal: Goal, from source: State, at start: Double) throws
    -> SupportedHandoff? {
        guard let (held, next) = handoffDuties(goal, from: start) else { return nil }

        func pad(_ target: Target) -> V {
            let digit = target.event.finger - 1
            return source.forward(hand, digit).samples(hand.digits[digit], target.normal).hit
        }
        func finiteSite(_ target: Target, near point: V, favorInterior: Bool) throws -> V {
            let local = target.turn.inverse.act(point - target.cap.origin)
            let cap = target.cap.surface
            if let surface = try cap.verticalContact(at: local) {
                return target.cap.origin + target.turn.act(surface.point)
            }
            let side = try cap.projectedMargin(at: local)
            // Keep the approaching pad near its current key depth. Only
            // move in from the actual outline, not to a nominal centerline.
            let aim = side.closestBoundaryPoint + side.gradient * (favorInterior ? target.key.width / 8 : 0)
            let site = try cap.verticalContact(at: aim)?.point ?? cap.closestContact(to: local).point
            return target.cap.origin + target.turn.act(site)
        }
        let bearing = try finiteSite(held, near: pad(held), favorInterior: false)
        let arriving = pad(next)
        let target = try finiteSite(next, near: arriving, favorInterior: true)
        let before = arriving - bearing, after = target - bearing
        let axis = simd_cross(before, after)
        let norm = simd_length(axis)
        guard norm > 1e-10 else { return nil }
        let angle = atan2(norm, simd_dot(before, after))
        let lead = 1 - smooth(max(0, next.event.start - goal.t) / approachHorizon)
        let room = min(hand.upper[5] - hand.lower[5], hand.upper[6] - hand.lower[6]) / 2
        let turn = min(room, angle * lead)
        guard turn > 1e-6 else { return nil }
        return .init(bearing: bearing, turn: Q(angle: turn, axis: axis / norm))
    }

    /// Propose the hand's next world-space support. A finger's residual
    /// can suggest a different endpoint but cannot move an admitted path.
    private static func palmPose(_ h: Hand, _ goal: Goal, _ start: State, at time: Double, _ choice: PalmChoice,
                                 _ update: inout PalmUpdate) throws -> State {
        guard choice != .stay, choice != .continueTravel else { return start }
        var target = goal.nominal
        if choice == .nearSide, let span = goal.bearingInterval {
            target.x = clamp(start.p.x, span.lowerBound, span.upperBound)
        }
        // This is an alternative whole-arm path, chosen before any finger
        // is solved. Its small down/up motion follows the real key stroke.
        if choice == .followKeyTravel { target.y -= goal.keyTravel }
        let approach = choice == .shareSupport ? try supportedHandoff(h, goal, from: start, at: time) : nil
        if let approach {
            target = approach.carry(start.p)
        } else if let support = palmRegion(h, goal, at: start) {
            target = support.project(target)
        }
        let direction = approach.map { $0.turn.act(start.q.act(h.form.forward)) }
        let axes = [keyAxis, -down, V(0, 0, 1)]
        var state = start
        for _ in 0..<9 {
            update.reset(start.x - state.x)
            let arm = ArmFrame(h, state.x)
            for axis in axes {
                update.add(arm.jacobian(h, arm.wrist, axis), simd_dot(target - arm.wrist, axis), 0.037)
            }
            h.form.present(h, arm, goal, direction, &update)
            let step = update.step(h, state)
            for j in 0..<7 { state.x[j] += step[j] * 0.80 }
            state.limitArm(h)
            if (0..<7).allSatisfy({ abs(step[$0]) < 0.00005 }) { break }
        }
        return state
    }

    /// A single prepared stroke can carry its existing hand form along the
    /// moving key, without asking unoccupied fingers to search for a new pose.
    /// Only a complete, unopposed descent can use this guide.
    private static func isolatedPressure(_ plan: [Goal], from start: Int, to end: Int) -> Int? {
        let support = plan[start].supportTargets
        guard support.count == 1, let first = support.first, first.duty == .press,
              first.event.start == plan[start].t, first.event.strike == plan[end].t else { return nil }
        let event = first.event
        let finger = event.finger - 1
        return (start...end).allSatisfy { i in
            plan[i].targets[finger]?.event.id == event.id &&
                plan[i].targets[finger]?.duty == (i == end ? .hold : .press) &&
                plan[i].targets.enumerated().allSatisfy { j, target in
                    j == finger || target == nil || (target?.duty == .free && target?.followsRearm == false)
                }
        } ? finger : nil
    }

    private static func carriedPressure(
        _ hand: Hand, _ plan: [Goal], finger: Int, from start: Int, to end: Int,
        initial: State, incoming: Vars, clearanceShare: Double, update: inout PalmUpdate,
        checkBudget: () throws -> Void
    ) throws -> HandSegment? {
        let first = plan[start].targets[finger]!
        let pad = initial.forward(hand, finger).samples(hand.digits[finger], first.normal).hit
        let site = first.turn.inverse.act(pad - first.cap.origin)
        var clearance = 0.0
        if clearanceShare > 0 {
            guard let firstContact = try first.cap.surface.verticalContact(at: site) else { return nil }
            let room = Generation.Measurement.contactLimit - max(0, firstContact.signedVerticalGapMeters)
            guard room > 0 else { return nil }
            clearance = room * clearanceShare
        }
        let axes = [keyAxis, -down, V(0, 0, 1)]
        let span = plan[end].t - plan[start].t
        var poses = [initial]
        for i in (start + 1)...end {
            try checkBudget()
            let target = plan[i].targets[finger]!
            let time = plan[i].t - plan[start].t
            let u = time / span
            // Inherit the previous momentum at first contact; it fades as
            // the key bottoms out instead of resetting at the phase seam.
            var guide = initial
            for j in 0..<7 { guide.x[j] += incoming[j] * time * (1 - u) * (1 - u) }
            guide.limitArm(hand)
            let wrist = guide.p + target.cap.origin + target.turn.act(site) - pad
                + target.normal * (clearance * smooth(u))
            var state = guide
            for _ in 0..<24 {
                update.reset(guide.x - state.x)
                let arm = ArmFrame(hand, state.x)
                for axis in axes {
                    update.add(arm.jacobian(hand, arm.wrist, axis), simd_dot(wrist - arm.wrist, axis), 0.00035)
                }
                for direction in [hand.form.forward, hand.form.normal] {
                    let point = arm.qH.act(direction) * hand.form.palmLength
                    let desired = guide.q.act(direction) * hand.form.palmLength
                    for axis in axes {
                        let row = arm.jacobian(hand, arm.wrist + point, axis) - arm.jacobian(hand, arm.wrist, axis)
                        update.add(row, simd_dot(desired - point, axis), 0.00035)
                    }
                }
                let step = update.step(hand, state)
                for j in 0..<7 { state.x[j] += step[j] * 0.8 }
                state.limitArm(hand)
                if (0..<7).allSatisfy({ abs(step[$0]) < 0.000005 }) { break }
            }
            guard canConnect(hand, poses.last!, state, plan[i].t - plan[i - 1].t) else { return nil }
            poses.append(state)
        }
        // The reference has the key's zero terminal velocity; sampled
        // motion still has to pass the same native edge checks.
        return .init(poses: poses, outgoing: .zero)
    }

    // One tangent belongs to both segments at the join. A change of
    // pressure phase does not restart the momentum of the whole arm.
    struct PalmSegment {
        let first, last, incoming, outgoing: Vars
        let seconds: Double

        func pose(at u: Double) -> Vars {
            // De Casteljau evaluation in the same Bézier form as the domain
            // proof. Every interpolation stays between its represented endpoints.
            let one = first + incoming * (seconds / 3)
            let two = last - outgoing * (seconds / 3)
            func between(_ a: Vars, _ b: Vars) -> Vars {
                var x = a + (b - a) * u
                for j in 0..<7 { x[j] = clamp(x[j], min(a[j], b[j]), max(a[j], b[j])) }
                return x
            }
            let a = between(first, one), b = between(one, two), c = between(two, last)
            return between(between(a, b), between(b, c))
        }

        func prefix(over elapsed: Double) -> PalmSegment {
            let u = elapsed / seconds, v = 1 - u
            let betweenHandles = (last - first) * (3 / seconds) - incoming - outgoing
            let derivative = incoming * (v * v) + betweenHandles * (2 * v * u) + outgoing * (u * u)
            return .init(first: first, last: pose(at: u), incoming: incoming,
                         outgoing: derivative, seconds: elapsed)
        }

        private struct ControlInterval {
            let low, high: Double
            init(_ point: Double) { self.init(point, point) }
            init(_ low: Double, _ high: Double) { self.low = low; self.high = high }

            func midpoint(with other: Self) -> Self {
                if low == high, other.low == other.high, low == other.low { return self }
                // Enclose the real midpoint even at floating-point boundaries.
                let l = ((low / 2).nextDown + (other.low / 2).nextDown).nextDown
                let h = ((high / 2).nextUp + (other.high / 2).nextUp).nextUp
                return .init(l, h)
            }

            func fits(_ lower: Double, _ upper: Double) -> Bool { lower <= low && high <= upper }
            func outside(_ lower: Double, _ upper: Double) -> Bool { high < lower || upper < low }
        }

        /// Certify the whole scalar curve, including when a control point lies
        /// outside calibration. An inconclusive subdivision stays rejected.
        static func certifiesCalibration(_ points: [Double], lower: Double, upper: Double) -> Bool {
            guard points.count == 4, lower.isFinite, upper.isFinite, lower <= upper,
                  points.allSatisfy(\.isFinite) else { return false }
            func prove(_ a: ControlInterval, _ b: ControlInterval, _ c: ControlInterval,
                       _ d: ControlInterval, _ remaining: Int) -> Bool {
                if a.fits(lower, upper), b.fits(lower, upper), c.fits(lower, upper), d.fits(lower, upper) {
                    return true
                }
                if a.outside(lower, upper) || d.outside(lower, upper) || remaining == 0 { return false }
                let ab = a.midpoint(with: b), bc = b.midpoint(with: c), cd = c.midpoint(with: d)
                let left = ab.midpoint(with: bc), right = bc.midpoint(with: cd)
                let mid = left.midpoint(with: right)
                return prove(a, ab, left, mid, remaining - 1) && prove(mid, right, cd, d, remaining - 1)
            }
            return prove(.init(points[0]), .init(points[1]), .init(points[2]), .init(points[3]), 16)
        }

        static func coasting(first: Vars, velocity: Vars, over seconds: Double, following: Double = 0,
                             lower: Vars, upper: Vars) -> PalmSegment? {
            let last = first + velocity * seconds
            let nextHandle = last + velocity * (following / 3)
            guard [last, nextHandle].allSatisfy({ state in
                (0..<7).allSatisfy { lower[$0] <= state[$0] && state[$0] <= upper[$0] }
            }) else { return nil }
            return .init(first: first, last: last, incoming: velocity, outgoing: velocity, seconds: seconds)
        }

        static func tangent(chord: Double, next: Double) -> Double {
            guard chord != 0, next != 0, chord.sign == next.sign else { return 0 }
            return 2 / (1 / chord + 1 / next)
        }
    }

    struct HandSegment {
        let poses: [State]
        let outgoing: Vars
        var approach: Double = 0
        var supportLoss = SupportLoss()
        var supportOnlyFallback = false
    }

    private static func directionOfTravel(_ hand: Hand, _ state: State, _ rate: Vars) -> V {
        let arm = ArmFrame(hand, state.x)
        func along(_ axis: V) -> Double {
            let row = arm.jacobian(hand, arm.wrist, axis)
            return (0..<7).reduce(0) { $0 + row[$1] * rate[$1] }
        }
        return .init(along(keyAxis), along(-down), along(V(0, 0, 1)))
    }

    static func turnTowardAttack(_ hand: Hand, from start: State, incoming: Vars,
                                ordinary: State, target: State, seconds: Double, elapsed: Double,
                                keyWidth: Double) -> PalmSegment? {
        let delta = target.p - start.p
        let horizontal = V(delta.x, 0, delta.z)
        let distance = simd_length(horizontal)
        // A reachable near key is a job for the finger, not an excuse
        // to pull the arm into a new direction.
        guard distance > keyWidth, elapsed > 0, elapsed <= seconds else { return nil }
        let heading = horizontal / distance
        let inherited = directionOfTravel(hand, start, incoming)
        let ordinaryTravel = simd_dot(ordinary.p - start.p, heading)
        guard simd_dot(inherited, heading) < 0 || ordinaryTravel < 0 else { return nil }
        let travel = armTimeMargin * armCost(hand, start.x, target.x)
        let coasting = State(x: start.x + incoming * elapsed)
        let toTurn = armTimeMargin * armCost(hand, start.x, coasting.x)
        // Position-only lead assumes the arm can reverse instantaneously.
        // Start earlier only by the measured travel and inherited motion.
        guard seconds <= approachHorizon + travel + toTurn else { return nil }

        let arriving = connectedPalm(hand, from: start, toward: target, over: seconds)
        var last = start.x
        for j in 0..<7 { last[j] = arriving.x[j] }
        return PalmSegment(first: start.x, last: last, incoming: incoming,
                           outgoing: .zero, seconds: seconds).prefix(over: elapsed)
    }

    /// Fit one continuous arm curve before the local digits. Reducing the
    /// endpoint and exit tangent never changes the incoming pose or tangent.
    /// Review the actual musical subedges, not the average over a segment.
    static func fitPalmCurve(
        _ h: Hand, _ wanted: PalmSegment, _ initial: State, clock: [Double], start: Int, end: Int,
        following: Double, checkBudget: () throws -> Void
    ) throws -> (poses: [State], outgoing: Vars)? {
        // The outgoing tangent is part of the next input. A finite last
        // chord does not bound it; reserve one coasting edge on the real
        // following clock, not a fabricated uniform tick or a later reset.
        func reachableExit(_ requested: PalmSegment) -> PalmSegment {
            guard end+1 < clock.count else { return requested }
            let nextTick = clock[end+1]-clock[end]
            let anchor = State(x: requested.last)
            func fits(_ velocity: Vars) -> Bool {
                let point = anchor.x + velocity*nextTick
                return (0..<7).allSatisfy{ h.lower[$0] <= point[$0] && point[$0] <= h.upper[$0] } &&
                    canConnect(h,anchor,State(x:point),nextTick)
            }
            if fits(requested.outgoing) { return requested }
            var low = 0.0, high = 1.0
            for _ in 0..<13 {
                let part = (low+high)/2
                if fits(requested.outgoing*part) { low = part } else { high = part }
            }
            return .init(first: requested.first,last: requested.last,incoming: requested.incoming,
                         outgoing:requested.outgoing*low,seconds:requested.seconds)
        }
        func evaluate(_ requested: PalmSegment) throws -> (poses: [State], outgoing: Vars)? {
            let curve = reachableExit(requested)
            try checkBudget()
            let nextControl = curve.last + curve.outgoing * (following / 3)
            let controls = [curve.first, curve.first + curve.incoming * (curve.seconds / 3),
                            curve.last - curve.outgoing * (curve.seconds / 3), curve.last]
            guard (0..<7).allSatisfy({ j in
                h.lower[j] <= nextControl[j] && nextControl[j] <= h.upper[j] &&
                    PalmSegment.certifiesCalibration(controls.map { $0[j] },
                                                     lower: h.lower[j], upper: h.upper[j])
            }) else { return nil }
            var previous = initial
            var poses = [initial]
            for i in (start+1)...end {
                var state = initial
                let y = curve.pose(at: (clock[i]-clock[start]) / curve.seconds)
                for j in 0..<7 { state.x[j] = y[j] }
                let dt = clock[i]-clock[i-1]
                guard (0..<7).allSatisfy({ h.lower[$0] <= state.x[$0] && state.x[$0] <= h.upper[$0] }),
                      canConnect(h, previous, state, dt) else { return nil }
                state.refreshArm(h)
                poses.append(state)
                previous = state
            }
            return (poses, curve.outgoing)
        }
        if let exact = try evaluate(wanted) { return exact }
        let settled = wanted.first + wanted.incoming * (wanted.seconds * 0.5)
        let braking = PalmSegment(first: wanted.first, last: settled, incoming: wanted.incoming,
                                  outgoing: .zero, seconds: wanted.seconds)
        guard var best = try evaluate(braking) else { return nil }
        // Search a connected family from the verified brake to the desired
        // reach. Use each measured candidate as-is; no sample rescheduling,
        // reuse of an old pose, or after-the-fact clamping of selected knots.
        var lo = 0.0, hi = 1.0
        for _ in 0..<9 {
            let fraction = (lo + hi) / 2
            let trial = PalmSegment(first: wanted.first, last: settled + (wanted.last - settled) * fraction,
                                    incoming: wanted.incoming, outgoing: wanted.outgoing * fraction,
                                    seconds: wanted.seconds)
            if let tested = try evaluate(trial) { best = tested; lo = fraction }
            else { hi = fraction }
        }
        return best
    }

    private static func connectedPalm(_ h: Hand, from a: State, toward b: State, over elapsed: Double) -> State {
        if canConnect(h, a, b, elapsed) { return b }
        var reachable = a
        var lower = 0.0, upper = 1.0
        for _ in 0..<16 {
            let fraction = (lower + upper) / 2
            var candidate = State(x: a.x + (b.x - a.x) * fraction)
            candidate.refreshArm(h)
            if canConnect(h, a, candidate, elapsed) {
                reachable = candidate
                lower = fraction
            } else {
                upper = fraction
            }
        }
        return reachable
    }
}
