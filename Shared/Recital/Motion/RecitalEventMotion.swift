import Foundation
import PianoPerformance
import RecitalAssets
import ScorePerformance
import simd

/// Builds candidate joint angles, never accepted poses. Only the production rigid
/// chain, native skin and posed-key measurements may certify or publish a frame.
enum RecitalEventMotion {
    static let approachHorizon = 0.185
    static let releaseHorizon = 0.48
    typealias Generation = RecitalNativeMotionGeneration
    typealias Event = Generation.Event

    struct Sample: Sendable {
        let time: Double
        let values: [Double]
    }

    struct Key {
        let x, width, front, top, maxAngle: Double
        let black: Bool
        let pivot: V
        init(_ source: PianoGeometry.Key) {
            x = Double(source.x)
            width = Double(source.width)
            front = Double(source.front)
            top = Double(source.top)
            maxAngle = Double(source.maxAngle)
            black = source.black
            pivot = V(source.pivot.map(Double.init))
        }

        func restingContact(finger: Int) -> V {
            let z = black ? front - 0.012 : front - [0.010, 0.026, 0.029, 0.027, 0.021][finger - 1]
            return V(x, top, z)
        }
    }

    static let strokeDivisions = 8

    // Resolve the key stroke before dividing the spaces between musical boundaries.
    // Preserve real times even when ULP-sized intervals collapse internal fractions.
    static func times(_ events: [Event], within window: ClosedRange<Double>) throws -> [Double] {
        var marks = Set([window.lowerBound, window.upperBound])
        func include(_ t: Double) { if window.contains(t) { marks.insert(t) } }
        for e in events where e.end >= window.lowerBound && e.start <= window.upperBound {
            for (start, end) in [(e.start, e.strike), (e.release, e.end)] {
                include(start)
                include(end)
                for n in 1..<strokeDivisions {
                    include(start + (end - start) * (Double(n) / Double(strokeDivisions)))
                }
            }
            for dt in [0.065, 0.140] {
                include(e.start - dt)
                include(e.end + dt)
            }
            guard marks.count <= 30_000 else { throw Generation.Failure.input("Frame budget") }
        }
        return try Generation.Engine.subdivide(marks, maximumInterval: 0.10)
    }

    // A schedule with an exact same-key rearm still has two mechanical strokes.
    // The usual native interpolation, cap and surface reviews certify them separately.
    static func validateFingerTransfers(_ events: [Event]) throws {
        var previous = [(midi: Int, end: Double)?](repeating: nil, count: 10)
        for event in events {
            let slot = (event.hand == .left ? 0 : 5) + event.finger - 1
            if let old = previous[slot], !PianoMechanicalGate.permitsFingerTransfer(
                from: old.midi, at: old.end, to: event.midi, at: event.start
            ) {
                let reason = old.end > event.start ? "Overlapping mechanical gates" :
                    "No time for a different-key finger transfer"
                throw Generation.Failure.input("\(reason) at \(event.id)")
            }
            previous[slot] = (event.midi, event.end)
        }
    }

    enum EdgeRejection: String, Equatable {
        case rate, incomingPose, outgoingPose, encodedMidpoint
    }

    typealias SegmentEvidence = (_ before: Sample, _ after: Sample) throws -> EdgeRejection?

    struct GestureScore {
        let clock: [Double]
        let goals: [[Goal]]
        let repeating: [[ClosedRange<Double>]]
    }

    static func gestureScore(
        _ hands: [Hand], request: Generation.Request, geometry: PianoGeometry,
        keyboard: RecitalPianoContactSurface, duration: Double,
        spreadIDs: Set<String> = [], spread: Double = 0.05, checkBudget: () throws -> Void
    ) throws -> GestureScore {
        guard hands.count == 2, hands[0].left, !hands[1].left,
              duration.isFinite, duration >= request.window.upperBound, !request.events.isEmpty,
              request.events.allSatisfy({ $0.end <= duration }) else {
            throw Generation.Failure.input("Invalid event motion source")
        }
        try geometry.validate()
        let keys = geometry.keys.map(Key.init)
        let caps = try keyboard.keys.map(ContactCap.init)
        try validateFingerTransfers(request.events)
        // Restrict only the returned range. The surrounding music still
        // determines how both hands reach and leave the requested passage.
        let clock = try times(request.events, within: 0...duration)
        let depths = clock.map { request.pianoMotion.keyDepths(at: $0) }
        let decks = try PassiveKeyDeck.frames(keyboard, depths: depths, checkBudget: checkBudget)
        let retaps = sharedRearms(request.events)
        let goals = try hands.map { hand in
            let guide = try HandBearing(hand: hand, keys: keys, events: request.events)
                .route(through: clock, checkBudget: checkBudget)
            return Self.goals(hand, keys, caps, request.events, clock, depths, spreadIDs, spread,
                              retaps: retaps, bearing: guide, decks: decks)
        }
        let byID = Dictionary(uniqueKeysWithValues: request.events.map { ($0.id, $0) })
        let repeating = hands.map { hand in
            request.events.compactMap { event -> ClosedRange<Double>? in
                guard (event.hand == .left) == hand.left, let nextID = retaps[event.id], let next = byID[nextID],
                      event.end < next.start else { return nil }
                return event.end...next.start
            }
        }
        return .init(clock: clock, goals: goals, repeating: repeating)
    }

    static func candidate(
        _ hands: [Hand], request: Generation.Request, geometry: PianoGeometry,
        keyboard: RecitalPianoContactSurface, duration: Double,
        spreadIDs: Set<String> = [], spread: Double = 0.05,
        evidence: SegmentEvidence, checkBudget: () throws -> Void
    ) throws -> [Sample] {
        let score = try gestureScore(hands, request: request, geometry: geometry, keyboard: keyboard,
                                     duration: duration, spreadIDs: spreadIDs, spread: spread, checkBudget: checkBudget)
        let path = try author(hands, score.goals, score.clock, repeating: score.repeating,
                              evidence: evidence, checkBudget: checkBudget)
        return path.filter { request.window.contains($0.time) }
    }

    struct HandBearing {
        typealias Interval = ClosedRange<Double>
        struct Sample {
            let bearing: V
            let effort: Double
            let activity: Double
            let carry: Double
            let arriving: String?
            let bearingInterval: Interval?
        }
        let notes: [Event]
        let keys: [Key]
        let rest: [V]
        let relaxed: V
        let naturalSpan: Double
        let xAllowance: [Double]
        let whiteTop: Double
        let frame: Double

        init(hand: Hand, keys: [Key], events: [Event]) {
            notes = events.filter { ($0.hand == .left) == hand.left }
            self.keys = keys
            rest = hand.digits.map { $0.restMark - hand.wrist }
            relaxed = hand.wrist + V(hand.left ? 0.046 : -0.046, 0.02, 0.068)
            naturalSpan = abs(hand.digits[1].pivots[0].x - hand.digits[4].pivots[0].x)
            xAllowance = hand.digits.enumerated().map { finger, digit in
                let ray = digit.restMark - digit.pivots[0]
                let joint = 8 + finger * 4
                let maximum = min(abs(hand.lower[joint]), abs(hand.upper[joint]))
                return max(0.004, abs(ray.z) * sin(maximum) * 0.67)
            }
            whiteTop = keys.filter { !$0.black }.map(\.top).max()!
            frame = (hand.l1 + hand.l2) * 0.21
        }

        // These are guide intervals, not proof of reachability. A large
        // simultaneous conflict stays visible to the native surface checker.
        private func center(_ e: Event) -> V {
            keys[e.midi - 21].restingContact(finger: e.finger) - rest[e.finger - 1]
        }
        private func range(_ e: Event) -> Interval {
            let point = center(e).x, half = xAllowance[e.finger - 1] + keys[e.midi - 21].width * 0.41
            return (point - half)...(point + half)
        }
        private func clip(_ value: Double, _ r: Interval) -> Double {
            min(r.upperBound, max(r.lowerBound, value))
        }
        private func phase(_ value: Double) -> Double {
            let q = clip(value, 0...1)
            return q * q * q * (10 + q * (6 * q - 15))
        }

        struct LateralKnot {
            let time: Double
            let nominal: Double
            let support: Interval?
            var nextSupport: Interval? = nil
            var preparation: Double = 0
        }

        private static func overlap(_ a: Interval, _ b: Interval) -> Interval? {
            let lo = max(a.lowerBound, b.lowerBound), hi = min(a.upperBound, b.upperBound)
            return lo <= hi ? lo...hi : nil
        }

        /// Whole-score support guide, not a certificate of native contact.
        /// Propagate the next usable region back on the same physical clock,
        /// then choose a single continuous route. An incompatible future
        /// region cannot erase the support owed at an earlier knot.
        static func lateralRoute(_ knots: [LateralKnot], startingAt initial: Double,
                                 speed: Double, checkBudget: () throws -> Void) throws -> [Double] {
            guard !knots.isEmpty else { return [] }
            var reserved = knots.map(\.support)
            for i in knots.indices.reversed().dropFirst() {
                if i.isMultiple(of: 32) { try checkBudget() }
                guard let ahead = reserved[i + 1] else { continue }
                let travel = speed * (knots[i + 1].time - knots[i].time)
                let entry = (ahead.lowerBound - travel)...(ahead.upperBound + travel)
                if let support = knots[i].support {
                    reserved[i] = overlap(support, entry) ?? support
                } else {
                    reserved[i] = entry
                }
            }

            func contained(_ x: Double, by interval: Interval) -> Double {
                min(interval.upperBound, max(interval.lowerBound, x))
            }
            var x = initial, time = knots[0].time
            return try knots.enumerated().map { i, knot in
                if i.isMultiple(of: 32) { try checkBudget() }
                let radius = speed * (knot.time - time)
                let travel = (x - radius)...(x + radius)
                let preferred: Double
                if let support = knot.support {
                    let stable = contained(x, by: support)
                    let toward = contained(stable, by: knot.nextSupport ?? support)
                    preferred = stable + (toward - stable) * knot.preparation
                } else {
                    preferred = knot.nominal
                }
                if let reservation = reserved[i] {
                    if let feasible = overlap(travel, reservation) {
                        x = contained(preferred, by: feasible)
                    } else {
                        x = contained(contained(x, by: reservation), by: travel)
                    }
                } else {
                    x = contained(preferred, by: travel)
                }
                time = knot.time
                return x
            }
        }

