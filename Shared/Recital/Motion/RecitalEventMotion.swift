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
    private static let wristSpeedMetersPerSecond = 2.4
    static let armTimeMargin = 1.25
    static let maximumArmAngularRate = 5.85
    typealias Generation = RecitalNativeMotionGeneration
    typealias Event = Generation.Event

    struct Sample: Sendable {
        let time: Double
        let values: [Double]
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

    private static func fingerLane(_ event: Event) -> Int {
        (event.hand == .left ? 0 : 5) + event.finger - 1
    }

    // A schedule with an exact same-key rearm still has two mechanical strokes.
    // The usual native interpolation, cap and surface reviews certify them separately.
    static func validateFingerTransfers(_ events: [Event]) throws {
        var previous = [(midi: Int, end: Double)?](repeating: nil, count: 10)
        for event in events {
            let slot = fingerLane(event)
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

    enum EdgeRejection: String, Error, Equatable {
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
        let keys = geometry.keys.map(RecitalMotionKey.init)
        let caps = try keyboard.keys.map(ContactCap.init)
        try validateFingerTransfers(request.events)
        // Restrict only the returned range. The surrounding music still
        // determines how both hands reach and leave the requested passage.
        let clock = try times(request.events, within: 0...duration)
        let depths = clock.map { request.keyMotion.keyDepths(at: $0) }
        let decks = try PassiveKeyDeck.frames(keyboard, depths: depths, checkBudget: checkBudget)
        let retaps = sharedRearms(request.events)
        let goals = try hands.map { hand in
            let guide = try supportGuide(for: hand, keys: keys, events: request.events)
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
        evidence: SegmentEvidence, pressureEnding: PressureEnding? = nil, checkBudget: () throws -> Void
    ) throws -> [Sample] {
        let score = try gestureScore(hands, request: request, geometry: geometry, keyboard: keyboard,
                                     duration: duration, spreadIDs: spreadIDs, spread: spread, checkBudget: checkBudget)
        let path = try author(hands, score.goals, score.clock, repeating: score.repeating,
                              evidence: evidence, pressureEnding: pressureEnding, checkBudget: checkBudget)
        return path.filter { request.window.contains($0.time) }
    }

    static func supportGuide(for hand: Hand, keys: [RecitalMotionKey], events: [Event]) -> RecitalHandBearing {
        let lateralReach = hand.digits.enumerated().map { finger, digit in
            let ray = digit.restMark - digit.pivots[0]
            let joint = 8 + finger * 4
            let maximum = min(abs(hand.lower[joint]), abs(hand.upper[joint]))
            return max(0.004, abs(ray.z) * sin(maximum) * 0.67)
        }
        let calibration = RecitalHandBearing.Calibration(
            restOffsets: hand.digits.map { $0.restMark - hand.wrist },
            relaxedWrist: hand.wrist + V(hand.left ? 0.046 : -0.046, 0.02, 0.068),
            naturalSpan: abs(hand.digits[1].pivots[0].x - hand.digits[4].pivots[0].x),
            lateralReach: lateralReach,
            guideSpeed: max((hand.l1 + hand.l2) * 0.21 / approachHorizon, 1.18)
        )
        return .init(notes: events.filter { ($0.hand == .left) == hand.left }, keys: keys,
                     calibration: calibration, timing: .init(approachHorizon: approachHorizon,
                         releaseHorizon: releaseHorizon, wristSpeed: wristSpeedMetersPerSecond, armTimeMargin: armTimeMargin))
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
            let bonePlane = simd_cross(lengthAxis, across)
            let up = simd_dot(bonePlane, -down) >= 0 ? bonePlane : -bonePlane

            struct Patch {
                var coordinates = SIMD2<Double>.zero
                var count = 0
                var low = Double.infinity
                var high = -Double.infinity

                mutating func include(_ u: Double, _ v: Double, _ height: Double) {
                    coordinates += .init(u, v)
                    count += 1
                    low = min(low, height)
                    high = max(high, height)
                }

                var center: V {
                    let xy = coordinates / Double(count)
                    return .init(xy.x, xy.y, (low + high) / 2)
                }
            }

            // Estimate the plane from actual covered patches, not from skin
            // assumed to exist at a desired point. Use one middle-of-thickness
            // sample per patch so a dense mesh edge cannot steer the wrist.
            let divisions = 8
            var patches = [Int: Patch]()
            for point in palm {
                let local = point - wrist
                let u = simd_dot(local, lengthAxis)
                let v = simd_dot(local, across)
                let along = u / length
                let acrossPalm = v / width + 0.5
                guard 0.14 < along, along < 0.86, 0.02 < acrossPalm, acrossPalm < 0.98 else { continue }
                let row = Int(along * Double(divisions))
                let col = Int(acrossPalm * Double(divisions))
                patches[row * divisions + col, default: Patch()].include(u, v, simd_dot(local, up))
            }
            let centers = patches.keys.sorted().map { patches[$0]!.center }
            guard centers.count >= 6 else {
                throw Generation.Failure.input("Native hand has no supported palm surface")
            }
            let midpoint = centers.reduce(.zero, +) / Double(centers.count)
            var xx = 0.0, xy = 0.0, yy = 0.0, xh = 0.0, yh = 0.0
            for center in centers {
                let p = center - midpoint
                xx += p.x * p.x
                xy += p.x * p.y
                yy += p.y * p.y
                xh += p.x * p.z
                yh += p.y * p.z
            }
            let determinant = xx * yy - xy * xy
            guard determinant > 0, determinant.isFinite else {
                throw Generation.Failure.input("Native hand palm surface is degenerate")
            }
            let forwardSlope = (yy * xh - xy * yh) / determinant
            let sidewaysSlope = (xx * yh - xy * xh) / determinant
            let fittedNormal = simd_normalize(up - forwardSlope * lengthAxis - sidewaysSlope * across)
            let inPlane = lengthAxis - fittedNormal * simd_dot(lengthAxis, fittedNormal)
            guard simd_length_squared(inPlane) > 0 else {
                throw Generation.Failure.input("Native hand palm surface is degenerate")
            }
            normal = fittedNormal
            forward = simd_normalize(inPlane)
            palmLength = simd_dot(offset, forward)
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

        func present(_ hand: Hand, _ arm: ArmFrame, _ goal: Goal, _ desired: V?, _ update: inout PalmUpdate) {
            let n = boardNormal(goal)
            let axes = [keyAxis, -down, V(0, 0, 1)]
            let upright = arm.qH.act(normal) * palmLength
            let heading = arm.qH.act(forward) * palmLength
            func steer(_ current: V, _ target: V, axes: [V], flexibility: Double) {
                for axis in axes {
                    let gradient = arm.jacobian(hand, arm.wrist + current, axis) - arm.jacobian(hand, arm.wrist, axis)
                    update.add(gradient, simd_dot(target - current, axis), flexibility)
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
    static func smooth(_ x: Double) -> Double {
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
        /// A returning digit may leave its old cap, but not through the body of a neighboring key.
        func returningClearance(
            _ digit: Digit, over deck: PassiveKeyDeck, excluding midi: Int
        ) throws -> (point: V, tip: V, middle: V, distance: Double, direction: V)? {
            let base = simd_double3x3(q0), middle = simd_double3x3(q1), distal = simd_double3x3(q2)
            let skin = digit.edges.map { ray in
                (a * ray.weights.x + base * ray.proximal)
                    + (b * ray.weights.y + middle * ray.middle)
                    + (c * ray.weights.z + distal * ray.tip)
            }
            guard let exit = try deck.returnExit(skin, excluding: midi) else { return nil }
            let ray = digit.edges[exit.point]
            let tip = distal * ray.tip
            return (skin[exit.point], tip, (c - b) * ray.weights.z + middle * ray.middle + tip,
                    exit.distance, exit.direction)
        }

        func passiveClearance(_ digit: Digit, over deck: PassiveKeyDeck) throws
            -> (hit: V, tip: V, pip: V, lift: Double, gradient: V)?
        {
            let base = simd_double3x3(q0), middle = simd_double3x3(q1), distal = simd_double3x3(q2)
            let pad = digit.vertices.map { $0.point(a, b, c, base, middle, distal) }
            // A low point over a white key does not represent material higher
            // up the same pad when it also overlaps an adjacent raised cap.
            guard let contact = try deck.clearance(of: pad, preferred: 0.006) else { return nil }
            let point = pad[contact.point], vertex = digit.vertices[contact.point]
            return (point, distal * vertex.b, vertex.middleLever(at: point, root: a, mid: b, baseRotation: base),
                    contact.lift, contact.gradient)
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
        func digitAngles(_ finger: Int) -> FingerAngles {
            let first = 7 + 4 * finger
            return .init(x[first], x[first + 1], x[first + 2], x[first + 3])
        }
        mutating func setDigitAngles(_ angles: FingerAngles, for finger: Int) {
            let first = 7 + 4 * finger
            for axis in 0..<4 { x[first + axis] = angles[axis] }
        }
        func forward(_ hand: Hand, _ finger: Int) -> FingerPose {
            forward(hand, finger, angles: digitAngles(finger))
        }
        func forward(_ h: Hand, _ f: Int, angles: FingerAngles) -> FingerPose {
            let d = h.digits[f]
            let a = p + q.act(d.pivots[0] - h.wrist)
            let bend = q * Q(angle: angles[0], axis: d.axes[0])
            let q0 = bend * Q(angle: angles[1], axis: down)
            let b = a + q0.act(d.pivots[1] - d.pivots[0])
            let q1 = q0 * Q(angle: angles[2], axis: d.axes[1])
            let c = b + q1.act(d.pivots[2] - d.pivots[1])
            let q2 = q1 * Q(angle: angles[3], axis: d.axes[2])
            return .init(
                a: a, b: b, c: c, q0: q0, q1: q1, q2: q2,
                flex0: q.act(d.axes[0]), spread: bend.act(down),
                flex1: q0.act(d.axes[1]), flex2: q1.act(d.axes[2]))
        }
        mutating func limit(_ h: Hand) {
            for k in 7..<27 { x[k] = clamp(x[k], h.lower[k], h.upper[k]) }
            limitArm(h)
        }
        mutating func limitArm(_ h: Hand) {
            for k in 0..<7 { x[k] = clamp(x[k], h.lower[k], h.upper[k]) }
            refreshArm(h)
        }
        mutating func refreshArm(_ h: Hand) {
            let arm = ArmFrame(h, x)
            p = arm.wrist
            q = arm.qH
        }
    }
    struct PalmUpdate {
        private var system = RecitalMotionLeastSquares(scales: SIMD8(0.085, 0.085, 0.085, 0.115, 0.095, 0.135, 0.125, 1))

        private func palmAxes(_ source: Vars) -> SIMD8<Double> {
            .init(source[0], source[1], source[2], source[3], source[4], source[5], source[6], 0)
        }

        mutating func reset(_ difference: Vars) {
            system.reset(toward: palmAxes(difference))
        }

        mutating func add(_ gradient: Vars, _ residual: Double, _ tolerance: Double) {
            system.add(palmAxes(gradient), residual, tolerance)
        }

        func step(_ hand: Hand, _ state: State) -> SIMD8<Double> {
            system.step(at: palmAxes(state.x), lower: palmAxes(hand.lower), upper: palmAxes(hand.upper))
        }
    }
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
        let key: RecitalMotionKey
        let cap: ContactCap
        let turn: Q
        let weight: Double
        let center, normal: V
        let phase: Double
        let duty: Event.HandDuty
        let followsRearm: Bool
        var keyDepth: Float = 0
        var closesProtectedHold = false
        var active: Bool { duty.requiresContact }
        var bearsKey: Bool { active || closesProtectedHold }
        var followsKey: Bool { bearsKey || followsRearm }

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
        var resting: [RecitalPianoContactSurface.PosedKey] = []
        var moving: [Int: RecitalPianoContactSurface.PosedKey] = [:]

        static func frames(_ keyboard: RecitalPianoContactSurface, depths: [[Float]],
                           checkBudget: () throws -> Void) throws -> [Self] {
            let resting = try keyboard.keys.map { try keyboard.posedKey(midi: $0.midi, depth: 0) }
            var byDepth = Array(repeating: [Float: RecitalPianoContactSurface.PosedKey](), count: resting.count)
            return try depths.map { depthsAtKnot in
                try checkBudget()
                var moving: [Int: RecitalPianoContactSurface.PosedKey] = [:]
                for (i, depth) in depthsAtKnot.enumerated() where depth > 0 {
                    if let key = byDepth[i][depth] {
                        moving[i] = key
                    } else {
                        let key = try keyboard.posedKey(midi: keyboard.keys[i].midi, depth: depth)
                        byDepth[i][depth] = key
                        moving[i] = key
                    }
                }
                return .init(resting: resting, moving: moving)
            }
        }

        func returnExit(_ skin: [V], excluding midi: Int) throws -> (point: Int, distance: Double, direction: V)? {
            guard let first = skin.first else { return nil }
            var lower = first, upper = first
            for point in skin.dropFirst() {
                lower = simd_min(lower, point)
                upper = simd_max(upper, point)
            }
            var worst: (point: Int, distance: Double, direction: V)?
            for (index, original) in resting.enumerated() where original.midi != midi {
                let body = (moving[index] ?? original).surface
                guard (0..<3).allSatisfy({ lower[$0] <= body.maximum[$0] && body.minimum[$0] <= upper[$0] })
                else { continue }
                for (i, point) in skin.enumerated() where (0..<3).allSatisfy({
                    body.minimum[$0] <= point[$0] && point[$0] <= body.maximum[$0]
                }) {
                    let exit = try body.signedDistance(to: point)
                    // Do not offer a path out through the underside of the key.
                    guard exit.isInside, exit.gradient.y >= 0 else { continue }
                    if -exit.signedDistanceMeters > (worst?.distance ?? 0) {
                        worst = (i, -exit.signedDistanceMeters, exit.gradient)
                    }
                }
            }
            return worst
        }

        func clearance(of pad: [V], preferred: Double) throws -> (point: Int, lift: Double, gradient: V)? {
            guard let first = pad.first else { return nil }
            var lower = first, upper = first
            for point in pad.dropFirst() {
                lower = simd_min(lower, point)
                upper = simd_max(upper, point)
            }
            var largest: (point: Int, lift: Double, gradient: V)?
            for (key, original) in resting.enumerated() {
                let cap = (moving[key] ?? original).cap
                let top = cap.maximum.y + preferred
                guard lower.y < top, upper.x >= cap.minimum.x, lower.x <= cap.maximum.x,
                      upper.z >= cap.minimum.z, lower.z <= cap.maximum.z else { continue }
                for (i, point) in pad.enumerated() where point.y < top {
                    guard let surface = try cap.verticalContact(at: point) else { continue }
                    let lift = preferred - surface.signedVerticalGapMeters
                    if lift > (largest?.lift ?? 0) { largest = (i, lift, surface.gradient) }
                }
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
        var contestedBearing = false
        var catchingUp = false
        var upcoming: [Target] = []
        var deck = PassiveKeyDeck()

        var supportTargets: [Target] { targets.compactMap { $0?.active == true ? $0 : nil } }
        var needsTravel: Bool { transport || catchingUp }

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

    /// A return can be shared only when the consecutive strokes of the
    /// physical key are also consecutive duties of the same finger.
    static func sharedRearms(_ events: [Event]) -> [String: String] {
        var result: [String: String] = [:]
        var priorKey: [Int: Event] = [:]
        var priorFinger = [String?](repeating: nil, count: 10)
        for next in events {
            let lane = fingerLane(next)
            let previousKey = priorKey.updateValue(next, forKey: next.midi)
            let previousFinger = priorFinger[lane]
            priorFinger[lane] = next.id
            guard let prior = previousKey, prior.id == previousFinger else { continue }
            let free = next.start - prior.end
            if free >= 0, free < min(prior.end - prior.release, next.strike - next.start) {
                result[prior.id] = next.id
            }
        }
        return result
    }

    private static func goals(
        _ h: Hand, _ keys: [RecitalMotionKey], _ caps: [ContactCap], _ events: [Event], _ times: [Double], _ depths: [[Float]],
        _ spreadIDs: Set<String>, _ spread: Double, retaps: [String: String], bearing: [RecitalHandBearing.Sample],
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
            let phrase = bearing[i]
            var primary = i > 0 && bearing[i - 1].catchingUp && !phrase.catchingUp && phrase.bearingInterval != nil
            var targets = [Target?](repeating: nil, count: 5)
            var seed = State()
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
                                        followsRearm: followsRearm, keyDepth: depth,
                                        closesProtectedHold: phrase.contestedBearing && duty.closesHeldEdge)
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
                contestedBearing: phrase.contestedBearing, catchingUp: phrase.catchingUp,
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

    struct RouteProposal: Sendable {
        enum Kind: String, Sendable {
            case ordinary, supportOnly, continuingSupport, mechanicalPressure, carryingPressure
        }

        let id: Int
        let parentID: Int?
        let section: Int
        let kind: Kind
        let poses: [Sample]
    }

    enum RouteObservation: Sendable {
        case proposed(RouteProposal)
        case attempted(Int)
        case rejected(id: Int, edge: Int, cause: EdgeRejection)
        case admitted(Int)
        case retained(frontier: [Int], reserve: Int?)
        case selected([Int])
    }

    typealias PressureEnding = (_ event: Event, _ source: [Sample]) throws -> Sample?

    private struct GesturePair {
        let parent: Int
        let left, right: HandSegment
        let proposalID: Int?
    }

    private struct GesturePrefix {
        let parent: Int?
        let tail: [State]
        let outgoing: [Vars]
        let section: [Sample]
        let supportLoss: SupportLoss
        let handForm: Double
        let proposalID: Int?
    }

    /// Select an entire connected prefix. Native rejection is a broken link,
    /// not a reason to bend a finger harder or move a previously chosen wrist.
    static func author(
        _ hands: [Hand], _ goals: [[Goal]], _ clock: [Double], repeating: [[ClosedRange<Double>]] = [],
        continuing initial: Sample? = nil, evidence: SegmentEvidence, pressureEnding: PressureEnding? = nil,
        observeRoute: ((RouteObservation) throws -> Void)? = nil, checkBudget: () throws -> Void
    ) throws -> [Sample] {
        var update = PalmUpdate()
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
        let handsByScore = hands.indices.map { side in
            HandGesture(hand: hands[side], plan: goals[side], clock: clock,
                        repeating: repeating.indices.contains(side) ? repeating[side] : [])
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
            rest = try handsByScore.map { try $0.initialPose(update: &update) }
        }
        var tree = [GesturePrefix(parent: nil, tail: rest, outgoing: [.zero, .zero],
                                  section: [sample(0, rest[0], rest[1])], supportLoss: .init(), handForm: 0, proposalID: nil)]
        var frontier = [0]
        var reserve: Int?
        var nextProposalID = 0
        for k in seams.indices.dropLast() {
            try checkBudget()
            let start = seams[k], end = seams[k + 1], elapsed = clock[end] - clock[start]
            let next = seams[min(k + 2, seams.count - 1)]
            var complete: [GesturePrefix] = []
            var nearestBlock: (edge: ClosedRange<Double>, cause: EdgeRejection)?
            var supported: [GesturePair] = []
            var retries: [(parent: Int, variants: [[HandSegment]])] = []
            let offsets = 1...end - start
            let sections = handsByScore.map { $0.section(from: start, through: end, following: next) }
            let canContinueSupport = sections.contains(where: \.retainsSupport)
            let canCarryPressure = sections.contains(where: \.canCarryPressure)
            func joinedPoses(_ left: HandSegment, _ right: HandSegment) -> [Sample] {
                (0...end - start).map { offset in sample(start + offset, left.poses[offset], right.poses[offset]) }
            }
            func propose(_ parent: Int, _ left: HandSegment, _ right: HandSegment,
                         kind: RouteProposal.Kind) throws -> GesturePair {
                if let observeRoute {
                    let proposal = RouteProposal(id: nextProposalID, parentID: tree[parent].proposalID,
                        section: k, kind: kind, poses: joinedPoses(left, right))
                    nextProposalID += 1
                    try observeRoute(.proposed(proposal))
                    return .init(parent: parent, left: left, right: right, proposalID: proposal.id)
                }
                return .init(parent: parent, left: left, right: right, proposalID: nil)
            }
            func admit(_ pair: GesturePair) throws {
                try checkBudget()
                let (parent, left, right) = (pair.parent, pair.left, pair.right)
                let poses = joinedPoses(left, right)
                if let id = pair.proposalID { try observeRoute?(.attempted(id)) }
                for i in offsets {
                    try checkBudget()
                    let before = poses[i - 1], after = poses[i]
                    if let cause = try evidence(before, after) {
                        // Keep the last reached edge, never the unverified receiving pose.
                        if nearestBlock == nil || before.time > nearestBlock!.edge.lowerBound {
                            nearestBlock = (before.time...after.time, cause)
                        }
                        if let id = pair.proposalID { try observeRoute?(.rejected(id: id, edge: i, cause: cause)) }
                        return
                    }
                }
                let form = offsets.reduce(0.0) { total, i in
                    let t = start + i
                    let cost = sections[0].formLoss(left, at: i) + sections[1].formLoss(right, at: i)
                    return total + cost * (clock[t] - clock[t - 1])
                }
                var supportLoss = tree[parent].supportLoss
                supportLoss.accumulate(left.supportLoss)
                supportLoss.accumulate(right.supportLoss)
                complete.append(.init(parent: parent, tail: [left.poses.last!, right.poses.last!],
                    outgoing: [left.outgoing, right.outgoing], section: Array(poses.dropFirst()),
                    supportLoss: supportLoss,
                    handForm: tree[parent].handForm + form + elapsed * (left.approach + right.approach),
                    proposalID: pair.proposalID))
                if let id = pair.proposalID { try observeRoute?(.admitted(id)) }
            }
            // Ordinarily follow the selected prefixes. A third, already
            // measured route is only tried if neither can enter this section.
            let parents = frontier + (reserve.map { [$0] } ?? [])
            for (rank, parent) in parents.enumerated() {
                if rank == frontier.count && !complete.isEmpty { break }
                let prefix = tree[parent]
                let variants = try sections.indices.map { side in
                    try sections[side].alternatives(from: prefix.tail[side], incoming: prefix.outgoing[side],
                                                    update: &update, checkBudget: checkBudget)
                }
                for left in variants[0] {
                    for right in variants[1] {
                        if left.supportOnlyFallback || right.supportOnlyFallback {
                            supported.append(try propose(parent, left, right, kind: .supportOnly))
                        } else {
                            try admit(propose(parent, left, right, kind: .ordinary))
                        }
                    }
                }
                if complete.isEmpty, canContinueSupport || canCarryPressure {
                    retries.append((parent, variants))
                }
            }
            if complete.isEmpty {
                for candidate in supported { try admit(candidate) }
            }
            // While a hand is still bearing the same key, its accepted finger
            // shape can be a better reference than the neutral starting shape.
            // Try that reference on the same palms only after ordinary failure.
            if complete.isEmpty {
                var both: [GesturePair] = []
                for (parent, variants) in retries {
                    let ordinary = variants.map { $0.filter { !$0.supportOnlyFallback } }
                    let continued = try ordinary.enumerated().map { side, tracks in
                        try tracks.map { try sections[side].continuingSupport($0, checkBudget: checkBudget) }
                    }
                    for (i, left) in ordinary[0].enumerated() {
                        for (j, right) in ordinary[1].enumerated() {
                            if let a = continued[0][i] {
                                try admit(propose(parent, a, right, kind: .continuingSupport))
                                if let b = continued[1][j] {
                                    both.append(try propose(parent, a, b, kind: .continuingSupport))
                                }
                            }
                            if let b = continued[1][j] { try admit(propose(parent, left, b, kind: .continuingSupport)) }
                        }
                    }
                }
                if complete.isEmpty {
                    for candidate in both { try admit(candidate) }
                }
            }
            if complete.isEmpty, canCarryPressure {
                // Try ordinary key travel first. Only a rejected descent may
                // use part of the existing contact room to clear nearby skin.
                // Every choice is still certified as a complete two-hand path.
                for share in [0.0, 0.5, 0.75] {
                    var both: [GesturePair] = []
                    for (parent, variants) in retries {
                        let press = try sections.indices.map { side in
                            try sections[side].carryingPressure(from: tree[parent].tail[side],
                                incoming: tree[parent].outgoing[side], clearanceShare: share,
                                update: &update, checkBudget: checkBudget)
                        }
                        if let left = press[0] {
                            for right in variants[1] { try admit(propose(parent, left, right, kind: .carryingPressure)) }
                        }
                        if let right = press[1] {
                            for left in variants[0] { try admit(propose(parent, left, right, kind: .carryingPressure)) }
                            if let left = press[0] { both.append(try propose(parent, left, right, kind: .carryingPressure)) }
                        }
                    }
                    if complete.isEmpty {
                        for candidate in both { try admit(candidate) }
                    }
                    if !complete.isEmpty { break }
                }
            }
            if complete.isEmpty, canCarryPressure {
                // An endpoint can be usable even when ordinary interpolation into it is not.
                // Keep the other hand's candidate and require the same native edge proof.
                var pairedPressure: [GesturePair] = []
                for (parent, variants) in retries {
                    let phased = try sections.indices.map { side in
                        try variants[side].compactMap { track in
                            try sections[side].rephasingPressure(track, incoming: tree[parent].outgoing[side],
                                                                 checkBudget: checkBudget)
                        }
                    }
                    for left in phased[0] {
                        for right in variants[1] { try admit(propose(parent, left, right, kind: .mechanicalPressure)) }
                    }
                    for right in phased[1] {
                        for left in variants[0] { try admit(propose(parent, left, right, kind: .mechanicalPressure)) }
                        for left in phased[0] {
                            pairedPressure.append(try propose(parent, left, right, kind: .mechanicalPressure))
                        }
                    }
                }
                if complete.isEmpty {
                    for candidate in pairedPressure { try admit(candidate) }
                }
            }
            if complete.isEmpty, canCarryPressure, let pressureEnding {
                for (parent, variants) in retries {
                    guard let left = variants[0].first(where: { !$0.supportOnlyFallback }),
                          let right = variants[1].first(where: { !$0.supportOnlyFallback }) else { continue }
                    let pair = [left, right]
                    for side in sections.indices {
                        let incoming = tree[parent].outgoing[side]
                        guard (0..<7).allSatisfy({ incoming[$0] == 0 }),
                              let event = sections[side].pressureEvent, event.release > event.strike
                        else { continue }
                        try checkBudget()
                        guard let ending = try pressureEnding(event, joinedPoses(left, right)),
                              ending.time == event.strike else { continue }
                        let endPose = preparationState(hands[side], ending, side: side)
                        let previousCount = complete.count
                        for compensated in [false, true] {
                            guard let phased = try sections[side].rephasingPressure(pair[side], incoming: incoming,
                                endingAt: endPose, compensatingChord: compensated, checkBudget: checkBudget)
                            else { continue }
                            try admit(propose(parent, side == 0 ? phased : left, side == 1 ? phased : right,
                                              kind: .mechanicalPressure))
                            if complete.count != previousCount { break }
                        }
                    }
                }
            }
            complete.sort {
                ($0.supportLoss.established, $0.supportLoss.total, $0.handForm) <
                    ($1.supportLoss.established, $1.supportLoss.total, $1.handForm)
            }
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
                goals[side][ahead].needsTravel || goals[side][ahead].targets.contains { $0?.active == true }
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
            if let observeRoute {
                try observeRoute(.retained(frontier: frontier.compactMap { tree[$0].proposalID },
                                           reserve: reserve.flatMap { tree[$0].proposalID }))
            }
        }
        guard var terminal = frontier.first else { throw Generation.Failure.unsupportedPose }
        var sections = [[Sample]]()
        var selected = [Int]()
        while true {
            sections.append(tree[terminal].section)
            if let id = tree[terminal].proposalID { selected.append(id) }
            guard let parent = tree[terminal].parent else { break }
            terminal = parent
        }
        let path = sections.reversed().flatMap { $0 }
        guard path.count == clock.count, path.allSatisfy({ $0.values.allSatisfy(\.isFinite) }) else {
            throw Generation.Failure.input("Incomplete or nonfinite authored palm route")
        }
        if let observeRoute { try observeRoute(.selected(Array(selected.reversed()))) }
        return path
    }

    private static func fingerTravel(_ delta: Vars, at j: Int) -> Double {
        max(PianoHandContactSolver.JointPairTravel.extent(.init(delta[j], delta[j + 1])),
            abs(delta[j + 2]), abs(delta[j + 3]))
    }

    static func allowedFingerTravel(over elapsed: Double) -> Double {
        11.85 * (elapsed / 1.25)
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

    /// Check every interval against the complete proposed positions, including
    /// transitions between two differently solved supports.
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
        let dt = elapsed / armTimeMargin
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
            (simd_distance(a.wrist, b.wrist) + extra) / wristSpeedMetersPerSecond,
            max(ra, rb, rw, hypot(d[3], d[4]), hypot(d[5], d[6])) / maximumArmAngularRate)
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
        // A non-driven descendant has a constant transform relative to its
        // nearest driven ancestor. Express its real bind material in that
        // lane's pivot frame; native replay still deforms the original skin.
        let driven = Set(kinematics.rotations.map(\.joint))
        var closestDriver = Array<Int?>(repeating: nil, count: kinematics.joints.count)
        for (i, joint) in kinematics.joints.enumerated() {
            closestDriver[i] = driven.contains(i) ? i : joint.parent.flatMap { closestDriver[$0] }
        }

        func ray(_ point: PianoHandKinematics.MaterialPoint, _ joints: [Int], _ pivots: [V]) throws -> E.Ray? {
            var a = V.zero
            var b = V.zero
            var c = V.zero
            var w = V.zero
            for influence in point.influences where influence.weight > 0 {
                guard let owner = closestDriver[influence.joint],
                      let j = joints.firstIndex(of: owner) else { return nil }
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
            let sideParts = rig.skin.parts.indices.filter { rig.skin.parts[$0].hand == side && rig.isContactSkin(rig.skin.parts[$0]) }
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
    static func preparationState(_ hand: Hand, _ sample: Sample, side: Int) -> State {
        var state = State()
        for j in 0..<27 { state.x[j] = sample.values[27 * side + j] }
        state.refreshArm(hand)
        return state
    }
}