        func route(through times: [Double], checkBudget: () throws -> Void) throws -> [Sample] {
            var i = 0, active = [Event](), last: Event?, released: Event?
            let speed = max(frame / RecitalEventMotion.approachHorizon, 1.18)
            var z = relaxed.z, time = times.first ?? 0
            var knots = [LateralKnot](), output = [Sample]()
            knots.reserveCapacity(times.count)
            output.reserveCapacity(times.count)

            func intersection(_ events: [Event]) -> Interval? {
                guard let first = events.first else { return nil }
                var interval = range(first)
                for e in events.dropFirst() {
                    guard let common = Self.overlap(interval, range(e)) else { return nil }
                    interval = common
                }
                return interval
            }
            for (j, now) in times.enumerated() {
                if j.isMultiple(of: 32) { try checkBudget() }
                for e in active where e.release <= now && e.release > (released?.release ?? -.infinity) {
                    released = e
                }
                active.removeAll { $0.end < now }
                while i < notes.count && notes[i].start <= now {
                    let e = notes[i]
                    if e.end >= now { active.append(e) }
                    if e.release <= now && e.release > (released?.release ?? -.infinity) { released = e }
                    last = e
                    i += 1
                }
                let next = i < notes.count ? notes[i] : nil
                let pending = active.filter { $0.handDuty(at: now) == .press }
                let firstArrival = pending.map(\.strike).min()
                let entering = pending.filter { $0.strike == firstArrival }
                let bearing = active.filter { $0.handDuty(at: now) == .hold }
                // A genuine overlap is available from the start of key
                // travel. If it does not share a region, retain the old
                // support; the native author still has to solve both duties.
                let physical = bearing.isEmpty ? entering : bearing
                let corridor = intersection(bearing + pending) ?? intersection(physical)
                let nearest = active.isEmpty ? min(last.map { now - $0.end } ?? .infinity,
                    next.map { $0.start - now } ?? .infinity) : 0
                let activeLevel = 1 - phase(nearest / RecitalEventMotion.releaseHorizon)
                let cue = entering.first ?? next
                var target = physical.isEmpty ? relaxed :
                    physical.reduce(V.zero) { $0 + center($1) } / Double(physical.count)
                var carry = 0.0
                var arriving: String?
                if let source = bearing.last ?? released, let cue,
                   source.id != cue.id, source.strike < cue.strike,
                   Self.overlap(range(source), range(cue)) == nil {
                    let leave = min(source.release, cue.start)
                    let u = clip((now - leave) / (cue.strike - leave), 0...1)
                    carry = sin(.pi * u) * sin(.pi * u)
                    arriving = cue.id
                }
                var knot = LateralKnot(time: now, nominal: target.x, support: corridor)
                if let corridor, let cue {
                    let toward = range(cue)
                    let boundary = clip(center(cue).x, corridor)
                    knot.nextSupport = Self.overlap(corridor, toward) ?? (boundary...boundary)
                    knot.preparation = 1 - phase(max(0, cue.strike - now) / RecitalEventMotion.approachHorizon)
                } else if physical.isEmpty {
                    if let old = released, let next, old.release < next.strike {
                        let a = center(old), b = center(next)
                        let span = next.strike - old.release
                        let departure = max(old.release, next.strike - max(RecitalEventMotion.releaseHorizon, span * 0.5))
                        let v = phase((now - departure) / (next.strike - departure))
                        target = a + (b - a) * v
                    } else if let cue = next ?? last {
                        target = relaxed + (center(cue) - relaxed) * activeLevel
                    }
                    knot = .init(time: now, nominal: target.x, support: corridor)
                }
                let dz = (now - time) * speed
                z += clip((target.z - 0.013) - z, -dz...dz)
                let ordered = physical.map { keys[$0.midi - 21].x }.sorted()
                let aperture = ordered.count <= 1 ? 0 :
                    phase((ordered.last! - ordered.first!) / max(0.001, naturalSpan))
                let rise = carry * keys.first(where: \.black)!.width * 0.5
                output.append(.init(bearing: V(0, relaxed.y + (whiteTop + 0.074 - relaxed.y) * activeLevel + rise, z),
                                    effort: aperture, activity: activeLevel, carry: carry, arriving: arriving,
                                    bearingInterval: corridor))
                knots.append(knot)
                time = now
            }
            let lateral = try Self.lateralRoute(knots, startingAt: relaxed.x, speed: speed, checkBudget: checkBudget)
            return zip(output, lateral).map { sample, x in
                .init(bearing: V(x, sample.bearing.y, sample.bearing.z), effort: sample.effort,
                      activity: sample.activity, carry: sample.carry, arriving: sample.arriving,
                      bearingInterval: sample.bearingInterval)
            }
        }
    }

    // Extremes for the composition of local shortest-arc rotations. In
    // shoulder coordinates only the elbow's rotation of the wrist term
    // varies. Its second derivative bounds the error of the endpoint chord.
    static func wristRate(_ h: Hand, _ x: Vars, _ y: Vars, _ dt: Double) -> (lower: Double, upper: Double) {
        let a = ArmFrame(h, x), b = ArmFrame(h, y)
        func vector(_ q: Q) -> V {
            let n = simd_length(q.imag)
            guard n > 0 else { return .zero }
            return q.imag * ((q.real < 0 ? -2 : 2) * atan2(n, abs(q.real)) / n)
        }
        let arm = vector(b.qA * a.qA.inverse)
        let elbow = vector((b.qA.inverse * b.qB) * (a.qA.inverse * a.qB).inverse)
        let wrist = vector((b.qB.inverse * b.qH) * (a.qB.inverse * a.qH).inverse)
        func end(_ p: ArmFrame) -> Double {
            simd_length(arm + p.qA.act(elbow) + p.qB.act(wrist))
        }
        let peak = max(end(a), end(b))
        let error = simd_length_squared(elbow) * simd_length(wrist) / 8
        return (peak / dt, (peak + error) / dt)
    }

    typealias V = SIMD3<Double>
    typealias Q = simd_quatd
    typealias Vars = SIMD32<Double>
    private static let unit = Q(vector: [0, 0, 0, 1])
    static let down = V(0, -1, 0)
    static let keyAxis = V(1, 0, 0)
    struct PadVertex {
        var a, b: V
        var wa, wb: Double
        var proximal = V.zero
        var proximalWeight = 0.0

        @inline(__always) func point(_ root: V, _ mid: V, _ tip: V,
                                     _ baseRotation: simd_double3x3, _ rm: simd_double3x3, _ rt: simd_double3x3) -> V {
            let distal = (mid * wa + rm * a) + (tip * wb + rt * b)
            return proximalWeight == 0 ? distal : distal + root * proximalWeight + baseRotation * proximal
        }

        @inline(__always) func middleLever(at point: V, root: V, mid: V, baseRotation: simd_double3x3) -> V {
            let lever = point - mid
            return proximalWeight == 0 ? lever : lever - ((root - mid) * proximalWeight + baseRotation * proximal)
        }
    }
    struct Ray {
        let proximal, middle, tip: V
        let weights: V
    }
    struct HitLimit {
        var mass = 1.0, distance = 0.0, p = V.zero, pip = V.zero, dip = V.zero
        mutating func consider(_ dist: Double, _ point: V, _ mid: V, _ tip: V, _ w: V) {
            if dist > distance {
                mass = w.sum()
                distance = dist
                p = point
                pip = mid
                dip = tip
            }
        }
    }
    struct Digit {
        let edges: [Ray]
        let pivots: [V]
        let axes: [V]
        let vertices: [PadVertex]
        let restMark: V
        let arch: FingerMaterialArch?
    }
    /// A palm plane in the native rig's contact space. Its landmarks are
    /// measured on the bound palm skin, not on the active finger or wrist axis.
    struct PlayingHandForm {
        let forward, normal: V
        let palmLength: Double

        init(wrist: V, knuckles: [V], palm: [V]) throws {
            let across = simd_normalize(knuckles[0] - knuckles[3])
            let middle = knuckles.reduce(.zero, +) / Double(knuckles.count)
            let offset = middle - wrist
            let lengthAxis = simd_normalize(offset - across * simd_dot(offset, across))
            let length = simd_dot(offset, lengthAxis)
            let width = simd_distance(knuckles[0], knuckles[3])
            let field = palm.filter {
                let q = $0 - wrist
                let u = simd_dot(q, lengthAxis) / length
                return 0.08 < u && u < 0.97 && abs(simd_dot(q, across)) < width * 0.63
            }
            guard field.count >= 20 else {
                throw Generation.Failure.input("Native hand has no supported palm surface")
            }
            func station(_ longitudinal: Double, _ lateral: Double) -> V {
                func distance(_ point: V) -> Double {
                    let q = point - wrist
                    let a = simd_dot(q, lengthAxis) - longitudinal * length
                    let b = simd_dot(q, across) - lateral * width
                    return a * a + b * b
                }
                return field.sorted { distance($0) < distance($1) }.prefix(12).reduce(.zero, +) / 12
            }
            let root = station(0.25, 0)
            let index = station(0.78, 0.31)
            let little = station(0.78, -0.31)
            let l = (index + little) * 0.5 - root
            let n = simd_cross(l, index - little)
            guard simd_length(n) > 0, simd_length(l) > 0 else {
                throw Generation.Failure.input("Native hand palm surface is degenerate")
            }
            palmLength = simd_length(l)
            forward = l / palmLength
            normal = simd_normalize(simd_dot(n, -down) >= 0 ? n : -n)
        }

        func boardNormal(_ goal: Goal) -> V {
            let support = goal.supportTargets.reduce(V.zero) { $0 + $1.normal }
            return simd_length_squared(support) > 0 ? simd_normalize(support) : -down
        }

        /// Let the hand rotate for a handoff or a wider move, but keep a
        /// shared playing shape for both supporting and independent fingers.
        func orientationLoss(_ rotation: Q, _ goal: Goal) -> Double {
            let tilt = max(0, 1 - simd_dot(rotation.act(normal), boardNormal(goal)))
            let sideways = simd_dot(rotation.act(forward), keyAxis)
            return (1 - 0.55 * goal.carry) * (tilt + 0.25 * sideways * sideways)
        }

        func present(_ hand: Hand, _ arm: ArmFrame, _ goal: Goal, _ desired: V?, _ update: inout Update) {
            let n = boardNormal(goal)
            let axes = [keyAxis, -down, V(0, 0, 1)]
            let upright = arm.qH.act(normal) * palmLength
            let heading = arm.qH.act(forward) * palmLength
            func steer(_ current: V, _ target: V, axes: [V], flexibility: Double) {
                for axis in axes {
                    let gradient = arm.jacobian(hand, arm.wrist + current, axis) - arm.jacobian(hand, arm.wrist, axis)
                    update.add(gradient, simd_dot(target - current, axis), flexibility, 0)
                }
            }
            // A soft body-space objective. The connected arm, actual old
            // support and fingerprint review—not a fixed wrist angle—decide
            // how much adjustment the next phrase can really use.
            let freedom = 0.043 + 0.052 * goal.carry
            steer(upright, n * palmLength, axes: axes, flexibility: freedom)
            if let desired {
                steer(heading, simd_normalize(desired) * palmLength, axes: axes, flexibility: freedom)
            } else {
                steer(heading, .zero, axes: [keyAxis], flexibility: freedom)
            }
        }
    }

    struct Hand {
        let left: Bool
        let form: PlayingHandForm
        let shoulder, elbow, wrist: V
        let l1, l2: Double
        let digits: [Digit]
        let axes: [V]
        let lower, upper: Vars
    }

    struct ArmFrame {
        let shoulderX, shoulderY, shoulderZ: V
        let elbowBend, elbowTwist, wristFlex, wristSpread: V
        let qA, qB, qH: Q
        let elbow, wrist: V
        init(_ h: Hand, _ x: Vars) {
            shoulderX = h.axes[0]
            let rx = Q(angle: x[0], axis: shoulderX)
            shoulderY = rx.act(h.axes[1])
            let rxy = rx * Q(angle: x[1], axis: h.axes[1])
            shoulderZ = rxy.act(h.axes[2])
            qA = rxy * Q(angle: x[2], axis: h.axes[2])
            elbow = h.shoulder + qA.act(h.elbow - h.shoulder)
            elbowBend = qA.act(h.axes[3])
            let bending = qA * Q(angle: x[3], axis: h.axes[3])
            elbowTwist = bending.act(h.axes[4])
            qB = bending * Q(angle: x[4], axis: h.axes[4])
            wrist = elbow + qB.act(h.wrist - h.elbow)
            wristFlex = qB.act(h.axes[5])
            let flexing = qB * Q(angle: x[5], axis: h.axes[5])
            wristSpread = flexing.act(down)
            qH = flexing * Q(angle: x[6], axis: down)
        }
        func jacobian(_ h: Hand, _ point: V, _ dir: V) -> Vars {
            var g = Vars.zero
            let arm = simd_cross(point - h.shoulder, dir)
            g[0] = simd_dot(arm, shoulderX)
            g[1] = simd_dot(arm, shoulderY)
            g[2] = simd_dot(arm, shoulderZ)
            let fore = simd_cross(point - elbow, dir)
            g[3] = simd_dot(fore, elbowBend)
            g[4] = simd_dot(fore, elbowTwist)
            let palm = simd_cross(point - wrist, dir)
            g[5] = simd_dot(palm, wristFlex)
            g[6] = simd_dot(palm, wristSpread)
            return g
        }
    }
    static func clamp(_ x: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, x)) }
    private static func smooth(_ x: Double) -> Double {
        let u = clamp(x, 0, 1)
        return u * u * u * (10 + u * (6 * u - 15))
    }
    private static let zero = V.zero
    struct FingerPose {
        let a, b, c: V
        let q0, q1, q2: Q
        let flex0, spread, flex1, flex2: V

        // Exact lowest fixed-pad vertex along the key normal, plus a smoother
        // lateral marker from an ex ante fixed rest-pad vertex.
        func clearance(_ d: Digit, _ t: Target, _ g: Goal) -> (HitLimit, HitLimit, HitLimit, HitLimit) {
            let r0 = simd_double3x3(q0)
            let r1 = simd_double3x3(q1)
            let r2 = simd_double3x3(q2)
            var low = HitLimit()
            var high = HitLimit()
            var front = HitLimit()
            var height = HitLimit()
            let width = t.key.width / 2 + 0.00055
            let edge = t.key.front + 0.0005
            let white = g.whiteTop + 0.00035
            for v in d.edges {
                let w = v.weights
                let tip = r2 * v.tip
                let mid = r1 * v.middle
                let p = (a * w.x + r0 * v.proximal) + (b * w.y + mid) + (c * w.z + tip)
                let dy = white - p.y
                let dz = edge - p.z
                if dy <= 0 || dz <= 0 { continue }
                let x = p.x - t.key.x
                let dx = abs(x) - width
                if dx <= 0 { continue }
                let pip = (c - b) * w.z + mid + tip
                if dz < min(dx, dy) {
                    front.consider(dz, p, pip, tip, w)
                } else if dy < dx {
                    height.consider(dy, p, pip, tip, w)
                } else if x > 0 {
                    high.consider(dx, p, pip, tip, w)
                } else {
                    low.consider(dx, p, pip, tip, w)
                }
            }
            return (low, high, front, height)
        }
        func bounds(_ d: Digit, front: Double, white: Double) -> (
            back: V, left: V, right: V, backB: V, leftB: V, rightB: V, backM: V, leftM: V, rightM: V
        ) {
            let baseRotation = simd_double3x3(q0)
            let r1 = simd_double3x3(q1)
            let r2 = simd_double3x3(q2)
            var backB = zero
            var leftB = zero
            var rightB = zero
            var backM = zero
            var leftM = zero
            var rightM = zero
            var back = V(repeating: .infinity)
            var left = back
            var right = V(repeating: -.infinity)
            for v in d.vertices {
                let p = v.point(a, b, c, baseRotation, r1, r2)
                if p.y < front && p.z < back.z {
                    back = p
                    backB = r2 * v.b
                    backM = v.middleLever(at: p, root: a, mid: b, baseRotation: baseRotation)
                }
                if p.y < white {
                    if p.x < left.x {
                        left = p
                        leftB = r2 * v.b
                        leftM = v.middleLever(at: p, root: a, mid: b, baseRotation: baseRotation)
                    }
                    if p.x > right.x {
                        right = p
                        rightB = r2 * v.b
                        rightM = v.middleLever(at: p, root: a, mid: b, baseRotation: baseRotation)
                    }
                }
            }
            return (back, left, right, backB, leftB, rightB, backM, leftM, rightM)
        }
        func samples(_ d: Digit, _ normal: V) -> (hit: V, mark: V, tip: V, pip: V) {
            let baseRotation = simd_double3x3(q0)
            let r1 = simd_double3x3(q1)
            let r2 = simd_double3x3(q2)
            var low = Double.infinity
            var hit = zero
            var tip = zero
            var pip = zero
            for v in d.vertices {
                let p = v.point(a, b, c, baseRotation, r1, r2)
                let y = simd_dot(p, normal)
                if y < low {
                    hit = p
                    low = y
                    tip = r2 * v.b
                    pip = v.middleLever(at: p, root: a, mid: b, baseRotation: baseRotation)
                }
            }
            return (hit, c + r2 * (d.restMark - d.pivots[2]), tip, pip)
        }
    }
    struct FingerMaterialArch {
        struct Site {
            let point, distal, middle: V
        }

        struct Measure {
            let base, middle, pad: Site
            let fraction, rise, drop: Double
            let archGradient, palmNormal: V

            func deficit(to relaxed: Measure) -> SIMD2<Double> {
                .init(max(0, relaxed.rise - rise), max(0, relaxed.drop - drop))
            }
        }

        let base, middle, pad: Ray
        let length: Double

        init(pivots: [V], skin: [Ray], padSkin: [Ray]) {
            func restPoint(_ ray: Ray) -> V {
                (pivots[0] * ray.weights.x + ray.proximal)
                    + (pivots[1] * ray.weights.y + ray.middle)
                    + (pivots[2] * ray.weights.z + ray.tip)
            }
            func average(_ rays: [Ray]) -> Ray {
                let q = rays.reduce(Ray(proximal: .zero, middle: .zero, tip: .zero, weights: .zero)) {
                    .init(proximal: $0.proximal + $1.proximal, middle: $0.middle + $1.middle,
                          tip: $0.tip + $1.tip, weights: $0.weights + $1.weights)
                }
                let count = Double(rays.count)
                return .init(proximal: q.proximal / count, middle: q.middle / count,
                             tip: q.tip / count, weights: q.weights / count)
            }
            func station(_ point: V) -> Ray {
                average(skin.sorted {
                    simd_length_squared(restPoint($0) - point) < simd_length_squared(restPoint($1) - point)
                }.prefix(12).map { $0 })
            }
            let first = station(pivots[0] + (pivots[1] - pivots[0]) * 0.20)
            let center = station(pivots[1] + (pivots[2] - pivots[1]) * 0.20)
            let end = average(padSkin)
            base = first
            middle = center
            pad = end
            length = simd_distance(restPoint(first), restPoint(end))
        }

        func measure(_ finger: FingerPose, forward: V, normal: V) -> Measure? {
            func shape(_ sample: Ray) -> Site {
                let distal = finger.q2.act(sample.tip)
                let medial = finger.q1.act(sample.middle)
                let p = finger.a * sample.weights.x + finger.q0.act(sample.proximal)
                    + finger.b * sample.weights.y + medial + finger.c * sample.weights.z + distal
                let lever = (finger.c - finger.b) * sample.weights.z + medial + distal
                return .init(point: p, distal: distal, middle: lever)
            }
            let a = shape(base), b = shape(middle), c = shape(pad)
            let chord = c.point - a.point
            let span = simd_dot(chord, forward)
            // A fully folded digit has no forward chord; its existing local
            // joint arc still owns the recovery from that extreme.
            guard span > length * 0.10 else { return nil }
            let center = b.point - a.point
            let fraction = simd_dot(center, forward) / span
            guard 0 < fraction, fraction < 1 else { return nil }
            let rise = simd_dot(center - fraction * chord, normal)
            let gradient = normal - forward * (simd_dot(chord, normal) / span)
            return .init(base: a, middle: b, pad: c, fraction: fraction, rise: rise,
                         drop: -simd_dot(chord, normal), archGradient: gradient, palmNormal: normal)
        }
    }

    struct State {
        var x = Vars.zero
        var p = V.zero
        var q = unit
        func forward(_ h: Hand, _ f: Int) -> FingerPose {
            let d = h.digits[f]
            let i = 7 + 4 * f
            let a = p + q.act(d.pivots[0] - h.wrist)
            let bend = q * Q(angle: x[i], axis: d.axes[0])
            let q0 = bend * Q(angle: x[i + 1], axis: down)
            let b = a + q0.act(d.pivots[1] - d.pivots[0])
            let q1 = q0 * Q(angle: x[i + 2], axis: d.axes[1])
            let c = b + q1.act(d.pivots[2] - d.pivots[1])
            let q2 = q1 * Q(angle: x[i + 3], axis: d.axes[2])
            return .init(
                a: a, b: b, c: c, q0: q0, q1: q1, q2: q2,
                flex0: q.act(d.axes[0]), spread: bend.act(down),
                flex1: q0.act(d.axes[1]), flex2: q1.act(d.axes[2]))
        }
        mutating func limit(_ h: Hand) {
            for k in 0..<27 { x[k] = clamp(x[k], h.lower[k], h.upper[k]) }
            refreshArm(h)
        }
        mutating func refreshArm(_ h: Hand) {
            let arm = ArmFrame(h, x)
            p = arm.wrist
            q = arm.qH
        }
    }
    private static let scales: Vars = {
        var v = Vars(repeating: 0.17)
        v[0] = 0.085
        v[1] = 0.085
        v[2] = 0.085
        v[3] = 0.115
        v[4] = 0.095
        v[5] = 0.135
        v[6] = 0.125
        for f in 0..<5 {
            v[8 + 4 * f] = 0.13
            v[10 + 4 * f] = 0.11
        }
        return v
    }()

    // Damped normal equations with a progressively identified box active set.
    // Five individual MP/spread/PIP/DIP blocks couple through one wrist.
    struct Update {
        // Only store the lower triangle. Reverse elimination removes each
        // four-axis finger before its common wrist, avoiding inter-finger fill.
        var matrix = [Double](repeating: 0, count: 27 * 27)
        var rhs = Vars.zero
        mutating func reset(_ to: Vars) {
            for i in matrix.indices { matrix[i] = 0 }
            for i in 0..<27 { matrix[i * 28] = 1 }
            rhs = to
        }
        @inline(__always) mutating func add(_ g: Vars, _ e: Double, _ sigma: Double, _ f: Int) {
            let start = 7 + 4 * f
            let d = 1 / sigma
            var row = Vars.zero
            for i in 0..<7 { row[i] = g[i] * scales[i] * d }
            for i in start..<(start + 4) { row[i] = g[i] * scales[i] * d }
            for i in 0..<7 {
                for j in 0...i { matrix[i * 27 + j] += row[i] * row[j] }
                rhs[i] += row[i] * (e * d)
            }
            for i in start..<(start + 4) {
                for j in 0..<7 { matrix[i * 27 + j] += row[i] * row[j] }
                for j in start...i { matrix[i * 27 + j] += row[i] * row[j] }
                rhs[i] += row[i] * (e * d)
            }
        }
        func step(_ h: Hand, _ state: State) -> Vars {
            var block = matrix
            var b = rhs
            var dx = Vars.zero
            for pass in 0..<4 {
                var a = block
                var y = b
                for i in (1..<27).reversed() {
                    let ii = i * 27
                    let inv = 1 / a[ii + i]
                    let start = i < 7 ? 0 : 7 + 4 * ((i - 7) / 4)
                    for j in start..<i {
                        let t = a[ii + j] * inv
                        for k in 0...j { a[j * 27 + k] -= a[ii + k] * t }
                        y[j] -= t * y[i]
                    }
                    if start > 0 {
                        for j in 0..<7 {
                            let t = a[ii + j] * inv
                            for k in 0...j { a[j * 27 + k] -= a[ii + k] * t }
                            y[j] -= t * y[i]
                        }
                    }
                }
                for i in 0..<27 {
                    var t = y[i]
                    for j in 0..<i { t -= a[i * 27 + j] * dx[j] }
                    dx[i] = t / a[i * 28]
                }
                if pass == 3 { break }
                var capped = false
                for j in 0..<27 where block[j * 28] > 1 {
                    let target = state.x[j] + dx[j] * scales[j]
                    let bound = clamp(target, h.lower[j], h.upper[j])
                    if target == bound { continue }
                    let step = (bound - state.x[j]) / scales[j]
                    for i in 0..<27 {
                        let k = max(i, j) * 27 + min(i, j)
                        b[i] -= block[k] * step
                        block[k] = 0
                    }
                    block[j * 28] = 1
                    b[j] = step
                    capped = true
                }
                if !capped { break }
            }
            return dx * scales
        }
    }
    /// Search in the original finite cap, including its authored outline.
    /// A cap is captured once and the query follows the same local-X key turn
    /// as native playback. Actual posed skin and bodies still verify output.
    struct ContactCap {
        let origin: V
        let angle: Float
        let surface: PianoContactGeometry.KeyCap
        let outline: [V]

        init(_ key: RecitalPianoContactSurface.Key) throws {
            let p = key.restTransform.columns.3
            origin = V(Double(p.x), Double(p.y), Double(p.z))
            angle = key.maxAngle
            let triangles = key.capTriangleIndices.map { key.triangles[$0] }
            surface = try .init(triangles: triangles)
            outline = triangles.flatMap { [$0.a, $0.b, $0.c] }
        }
    }

    struct Target {
        let event: Event
        let key: Key
        let cap: ContactCap
        let turn: Q
        let weight: Double
        let center, normal: V
        let phase: Double
        let duty: Event.HandDuty
        let followsRearm: Bool
        var active: Bool { duty.requiresContact }
        var followsKey: Bool { active || followsRearm }

        func bearingError(at point: V) throws -> (rise: Double, normal: V, edge: Double, inward: V) {
            let local = turn.inverse.act(point - cap.origin)
            if let contact = try cap.surface.verticalContact(at: local) {
                return (0.00018 - contact.signedVerticalGapMeters, turn.act(contact.gradient), 0, .zero)
            }
            let boundary = try cap.surface.projectedMargin(at: local)
            return (0.00018 - local.y + boundary.closestBoundaryPoint.y, normal,
                    0.0003 - boundary.signedMarginMeters, turn.act(boundary.gradient))
        }
    }
    /// Passive fingers clear only the actual capped surfaces under them.
    /// Both hands at a mechanical knot share this deck.
    struct PassiveKeyDeck {
        var resting: [PianoContactGeometry.KeyCap] = []
        var moving: [Int: PianoContactGeometry.KeyCap] = [:]

        static func frames(_ keyboard: RecitalPianoContactSurface, depths: [[Float]],
                           checkBudget: () throws -> Void) throws -> [Self] {
            let resting = try keyboard.keys.map { try RecitalPianoContactSurface.playingCap($0, depth: 0) }
            var byDepth = Array(repeating: [Float: PianoContactGeometry.KeyCap](), count: resting.count)
            return try depths.map { depthsAtKnot in
                try checkBudget()
                var moving: [Int: PianoContactGeometry.KeyCap] = [:]
                for (i, depth) in depthsAtKnot.enumerated() where depth > 0 {
                    if let cap = byDepth[i][depth] {
                        moving[i] = cap
                    } else {
                        let cap = try RecitalPianoContactSurface.playingCap(keyboard.keys[i], depth: depth)
                        byDepth[i][depth] = cap
                        moving[i] = cap
                    }
                }
                return .init(resting: resting, moving: moving)
            }
        }

        func clearance(at point: V, preferred: Double) throws -> (lift: Double, gradient: V)? {
            var largest: (lift: Double, gradient: V)?
            for (i, original) in resting.enumerated() {
                let cap = moving[i] ?? original
                guard let surface = try cap.verticalContact(at: point) else { continue }
                let lift = preferred - surface.signedVerticalGapMeters
                if lift > (largest?.lift ?? 0) { largest = (lift, surface.gradient) }
            }
            return largest
        }
    }

    struct Goal {
        let t: Double
        let blackFront, whiteTop, blackTop: Double
        var targets: [Target?]
        let anchor: Bool
        let seed: State
        let nominal: V
        let carry: Double
        let transport: Bool
        let bearingInterval: ClosedRange<Double>?
        var upcoming: [Target] = []
        var deck = PassiveKeyDeck()

        var supportTargets: [Target] { targets.compactMap { $0?.active == true ? $0 : nil } }

        // Nearer keys are a palm preparation, not a request to press.
        // A future duty of the same finger does not ask it to hold two keys.
        var sharedSupportTargets: [Target] {
            let current = supportTargets
            let occupied = Set(current.map { $0.event.finger })
            return current + upcoming.filter { !occupied.contains($0.event.finger) }
        }

        var keyTravel: Double {
            targets.compactMap { target -> Double? in
                guard let target, target.duty != .free else { return nil }
                let rest = target.key.restingContact(finger: target.event.finger)
                let moving = target.cap.origin + target.turn.act(rest - target.cap.origin)
                return max(0, rest.y - moving.y)
            }.max() ?? 0
        }
    }

    /// At an exact same-finger rearm boundary, the returning key is still
    /// observed, but the new stroke owns this finger's physical goal.
    static func fingerCursor(_ notes: [Event], from previous: Int, at time: Double) -> Int {
        var index = previous
        while index < notes.count {
            let end = notes[index].end
            let next = index + 1
            if end < time || (end == time && next < notes.count && notes[next].start == time) {
                index = next
            } else {
                break
            }
        }
        return index
    }

    /// Two consecutive strokes of one physical key can share a return
    /// trajectory. Use their actual gate lengths, including compressed
    /// repetitions; an ordinary rest or an intervening finger ends the pair.
    static func sharedRearms(_ events: [Event]) -> [String: String] {
        var result: [String: String] = [:]
        for key in Dictionary(grouping: events, by: \.midi).values {
            for (prior, next) in zip(key, key.dropFirst()) {
                let free = next.start - prior.end
                if prior.hand == next.hand, prior.finger == next.finger,
                   free >= 0, free < min(prior.end - prior.release, next.strike - next.start) {
                    result[prior.id] = next.id
                }
            }
        }
        return result
    }

    private static func goals(
        _ h: Hand, _ keys: [Key], _ caps: [ContactCap], _ events: [Event], _ times: [Double], _ depths: [[Float]],
        _ spreadIDs: Set<String>, _ spread: Double, retaps: [String: String], bearing: [HandBearing.Sample],
        decks: [PassiveKeyDeck]
    ) -> [Goal] {
        let notes = events.filter { ($0.hand == .left) == h.left }
        let focused = notes.filter { spreadIDs.contains($0.id) }
        let lists = (1...5).map { f in notes.filter { $0.finger == f } }
        var cursors = Array(repeating: 0, count: 5)
        var nextGroup = 0
        let blackFront = keys.filter(\.black).map(\.front).max()!
        let blackTop = keys.filter(\.black).map(\.top).max()!
        let whiteTop = keys.filter { !$0.black }.map(\.top).max()!
        return times.enumerated().map { (i, t) in
            var primary = false
            var targets = [Target?](repeating: nil, count: 5)
            var seed = State()
            let phrase = bearing[i]
            for f in 0..<5 {
                let col = lists[f]
                let c = fingerCursor(col, from: cursors[f], at: t)
                cursors[f] = c
                guard c < col.count else { continue }
                // Once the key has returned, this finger follows the hand;
                // the old cap does not attract it through the next movement.
                let n = col[c]
                let gap = max(0, n.start - t)
                if t == n.start || t == n.strike || t == n.release || t == n.end {
                    primary = true
                }
                let duty = n.handDuty(at: t)
                let followsRearm: Bool
                if case .release = duty {
                    followsRearm = retaps[n.id] != nil
                } else {
                    followsRearm = gap > 0 && c > 0 && t >= col[c - 1].end && retaps[col[c - 1].id] == n.id
                }
                let k = keys[n.midi - 21]
                let depth = gap == 0 || followsRearm ? depths[i][n.midi - 21] : 0
                let cap = caps[n.midi - 21]
                let turn = Q(angle: Double(cap.angle * depth), axis: keyAxis)
                let pivot = cap.origin
                let normal = turn.act(-down)
                let pt = pivot + turn.act(k.restingContact(finger: f + 1) - pivot)
                let approach = followsRearm ? 0 : gap
                let center = pt + normal * (0.00018 + 0.018 * smooth(approach / 0.10))
                var w = 1 - smooth(approach / approachHorizon)
                if approach > 0 {
                    // Do not stretch a preparing finger to a remote key to
                    // move the hand; it can aim only after the bearing arrives.
                    let desired = (pt - (h.digits[f].restMark - h.wrist)).x
                    let separation = abs(phrase.bearing.x - desired)
                    w *= 1 - smooth((separation - k.width * 0.6) / (k.width * 2))
                }
                let preContact = phrase.arriving == n.id && approach > 0 && phrase.carry > 0
                if preContact {
                    // Approach from a carried hand before taking local
                    // support. A departing support cannot be overruled by
                    // asking the arriving finger to find a second key early.
                    w = 0
                }
                if w > 0 {
                    targets[f] = Target(event: n, key: k, cap: cap, turn: turn, weight: w,
                                        center: center, normal: normal, phase: approach, duty: duty,
                                        followsRearm: followsRearm)
                }
            }
            let distance = focused.reduce(Double.infinity) { min($0, max(0, $1.start - t, t - $1.end)) }
            let activeSpread = spread * (1 - smooth(distance / releaseHorizon))
            for f in 0..<5 {
                let j = 7 + 4 * f
                if f > 0 && activeSpread != 0 { seed.x[j + 1] = activeSpread * (Double(f) - 2.5) * (h.left ? -1 : 1) }
                seed.x[j] = f == 0 ? 0.015 : 0.075
                seed.x[j + 2] = f == 0 ? 0.055 : 0.205
                seed.x[j + 3] = f == 0 ? 0.04 : 0.115
                if f > 0 {
                    // A waiting hand has an arch, not a single plane. Blend
                    // the common form with the register aperture, not MIDI
                    // velocity or any one finger's previous note.
                    let curl = 1 - phrase.effort * phrase.activity * (1 - phrase.carry)
                    seed.x[j] += [0, 0.095, 0.12, 0.145, 0.165][f] * curl
                    seed.x[j + 2] += [0, 0.10, 0.135, 0.17, 0.20][f] * curl
                    seed.x[j + 3] += [0, 0.035, 0.045, 0.06, 0.065][f] * curl
                }
            }
            seed.limit(h)
            while nextGroup < notes.count && notes[nextGroup].start <= t { nextGroup += 1 }
            var upcoming: [Target] = []
            if nextGroup < notes.count {
                let first = notes[nextGroup].start
                if first - t < approachHorizon {
                    upcoming = notes[nextGroup...].prefix { $0.start == first }.map { event in
                        let key = keys[event.midi - 21], cap = caps[event.midi - 21]
                        return Target(event: event, key: key, cap: cap, turn: unit, weight: 0,
                                      center: key.restingContact(finger: event.finger), normal: -down,
                                      phase: first - t, duty: .free, followsRearm: false)
                    }
                }
            }
            return Goal(
                t: t, blackFront: blackFront, whiteTop: whiteTop, blackTop: blackTop, targets: targets,
                anchor: primary, seed: seed, nominal: phrase.bearing, carry: phrase.carry,
                transport: phrase.arriving != nil || phrase.activity == 0, bearingInterval: phrase.bearingInterval,
                upcoming: upcoming, deck: decks[i])
        }
    }

    /// A long finger can open or curl along the armature's current
    /// hand form. Bending just one hinge against that form is a different
    /// motion, even if the fingertip lands in the same place.
    struct FingerArc {
        let axis: V
        let relaxedBend: Double

        init(reference: V) {
            relaxedBend = simd_length(reference)
            axis = relaxedBend > 0 ? reference / relaxedBend : .zero
        }

        func independentBend(_ angles: V) -> V {
            angles - axis * simd_dot(angles, axis)
        }

        func curlingTowardPalm(_ angles: V) -> Double {
            max(0, simd_dot(angles, axis) - relaxedBend)
        }

        func loss(_ angles: V) -> Double {
            let extraCurl = curlingTowardPalm(angles)
            return simd_length_squared(independentBend(angles)) + extraCurl * extraCurl
        }
    }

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

    private static func reachFeedback(_ h: Hand, _ g: Goal, _ pose: State) -> [ReachFeedback] {
        var held = Set<Int>()
        let steering = g.targets.compactMap { target -> Target? in
            guard let target, target.followsKey else { return nil }
            held.insert(target.event.finger)
            return target
        } + g.upcoming.filter {
            !held.contains($0.event.finger) && $0.phase < approachHorizon
        }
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

    /// A loose key request belongs to the character controller. Give the
    /// digit first use of its joints; only residual that needs shared
    /// support orders a new palm/arm target. Old holding digits remain
    /// involved when the arriving digit wants to borrow the arm.
    static func coordinatedSupport(_ h: Hand, _ g: Goal, _ palm: State,
                                           _ update: inout Update) throws -> State {
        guard !g.sharedSupportTargets.isEmpty else { return palm }
        var ref = palm
        // Keep the current articulation of a bearing finger as the
        // starting point; use the relaxed form only for unoccupied digits.
        for f in 0..<5 where g.targets[f]?.followsKey != true {
            let j = 7 + 4*f
            for i in j..<(j+4) { ref.x[i] = g.seed.x[i] }
        }
        func playingSupport(_ candidate: State) throws -> State {
            try fingerPose(h, g, candidate, ref, steps: 4, &update, recoverPassiveForm: false)
        }
        var state = try playingSupport(ref)
        let reference = palm.x
        var measures = reachFeedback(h, g, state)
        if measures.allSatisfy({ $0.effort < 0.10 }) { return palm }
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
            if measures.allSatisfy({ $0.effort < 0.10 }) { break }
            update.reset((reference - state.x) / scales)
            let arm = ArmFrame(h,state.x)
            for measure in measures {
                let target = measure.target
                let axes = [keyAxis,-down,V(0,0,1)]
                let size = max(0.012,target.key.width)
                let isOld = target.duty == .hold
                for axis in axes {
                    let row = arm.jacobian(h,measure.pad,axis)
                    let sigma = size * (isOld ? 0.53 : (target.followsKey ? 0.75 : 1.35))
                    update.add(row, simd_dot(measure.displacement,axis), sigma, 0)
                }
            }
            let across = h.digits[4].pivots[0] - h.digits[1].pivots[0]
            let along = h.digits[2].pivots[0] - h.wrist
            for line in [across,along] {
                let up = -down, edge = arm.qH.act(line)
                let row = arm.jacobian(h,arm.wrist+edge,up)-arm.jacobian(h,arm.wrist,up)
                let keep = simd_dot(palm.q.act(line)-edge,up)
                update.add(row,keep,0.013+0.030*g.carry,0)
            }
            let change = update.step(h,state)
            var proposed = state
            for j in 0..<7 { proposed.x[j] += change[j] * 0.75 }
            proposed.limit(h)
            let after = try playingSupport(proposed)
            let newMeasures = reachFeedback(h,g,after)
            guard newMeasures.count == measures.count,
                  newMeasures.allSatisfy({ role in
                      guard let original = old[role.target.event.id] else { return true }
                      return role.effort <= max(0.10, original)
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

    private struct PassiveFingerForm {
        let geometry: FingerMaterialArch
        let target: FingerMaterialArch.Measure
        let freedom: Double

        init?(_ hand: Hand, _ goal: Goal, _ digit: Int) {
            guard goal.targets[digit]?.followsKey != true,
                  let geometry = hand.digits[digit].arch else { return nil }
            guard let relaxed = geometry.measure(goal.seed.forward(hand, digit),
                forward: hand.form.forward, normal: hand.form.normal) else { return nil }
            let idle: Double
            if let role = goal.targets[digit] {
                switch role.duty {
                case .release(let progress): idle = smooth(progress)
                case .free: idle = smooth(role.phase / approachHorizon)
                default: return nil
                }
            } else { idle = 1 }
            guard idle > 0 else { return nil }
            self.geometry = geometry
            target = relaxed
            // The hand may unfold in motion. Nearby upcoming roles keep
            // the authority to prepare; only genuinely passive fingers relax.
            freedom = (1 + goal.carry) / idle
        }

        func measure(_ finger: FingerPose, hand: Hand, rotation: Q) -> FingerMaterialArch.Measure? {
            geometry.measure(finger, forward: rotation.act(hand.form.forward),
                             normal: rotation.act(hand.form.normal))
        }
    }

    private static func handFormLoss(_ hand: Hand, _ state: State, _ goal: Goal) -> Double {
        let palm = hand.form.orientationLoss(state.q, goal)
        return (1..<5).reduce(palm) { subtotal, finger in
            let j = 7 + finger * 4
            let arc = FingerArc(reference: bendAngles(goal.seed.x, j))
            return subtotal + arc.loss(bendAngles(state.x, j))
        }
    }

    private static func fingerPose(
        _ h: Hand, _ goal: Goal, _ start: State, _ prior: State, steps: Int, _ update: inout Update,
        recoverPassiveForm: Bool = true
    ) throws -> State {
        var s = start
        s.limit(h)
        var shapePrior = prior.x
        for digit in 0..<5 where goal.targets[digit]?.followsKey != true {
            // Recover the hand form during release and keep it through every
            // local solve. Updating only seed knots loses that coordination
            // as soon as they are fitted again from the neighbours.
            var handForm = goal.carry
            if let target = goal.targets[digit], case .release(let progress) = target.duty {
                handForm = max(handForm, smooth(progress))
            }
            for j in (7 + digit * 4)..<(11 + digit * 4) {
                shapePrior[j] += (goal.seed.x[j] - shapePrior[j]) * handForm
            }
        }
        let passiveForms = (0..<5).map { recoverPassiveForm ? PassiveFingerForm(h, goal, $0) : nil }
        for _ in 0..<steps {
            update.reset((shapePrior - s.x) / scales)
            for f in 0..<5 {
                let d = h.digits[f]
                let finger = s.forward(h, f)
                let tar = goal.targets[f]
                let normal = tar?.normal ?? -down
                let (hit, mark, tip, pip) = finger.samples(d, normal)
                func grad(_ p: V, _ dir: V, _ tip: V? = nil, _ pip: V? = nil) -> Vars {
                    var g = Vars.zero
                    let j = 7 + 4 * f
                    let a = simd_cross(p - finger.a, dir)
                    g[j] = simd_dot(finger.flex0, a)
                    g[j + 1] = simd_dot(finger.spread, a)
                    g[j + 2] = simd_dot(finger.flex1, simd_cross(pip ?? p - finger.b, dir))
                    g[j + 3] = simd_dot(finger.flex2, simd_cross(tip ?? p - finger.c, dir))
                    return g
                }
                if let posture = passiveForms[f], let measured = posture.measure(finger, hand: h, rotation: s.q) {
                    func row(_ site: FingerMaterialArch.Site, _ axis: V) -> Vars {
                        grad(site.point, axis, site.distal, site.middle)
                    }
                    let deficit = measured.deficit(to: posture.target)
                    let flexibility = posture.geometry.length * (0.10 * posture.freedom)
                    if deficit.x > 0 {
                        let axis = measured.archGradient
                        let q = row(measured.middle, axis) - row(measured.base, axis) * (1 - measured.fraction)
                            - row(measured.pad, axis) * measured.fraction
                        update.add(q, deficit.x, flexibility, f)
                    }
                    if deficit.y > 0 {
                        let axis = measured.palmNormal
                        update.add(row(measured.base, axis) - row(measured.pad, axis), deficit.y, flexibility, f)
                    }
                }
                // Reduce inward crowding of adjacent non-thumb rays. Linearize
                // each endpoint against the current adjacent posture so the wrist
                // remains the only shared block in the local normal equations.
                if f > 0 {
                    let j = 8 + f * 4
                    let inward = h.left ? 1.0 : -1.0
                    var g = Vars.zero
                    g[j] = 1
                    for other in [f - 1, f + 1] where other > 0 && other < 5 {
                        let k = 8 + 4 * other
                        let sign = f > other ? inward : -inward
                        let squeeze = (s.x[j] - s.x[k]) * sign
                        let flexGap = abs(s.x[j - 1] - s.x[k - 1])
                        let ceiling = spreadLimit(flexGap)
                        if squeeze > ceiling {
                            update.add(g, -0.56 * sign * (squeeze - ceiling), 0.006, f)
                        }
                    }
                }
                if f > 0 {
                    // Curvature is relative to the moving palm and to the
                    // natural arch for this phase, not a single fixed angle.
                    // Contact remains free to drive actual pressing fingers.
                    let j = 7 + 4 * f
                    let arc = FingerArc(reference: bendAngles(goal.seed.x, j))
                    let angles = bendAngles(s.x, j)
                    let deviation = arc.independentBend(angles)
                    let joints = [j, j + 2, j + 3]
                    let freedom = tar?.followsKey == true ? 0.16 : 0.065
                    let extraCurl = arc.curlingTowardPalm(angles)
                    if extraCurl > 0 {
                        var curl = Vars.zero
                        for k in 0..<3 { curl[joints[k]] = arc.axis[k] }
                        update.add(curl, -extraCurl, freedom, f)
                    }
                    for k in 0..<3 {
                        var derivative = Vars.zero
                        for column in 0..<3 {
                            derivative[joints[column]] = (k == column ? 1 : 0) - arc.axis[k] * arc.axis[column]
                        }
                        update.add(derivative, -deviation[k], freedom, f)
                    }
                }
                if let t = tar {
                    let gap = smooth(t.phase / 0.115)
                    let xSigma = (t.key.black ? 0.00080 : 0.0015) + 0.015 * gap
                    let zSigma = (t.key.black ? 0.004 : 0.006) + 0.012 * gap
                    let ySigma = 0.00011 + 0.006 * gap
                    let center = t.center
                    let side = mark
                    if t.followsKey {
                        let contact = try t.bearingError(at: hit)
                        if contact.edge > 0 {
                            update.add(grad(hit, contact.inward, tip, pip), contact.edge, xSigma, f)
                        }
                        update.add(grad(hit, contact.normal, tip, pip), contact.rise, ySigma, f)
                    } else if case .release = t.duty {
                        // No pull toward the old key. Its posed top is still
                        // an obstacle while the finger follows the hand.
                        let contact = try t.bearingError(at: hit)
                        if contact.edge == 0 && contact.rise > 0 {
                            update.add(grad(hit, contact.normal, tip, pip), contact.rise, ySigma, f)
                        }
                    } else {
                        update.add(grad(side, keyAxis), center.x - side.x, xSigma / t.weight, f)
                        update.add(grad(hit, normal, tip, pip), simd_dot(center - hit, normal), ySigma / t.weight, f)
                        update.add(grad(mark, V(0, 0, 1)), center.z - mark.z, zSigma / t.weight, f)
                    }
                    if !t.key.black && t.followsKey {
                        let (lo, hi, z, y) = finger.clearance(d, t, goal)
                        func resolve(_ lim: HitLimit, _ dir: V) {
                            guard lim.distance > 0 else { return }
                            var change = grad(lim.p / lim.mass, dir, lim.dip / lim.mass) * lim.mass
                            change[9 + 4 * f] = simd_dot(finger.flex1, simd_cross(lim.pip, dir))
                            update.add(change, lim.distance, 0.00055, f)
                        }
                        resolve(lo, keyAxis)
                        resolve(hi, -keyAxis)
                        resolve(z, V(0, 0, 1))
                        resolve(y, -down)
                        let b = finger.bounds(d, front: goal.blackTop + 0.001, white: goal.whiteTop + 0.0005)
                        let edge = goal.blackFront + 0.0015
                        if b.back.z < edge {
                            update.add(
                                grad(b.back, V(0, 0, 1), b.backB, b.backM), edge - b.back.z,
                                0.00100 + 0.008 * gap, f)
                        }
                        if b.left.x.isFinite {
                            let mid = (b.left + b.right) * 0.5
                            let inset = max(0, (t.key.width - b.right.x + b.left.x) * 0.5 - 0.00045)
                            let err = t.key.x - mid.x
                            update.add(
                                grad(mid, keyAxis, (b.leftB + b.rightB) * 0.5, (b.leftM + b.rightM) * 0.5),
                                err - clamp(err, -inset, inset),
                                0.00077 + 0.008 * gap, f)
                        }
                    }
                }
                if recoverPassiveForm, (tar?.phase ?? .infinity) > 0.080,
                   let local = try goal.deck.clearance(at: hit, preferred: 0.006) {
                    update.add(grad(hit, local.gradient, tip, pip), local.lift, 0.002, f)
                }
            }
            let step = update.step(h, s)
            for j in 7..<27 { s.x[j] += step[j] * 0.80 }
            s.limit(h)
            if (abs(step[0]) + abs(step[1]) + abs(step[2])) < 0.000001 && step.max() < 0.00005
                && step.min() > -0.00005
            {
                break
            }
        }
        return s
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
        palmRegion(hand, shape: goal.seed, targets: goal.supportTargets, at: palm)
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
                                 _ update: inout Update) throws -> State {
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
            update.reset((start.x - state.x) / scales)
            let arm = ArmFrame(h, state.x)
            for axis in axes {
                update.add(arm.jacobian(h, arm.wrist, axis), simd_dot(target - arm.wrist, axis), 0.037, 0)
            }
            h.form.present(h, arm, goal, direction, &update)
            let step = update.step(h, state)
            for j in 0..<7 { state.x[j] += step[j] * 0.80 }
            state.limit(h)
            if (0..<7).allSatisfy({ abs(step[$0]) < 0.00005 }) { break }
        }
        return state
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

    private struct HandSegment {
        let poses: [State]
        let outgoing: Vars
        var approach: Double = 0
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
        let travel = 1.25 * armCost(hand, start.x, target.x)
        let coasting = State(x: start.x + incoming * elapsed)
        let toTurn = 1.25 * armCost(hand, start.x, coasting.x)
        // Position-only lead assumes the arm can reverse instantaneously.
        // Start earlier only by the measured travel and inherited motion.
        guard seconds <= approachHorizon + travel + toTurn else { return nil }

        let arriving = connectedPalm(hand, from: start, toward: target, over: seconds)
        var last = start.x
        for j in 0..<7 { last[j] = arriving.x[j] }
        return PalmSegment(first: start.x, last: last, incoming: incoming,
                           outgoing: .zero, seconds: seconds).prefix(over: elapsed)
    }

    private struct GesturePrefix {
        let parent: Int?
        let tail: [State]
        let outgoing: [Vars]
        let section: [Sample]
        let handForm: Double
    }

    /// Select an entire connected prefix. Native rejection is a broken link,
    /// not a reason to bend a finger harder or move a previously chosen wrist.
    static func author(
        _ hands: [Hand], _ goals: [[Goal]], _ clock: [Double], repeating: [[ClosedRange<Double>]] = [],
        continuing initial: Sample? = nil, evidence: SegmentEvidence, checkBudget: () throws -> Void
    ) throws -> [Sample] {
        var update = Update()
        func sample(_ i: Int, _ left: State, _ right: State) -> Sample {
            .init(time: clock[i], values: (0..<27).map { left.x[$0] } + (0..<27).map { right.x[$0] })
        }
        var seams = [0]
        for i in clock.indices.dropFirst() {
            if i == clock.count - 1 || goals.contains(where: { $0[i].anchor }) ||
                clock[i] - clock[seams.last!] >= 0.16 {
                seams.append(i)
            }
        }
        let followingAttack = goals.map { plan in
            var next: Int?
            return Array(clock.indices.reversed().map { i -> Int? in
                let following = next
                if plan[i].supportTargets.contains(where: { $0.event.start == clock[i] }) { next = i }
                return following
            }.reversed())
        }
        let rest: [State]
        if let initial {
            guard initial.time == clock[0], initial.values.count == 54 else {
                throw Generation.Failure.input("Continuation must start at the first musical knot")
            }
            rest = hands.indices.map { preparationState(hands[$0], initial, side: $0) }
            guard hands.indices.allSatisfy({ side in
                (0..<27).allSatisfy { j in
                    hands[side].lower[j] <= rest[side].x[j] && rest[side].x[j] <= hands[side].upper[j]
                }
            }) else { throw Generation.Failure.unsupportedPose }
        } else {
            rest = try hands.indices.map { side in
                let hand = hands[side], g = goals[side][0]
                var seed = g.seed
                seed.limit(hand)
                let palm = try palmPose(hand, g, seed, at: g.t, .lead, &update)
                return try fingerPose(hand, g, palm, palm, steps: 10, &update)
            }
        }
        var tree = [GesturePrefix(parent: nil, tail: rest, outgoing: [.zero, .zero],
                                  section: [sample(0, rest[0], rest[1])], handForm: 0)]
        var frontier = [0]
        var reserve: Int?
        for k in seams.indices.dropLast() {
            try checkBudget()
            let start = seams[k], end = seams[k + 1], elapsed = clock[end] - clock[start]
            let next = seams[min(k + 2, seams.count - 1)]
            var complete: [GesturePrefix] = []
            var nearestBlock: (edge: ClosedRange<Double>, cause: EdgeRejection)?
            // Ordinarily follow the selected prefixes. A third, already
            // measured route is only tried if neither can enter this section.
            let parents = frontier + (reserve.map { [$0] } ?? [])
            for (rank, parent) in parents.enumerated() {
                if rank == frontier.count && !complete.isEmpty { break }
                let prefix = tree[parent]
                let variants = try hands.indices.map { side -> [HandSegment] in
                    let hand = hands[side], initial = prefix.tail[side], plan = goals[side]
                    let previous = prefix.outgoing[side]
                    let transport = (start...end).contains { plan[$0].transport }
                    let coasting = repeating.indices.contains(side) &&
                        repeating[side].contains { $0.contains(clock[start]) && $0.contains(clock[end]) }
                    var choices: [PalmChoice] = transport ? [.lead, .nearSide] : [.stay, .followKeyTravel]
                    if handoffDuties(plan[end], from: clock[start]) != nil { choices.append(.shareSupport) }
                    if !plan[end].sharedSupportTargets.isEmpty { choices.append(.respondToReach) }
                    // Coasting does not displace the ordinary candidates:
                    // another finger of this hand can need a new support.
                    if coasting { choices.insert(.continueTravel, at: 0) }
                    var attack: (target: State, time: Double, turn: PalmSegment?)?
                    let mayTravel = plan[start].supportTargets.allSatisfy { $0.event.release <= clock[end] }
                    if let targeting = followingAttack[side][start], targeting >= end, !coasting,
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
                    // Offer an unmoving hand only if no other digit on that
                    // hand needs to prepare, release or press in this window.
                    if !held.isEmpty, (0..<7).allSatisfy({ previous[$0] == 0 }),
                       (start...end).allSatisfy({ i in
                           plan[i].upcoming.isEmpty &&
                           plan[i].supportTargets.map(\.event.id) == held &&
                           plan[i].targets.compactMap { $0 }.allSatisfy { $0.duty == .hold }
                       }) {
                        result.append(.init(poses: Array(repeating: initial, count: end - start + 1), outgoing: .zero))
                    }
                    for choice in choices {
                        try checkBudget()
                        let guide: PalmChoice = choice == .prepareTurn ? .lead :
                            (choice == .respondToReach ? (transport ? .lead : .stay) : choice)
                        var endArm = try palmPose(hand, plan[end], initial, at: clock[start], guide, &update)
                        if choice == .respondToReach {
                            let supporting = try coordinatedSupport(hand, plan[end], endArm, &update)
                            if supporting.x == endArm.x { continue }
                            endArm = supporting
                        }
                        var outgoing = Vars.zero
                        if choice == .prepareTurn {
                            guard let turn = attack?.turn else { continue }
                            endArm.x = turn.last
                            endArm.refreshArm(hand)
                            outgoing = turn.outgoing
                        } else if choice == .continueTravel {
                            guard let linear = PalmSegment.coasting(first: initial.x, velocity: previous, over: elapsed,
                                                                    following: clock[next] - clock[end],
                                                                    lower: hand.lower, upper: hand.upper) else { continue }
                            endArm.x = linear.last
                            endArm.refreshArm(hand)
                            outgoing = linear.outgoing
                        } else if choice == .stay {
                            // To stop, brake over the real interval rather
                            // than replacing the previous velocity outright.
                            let displacement = previous * (elapsed * 0.5)
                            for j in 0..<7 { endArm.x[j] = initial.x[j] + displacement[j] }
                            endArm.limit(hand)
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
                        guard let arm = try fitPalmCurve(hand, wanted, initial, clock: clock, start: start, end: end,
                                                        following: clock[next] - clock[end], checkBudget: checkBudget)
                        else { continue }
                        outgoing = arm.outgoing
                        // Now give each finger its own duty and freedom in
                        // the chosen palm frame; the arm track is immutable.
                        var span = [initial]
                        for i in (start + 1)...end {
                            let goal = plan[i], previous = span.last!
                            var local = arm.poses[i - start]
                            for j in 7..<27 { local.x[j] = previous.x[j] }
                            var preferred = local
                            for finger in 0..<5 where goal.targets[finger]?.followsKey != true {
                                for j in (7 + 4 * finger)..<(11 + 4 * finger) { preferred.x[j] = goal.seed.x[j] }
                            }
                            let fitted = try fingerPose(hand, goal, local, preferred, steps: 8, &update)
                            span.append(connectedFingers(from: previous, toward: fitted, over: clock[i] - clock[i - 1]))
                        }
                        if !result.contains(where: { other in
                            other.outgoing == outgoing && zip(other.poses, span).allSatisfy({ $0.x == $1.x })
                        }) {
                            result.append(.init(poses: span, outgoing: outgoing))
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
                            let travel = armCost(hand, ready.x, attack.target.x) * 1.25
                            result[i].approach = max(0, travel - until) / available
                        }
                    }
                    return result
                }
                let offsets = 1...end - start
                for left in variants[0] {
                    for right in variants[1] {
                        try checkBudget()
                        let poses = (0...end - start).map { i in sample(start + i, left.poses[i], right.poses[i]) }
                        var rejection: (edge: ClosedRange<Double>, cause: EdgeRejection)?
                        for i in offsets {
                            try checkBudget()
                            let before = poses[i - 1], after = poses[i]
                            if let cause = try evidence(before, after) {
                                rejection = (before.time...after.time, cause)
                                break
                            }
                        }
                        if let rejection {
                            // Keep the furthest genuinely reached edge for
                            // diagnosis, never its unverified receiving pose.
                            if nearestBlock == nil || rejection.edge.lowerBound > nearestBlock!.edge.lowerBound {
                                nearestBlock = rejection
                            }
                            continue
                        }
                        let form = offsets.reduce(0.0) { total, i in
                            let t = start + i
                            let cost = handFormLoss(hands[0], left.poses[i], goals[0][t]) +
                                    handFormLoss(hands[1], right.poses[i], goals[1][t])
                            return total + cost * (clock[t] - clock[t - 1])
                        }
                        complete.append(.init(parent: parent, tail: [left.poses.last!, right.poses.last!],
                                              outgoing: [left.outgoing, right.outgoing],
                                              section: Array(poses.dropFirst()),
                                              handForm: prefix.handForm + form + elapsed * (left.approach + right.approach)))
                    }
                }
            }
            complete.sort { $0.handForm < $1.handForm }
            guard let best = complete.first else {
                if let nearestBlock {
                    throw Generation.Failure.noConnectedGesture(section: clock[start]...clock[end],
                        edge: nearestBlock.edge, cause: nearestBlock.cause)
                }
                throw Generation.Failure.input("No palm segment inside calibration at \(clock[start])...\(clock[end])")
            }
            frontier = [tree.count]
            tree.append(best)
            let ahead = min(end + 1, clock.count - 1)
            let playing = hands.indices.filter { side in
                goals[side][ahead].transport || goals[side][ahead].targets.contains { $0?.active == true }
            }
            func different(_ a: GesturePrefix, _ b: GesturePrefix) -> Bool {
                a.outgoing != b.outgoing || zip(a.tail, b.tail).contains { $0.0.x != $0.1.x }
            }
            func differentPlayingPalm(_ a: GesturePrefix, _ b: GesturePrefix) -> Bool {
                playing.contains { side in
                    (0..<7).contains { j in a.tail[side].x[j] != b.tail[side].x[j] }
                }
            }
            let alternatives = complete.dropFirst().filter { different($0, best) }
            reserve = nil
            if let alternate = alternatives.first(where: { differentPlayingPalm($0, best) }) ?? alternatives.first {
                frontier.append(tree.count)
                tree.append(alternate)
                if let next = alternatives.first(where: {
                    differentPlayingPalm($0, best) && differentPlayingPalm($0, alternate)
                }) {
                    reserve = tree.count
                    tree.append(next)
                }
            }
        }
        guard var terminal = frontier.first else { throw Generation.Failure.unsupportedPose }
        var sections = [[Sample]]()
        while true {
            sections.append(tree[terminal].section)
            guard let parent = tree[terminal].parent else { break }
            terminal = parent
        }
        let path = sections.reversed().flatMap { $0 }
        guard path.count == clock.count, path.allSatisfy({ $0.values.allSatisfy(\.isFinite) }) else {
            throw Generation.Failure.input("Incomplete or nonfinite authored palm route")
        }
        return path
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

    private static func fingerTravel(_ delta: Vars, at j: Int) -> Double {
        max(PianoHandContactSolver.JointPairTravel.extent(.init(delta[j], delta[j + 1])),
            abs(delta[j + 2]), abs(delta[j + 3]))
    }

    static func allowedFingerTravel(over elapsed: Double) -> Double {
        correctionSpeed * (elapsed / 1.25)
    }

    static func connectedFingers(from a: State, toward b: State, over elapsed: Double) -> State {
        let limit = allowedFingerTravel(over: elapsed)
        let delta = b.x - a.x
        var state = b
        for j in stride(from: 7, to: 27, by: 4) {
            let extent = fingerTravel(delta, at: j)
            guard extent > limit else { continue }
            let axes = j..<(j + 4)
            func pose(_ fraction: Double) -> Vars {
                var candidate = state.x
                for i in axes { candidate[i] = a.x[i] + delta[i] * fraction }
                return candidate
            }
            let fraction = limit / extent
            let proposed = pose(fraction)
            if fingerTravel(proposed - a.x, at: j) <= limit {
                state.x = proposed
                continue
            }
            // Test the angles actually written, as subtracting them again
            // need not recover the step that was computed before rounding.
            var low = 0.0, high = fraction
            var reachable = pose(low)
            for _ in 0..<16 {
                let scale = (low + high) / 2
                let candidate = pose(scale)
                if fingerTravel(candidate - a.x, at: j) <= limit {
                    reachable = candidate
                    low = scale
                } else {
                    high = scale
                }
            }
            state.x = reachable
        }
        return state
    }

    // Intersect the scalar correction with the two adjacent velocity balls.
    // All updates start feasible. Digit range and rate constraints are convex.
    struct Window {
        let left: State, right: State
        let dl, dr: Double
        let lower, upper: Vars

        // A zero update along one axis cannot bring an already infeasible
        // finger into either velocity ball. Check all three joint groups.
        func contains(_ s: State, _ j: Int) -> Bool {
            valid(s.x, j, 2) && valid(s.x, j + 2, 1) && valid(s.x, j + 3, 1)
        }

        private func valid(_ x: Vars, _ j: Int, _ count: Int) -> Bool {
            guard (j..<(j + count)).allSatisfy({ lower[$0] <= x[$0] && x[$0] <= upper[$0] }) else {
                return false
            }
            func reaches(_ end: State, _ dt: Double) -> Bool {
                let radius = correctionSpeed * dt
                let u = x[j] - end.x[j]
                if count == 1 { return abs(u) <= radius }
                let v = x[j + 1] - end.x[j + 1]
                return hypot(u, v) <= radius
            }
            return reaches(left, dl) && reaches(right, dr)
        }

        @inline(__always) private func cap(
            _ x: Vars, _ delta: Vars, _ start: Int, _ n: Int
        ) -> Double {
            var u = 1.0
            var a = 0.0
            for j in start..<(start + n) {
                a += delta[j] * delta[j]
                if delta[j] > 0 { u = min(u, (upper[j] - x[j]) / delta[j]) }
                if delta[j] < 0 { u = min(u, (lower[j] - x[j]) / delta[j]) }
            }
            if a < 1e-22 { return 0 }
            func restrict(_ neighbor: State, _ radius: Double) {
                var b = 0.0
                var c = -radius * radius
                for j in start..<(start + n) {
                    let r = x[j] - neighbor.x[j]
                    b += delta[j] * r
                    c += r * r
                }
                if a * u * u + 2 * b * u + c > 0 {
                    u = min(u, (sqrt(max(0, b * b - a * min(0, c))) - b) / a)
                }
            }
            restrict(left, correctionSpeed * dl)
            restrict(right, correctionSpeed * dr)
            return max(0, u)
        }
        func apply(_ s: inout State, _ d: Vars, _ j: Int) {
            move(&s.x, d, j, 2)
            move(&s.x, d, j + 2, 1)
            move(&s.x, d, j + 3, 1)
        }

        // MCP, PIP and DIP have separate speed bounds. If one rounded
        // projection steps outside, shrink that group alone, not its peers.
        private func move(_ x: inout Vars, _ d: Vars, _ j: Int, _ count: Int) {
            let start = x
            var step = d
            // A fully bent MCP may still vary its spread (and vice versa).
            for k in j..<(j + count) where (x[k] == upper[k] && step[k] > 0) || (x[k] == lower[k] && step[k] < 0) {
                step[k] = 0
            }
            let fraction = cap(x, step, j, count)
            for k in j..<(j + count) {
                x[k] = clamp(x[k] + step[k] * fraction, lower[k], upper[k])
            }
            guard !valid(x, j, count), valid(start, j, count) else { return }
            var rejected = x
            x = start
            for _ in 0...Double.significandBitCount {
                var m = x
                for k in j..<(j + count) { m[k] = (x[k] + rejected[k]) * 0.5 }
                if m == x || m == rejected { break }
                if valid(m, j, count) { x = m } else { rejected = m }
            }
        }
    }

    private static func spreadLimit(_ bend: Double) -> Double { 0.014 + 0.060 * min(0.6, abs(bend)) }

    static let correctionSpeed = 11.85

    /// Check every interval against the complete proposed positions, including
    /// transitions between two differently solved supports and corrected knots.
    static func canConnect(_ hands: [Hand], from x: [Double], to y: [Double], elapsed: Double) -> Bool {
        guard elapsed.isFinite, elapsed > 0, hands.count == 2, x.count == 54, y.count == 54,
              x.allSatisfy(\.isFinite), y.allSatisfy(\.isFinite) else { return false }
        for (side, h) in hands.enumerated() {
            var u = State(), v = State()
            for j in 0 ..< 27 {
                u.x[j] = x[27 * side + j]
                v.x[j] = y[27 * side + j]
            }
            guard canConnect(h, u, v, elapsed) else { return false }
        }
        return true
    }

    static func canConnect(_ h: Hand, _ u: State, _ v: State, _ elapsed: Double) -> Bool {
        let dt = elapsed / 1.25
        guard dt > 0, armCost(h, u.x, v.x) <= dt, wristRate(h, u.x, v.x, dt).upper <= 6 else { return false }
        let d = v.x - u.x
        for j in stride(from: 7, to: 27, by: 4) {
            guard fingerTravel(d, at: j) <= allowedFingerTravel(over: elapsed) else { return false }
        }
        return true
    }

    // Speed in world space and decoded local joints must both be bounded.
    // Bound the wrist's deviation from its secant using the maximum sum
    // of both arcs' accelerations; joint angle increments bound local rates.
    static func armCost(_ h: Hand, _ x: Vars, _ y: Vars) -> Double {
        let a = ArmFrame(h, x)
        let b = ArmFrame(h, y)
        func angle(_ p: Q, _ q: Q) -> Double {
            let d = q * p.inverse
            return 2 * atan2(simd_length(d.imag), abs(d.real))
        }
        let ra = angle(a.qA, b.qA)
        let rb = angle(a.qB, b.qB)
        let rw = angle(a.qH, b.qH)
        let extra = 0.5 * (h.l1 * ra * ra + h.l2 * rb * rb)
        let d = y - x
        return max(
            (simd_distance(a.wrist, b.wrist) + extra) / 2.4,
            max(ra, rb, rw, hypot(d[3], d[4]), hypot(d[5], d[6])) / 5.85)
    }
}

extension RecitalNativeMotionGeneration.Engine {
    /// Calibrates the reduced event model from the same immutable native material and anatomical rig as Engine.
    /// No stage, note, key, pose, or motion is authored here. The reduced rays are search-only.
    nonisolated func eventHands() throws -> [RecitalEventMotion.Hand] {
        typealias V = SIMD3<Double>
        typealias E = RecitalEventMotion
        let invalid = RecitalNativeMotionGeneration.Failure.input("Event hand calibration does not match the native rig")
        let neutral = try kinematics.pose(values: Array(repeating: 0, count: parameters.count), points: [])
            .worldMatrices
        let stage = rig.modelToContact
        let stageWorlds = neutral.map { stage * $0 }
        let restSkin = try rig.skin.deform(rig.rest).flatMap(\.positions).map(V.init)
        func xyz(_ p: SIMD4<Double>) -> V { .init(p.x, p.y, p.z) }
        func axis(_ p: V) throws -> V {
            let length = simd_length(p)
            guard length.isFinite && length > 0 else { throw invalid }
            return p / length
        }

        // Engine builds these two ordered arrays together; a parameter name and its
        // existing kinematics index identify the same semantic joint, not a second hierarchy.
        guard parameters.count == kinematics.rotations.count else { throw invalid }
        var semanticIndex = [String: Int]()
        for (parameter, rotation) in zip(parameters, kinematics.rotations) {
            if let prev = semanticIndex.updateValue(rotation.joint, forKey: parameter.joint), prev != rotation.joint {
                throw invalid
            }
        }
        func indices(_ paths: [String]) throws -> [Int] {
            try paths.map { path in
                guard let i = semanticIndex[path] else { throw invalid }
                return i
            }
        }
        func ray(_ point: PianoHandKinematics.MaterialPoint, _ joints: [Int], _ pivots: [V]) throws -> E.Ray? {
            var a = V.zero
            var b = V.zero
            var c = V.zero
            var w = V.zero
            for influence in point.influences where influence.weight > 0 {
                guard let j = joints.firstIndex(of: influence.joint) else { return nil }
                guard influence.localPosition.w == 1 else { throw invalid }
                let offset =
                    (xyz(stageWorlds[influence.joint] * influence.localPosition) - pivots[j]) * influence.weight
                w[j] += influence.weight
                if j == 0 { a += offset } else if j == 1 { b += offset } else { c += offset }
            }
            guard point.cmcCorrection == nil, abs(w.sum() - 1) < 0.000001 else { throw invalid }
            return E.Ray(proximal: a, middle: b, tip: c, weights: w)
        }

        let sides = RecitalSkinSurface.Hand.allCases
        let laneCount = 27
        guard parameters.count == sides.count * laneCount else { throw invalid }
        return try sides.enumerated().map { handIndex, side in
            let chain = rig.semantics.chain(side)
            let expected =
                [chain.arm[0], chain.arm[0], chain.arm[0], chain.arm[1], chain.arm[1], chain.arm[2], chain.arm[2]]
                + chain.digits.flatMap { digit in
                    let last = Array(digit.suffix(3))
                    return [last[0], last[0], last[1], last[2]]
                }
            let scopeStart = handIndex * laneCount
            let scope = Array(parameters[scopeStart..<scopeStart + laneCount])
            // Arm then flex, spread, PIP, DIP for each digit are the event solver's lane order.
            guard scope.map(\.joint) == expected else { throw invalid }
            var lower = E.Vars.zero
            var upper = E.Vars.zero
            var directions = [V]()
            for i in 0..<laneCount {
                let parameter = scope[i]
                let rotation = kinematics.rotations[scopeStart + i]
                guard parameter.axis == rotation.axis, parameter.range == rotation.range else { throw invalid }
                lower[i] = parameter.range.lowerBound
                upper[i] = parameter.range.upperBound
                directions.append(try axis(xyz(stageWorlds[rotation.joint] * SIMD4(rotation.axis, 0))))
            }
            let armIndices = try indices(chain.arm)
            let arm = armIndices.map { xyz(stageWorlds[$0].columns.3) }
            let sideParts = rig.skin.parts.indices.filter { rig.skin.parts[$0].hand == side }
            let digits = try chain.digits.enumerated().map { finger, chain -> E.Digit in
                let joints = try indices(Array(chain.suffix(3)))
                let pivots = joints.map { xyz(stageWorlds[$0].columns.3) }
                let i = 7 + 4 * finger
                let axes = [directions[i], directions[i + 2], directions[i + 3]]
                guard let pad = pads.first(where: { $0.hand == side && $0.finger == finger + 1 }),
                    !pad.material.isEmpty
                else { throw invalid }
                var mark = V(repeating: .infinity)
                let padRays = try pad.material.map { point -> E.Ray in
                    guard let sample = try ray(point, joints, pivots) else {
                        throw RecitalNativeMotionGeneration.Failure.input("Pad uses a joint outside its digit: \(side) \(finger + 1)")
                    }
                    return sample
                }
                let vertices = padRays.map { r -> E.PadVertex in
                    let p = (pivots[1] * r.weights.y + r.middle) + (pivots[2] * r.weights.z + r.tip)
                        + (pivots[0] * r.weights.x + r.proximal)
                    if p.y < mark.y { mark = p }
                    return E.PadVertex(a: r.middle, b: r.tip, wa: r.weights.y, wb: r.weights.z,
                                       proximal: r.proximal, proximalWeight: r.weights.x)
                }
                var edges = [E.Ray]()
                for p in sideParts {
                    let start = partOffsets[p]
                    let stop = start + rig.skin.parts[p].positions.count
                    for point in materials[start..<stop] {
                        if let r = try ray(point, joints, pivots) { edges.append(r) }
                    }
                }
                guard edges.count >= vertices.count else { throw invalid }
                let arch = finger == 0 ? nil : E.FingerMaterialArch(pivots: pivots, skin: edges, padSkin: padRays)
                return E.Digit(edges: edges, pivots: pivots, axes: axes, vertices: vertices, restMark: mark, arch: arch)
            }
            let palmPoints = sideParts.flatMap { part -> [V] in
                let first = partOffsets[part]
                let end = first + rig.skin.parts[part].positions.count
                return (first..<end).compactMap { index in
                    let palmWeight = materials[index].influences.reduce(0.0) {
                        $0 + ($1.joint == armIndices[2] ? $1.weight : 0)
                    }
                    return palmWeight > 0.60 ? restSkin[index] : nil
                }
            }
            let form = try E.PlayingHandForm(wrist: arm[2],
                knuckles: digits.dropFirst().map { $0.pivots[0] }, palm: palmPoints)
            return E.Hand(
                left: side == .left, form: form, shoulder: arm[0], elbow: arm[1], wrist: arm[2],
                l1: simd_distance(arm[0], arm[1]), l2: simd_distance(arm[1], arm[2]),
                digits: digits, axes: Array(directions.prefix(6)), lower: lower, upper: upper)
        }
    }
}

extension RecitalEventMotion {
    // 空闲指可在前音持键时预备；仍在按下或回升的同一指不作为预备目标。
    struct Preparation {
        let event: Event
        let before: Double
        let readyKeyPoint: V
        let readyWrist: V
    }

    static func preparation(_ events: [Event], hand: Hand, at end: Sample, ready: Set<String>) -> [Preparation] {
        let side = hand.left ? 0 : 1
        let notes = events.filter { ($0.hand == .left) == hand.left }
        let q = preparationState(hand, end, side: side)
        return notes.filter { $0.start == end.time && ready.contains($0.id) }.compactMap { e in
            let point = q.forward(hand, e.finger - 1).samples(hand.digits[e.finger - 1], -down).0
            guard let endBound = preparationStart(e, events: notes) else { return nil }
            return Preparation(event: e, before: endBound, readyKeyPoint: point, readyWrist: q.p)
        }
    }

    static func preparationStart(_ event: Event, events: [Event]) -> Double? {
        let previousEnd = events.lazy.filter {
            $0.hand == event.hand && $0.finger == event.finger && $0.start < event.start
        }.map(\.end).max()
        let time = max(event.start - approachHorizon, previousEnd ?? 0)
        return time < event.start ? time : nil
    }

    static func preparationState(_ hand: Hand, _ sample: Sample, side: Int) -> State {
        var state = State()
        for j in 0..<27 { state.x[j] = sample.values[27 * side + j] }
        state.refreshArm(hand)
        return state
    }

    // 候选不改击键表。已按指尽量维持原指腹点，实际有限键面和双手净空仍由原生复核。
    static func preparedSample(_ frame: Sample, left: Sample, right: Sample, hand: Hand,
                               events: [Event], guides: [Preparation], wrist: Bool) -> Sample? {
        let t = frame.time
        let side = hand.left ? 0 : 1
        guard left.time < t, t < right.time, let start = guides.map(\.before).min(),
              let end = guides.first?.event.start, start < t, t < end else { return nil }
        let occupied = events.filter { ($0.hand == .left) == hand.left && $0.start <= t && t <= $0.end }
        let allGoals = guides.filter { guide in
            guide.before < t && !occupied.contains { $0.finger == guide.event.finger }
        }
        guard !allGoals.isEmpty else { return nil }
        let original = preparationState(hand, frame, side: side)
        let a = preparationState(hand, left, side: side)
        let b = preparationState(hand, right, side: side)
        let window = Window(left: a, right: b, dl: (t - left.time) / 1.25, dr: (right.time - t) / 1.25,
                            lower: hand.lower, upper: hand.upper)
        var s = original
        var update = Update()
        for _ in 0..<8 {
            update.reset(.zero)
            let arm = ArmFrame(hand, s.x)
            // 两种候选复用同一个拟合器；固定腕位时只更新相应空闲指。
            for axis in [keyAxis, -down, V(0, 0, 1)] where wrist {
                let target = allGoals[0].readyWrist
                let u = (t - start) / (end - start)
                let leverage = smooth(u)
                let point = original.p + (target - original.p) * leverage
                update.add(arm.jacobian(hand, s.p, axis), simd_dot(point - s.p, axis), 0.013, 0)
            }
            for f in 0..<5 {
                let d = hand.digits[f]
                let p = s.forward(hand, f)
                let current = p.samples(d, -down)
                let base = original.forward(hand, f).samples(d, -down).0
                let coming = allGoals.first { $0.event.finger == f + 1 }
                let isHeld = occupied.contains { $0.finger == f + 1 }
                if !wrist && coming == nil { continue }
                var target = base
                if let coming {
                    let progress = smooth((t - coming.before) / (end - coming.before))
                    target = base + (coming.readyKeyPoint - base) * progress
                    // 只预备横向位置，不提前向下一颗键下沉。
                    target.y = max(base.y, coming.readyKeyPoint.y)
                }
                for axis in [keyAxis, -down, V(0, 0, 1)] {
                    var row = wrist ? arm.jacobian(hand, current.0, axis) : Vars.zero
                    let j = 7 + 4 * f
                    row[j] = simd_dot(simd_cross(p.flex0, current.0 - p.a), axis)
                    row[j + 1] = simd_dot(simd_cross(p.spread, current.0 - p.a), axis)
                    row[j + 2] = simd_dot(simd_cross(p.flex1, current.pip), axis)
                    row[j + 3] = simd_dot(simd_cross(p.flex2, current.2), axis)
                    let tolerance = isHeld ? 0.00009 : coming == nil ? 0.009 : 0.0010
                    update.add(row, simd_dot(target - current.0, axis), tolerance, f)
                }
            }
            let step = update.step(hand, s) * 0.75
            if wrist {
                for j in 0..<7 { s.x[j] += step[j] }
                s.limit(hand)
            }
            for f in 0..<5 where wrist || allGoals.contains(where: { $0.event.finger == f + 1 }) {
                window.apply(&s, step, 7 + 4 * f)
            }
        }
        var x = frame.values
        for j in 0..<27 { x[27 * side + j] = s.x[j] }
        return x == frame.values ? nil : .init(time: t, values: x)
    }
}
