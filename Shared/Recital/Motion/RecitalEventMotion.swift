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

    /// Lift a released finger along a single arc. The four free axes follow the
    /// anchors; one bend coefficient fits the measured pad height along the path.
    /// The caller rechecks every edge, rate and posed surface before admission.
    static func clearReleasedDigit(
        _ frames: [Sample], hands: [Hand], events: [Event], key: Int, owns: (Event) -> Bool
    ) -> [Sample]? {
        guard let a = frames.first, let b = frames.last, (3...strokeDivisions + 2).contains(frames.count),
              frames.allSatisfy({ $0.values.count == 54 }),
              zip(frames, frames.dropFirst()).allSatisfy({ $0.time < $1.time }) else { return nil }
        let departing = events.filter { $0.end == a.time && $0.midi == key }
        guard departing.count == 1, let exit = departing.first, owns(exit),
              !events.contains(where: {
                  a.time < $0.end && $0.start <= b.time &&
                      ($0.midi == key || ($0.hand == exit.hand && $0.finger == exit.finger))
              }) else { return nil }
        let side = exit.hand == .left ? 0 : 1, f = exit.finger - 1
        let h = hands[side], digit = h.digits[f], base = side * 27, axis = 7 + 4 * f
        func pad(_ values: [Double]) -> (height: Double, slope: Double) {
            var s = State()
            for k in 0..<27 { s.x[k] = values[base + k] }
            s.limit(h)
            let pose = s.forward(h, f), low = pose.samples(digit, -down).0
            return (low.y, simd_dot(simd_cross(pose.flex0, low - pose.a), -down))
        }
        let start = pad(a.values).height, rise = pad(b.values).height - start
        guard rise > 0 else { return nil }
        func phase(_ p: Sample) -> Double { (p.time - a.time) / (b.time - a.time) }
        var knots = [Sample](), numerator = 0.0, denominator = 0.0
        for p in frames.dropFirst().dropLast() {
            let u = phase(p)
            var values = p.values
            for j in base + axis..<base + axis + 4 {
                values[j] = a.values[j] + (b.values[j] - a.values[j]) * u
            }
            let low = pad(values), row = low.slope * u * (1 - u)
            numerator += row * (start + rise * u - low.height)
            denominator += row * row
            knots.append(Sample(time: p.time, values: values))
        }
        guard denominator > 0 else { return nil }
        let bend = numerator / denominator
        var previous = start
        for i in knots.indices {
            let u = phase(knots[i])
            var values = knots[i].values
            values[base + axis] += bend * u * (1 - u)
            guard (h.lower[axis]...h.upper[axis]).contains(values[base + axis]) else { return nil }
            let y = pad(values).height
            guard previous < y && y < start + rise else { return nil }
            previous = y
            knots[i] = Sample(time: knots[i].time, values: values)
        }
        return knots
    }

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

    static func candidate(
        _ hands: [Hand], request: Generation.Request, geometry: PianoGeometry, duration: Double,
        spreadIDs: Set<String> = [], spread: Double = 0.05, checkBudget: () throws -> Void
    ) throws -> [Sample] {
        guard hands.count == 2, hands[0].left, !hands[1].left,
            duration.isFinite, duration >= request.window.upperBound,
            !request.events.isEmpty, request.events.allSatisfy({ $0.end <= duration })
        else {
            throw Generation.Failure.input("Invalid event motion source")
        }
        try geometry.validate()
        let keys = geometry.keys.map(Key.init)
        guard keys.count == 88, keys.contains(where: { $0.black }),
            keys.contains(where: { !$0.black })
        else {
            throw Generation.Failure.input("Missing keyboard groups")
        }
        // Use the full music as context: the next attack controls where an idle
        // finger waits. Do not turn the review window into a fictitious final rest.
        try validateFingerTransfers(request.events)
        let clock = try times(request.events, within: 0...duration)
        let depths = clock.map { request.pianoMotion.keyDepths(at: $0) }
        let paths = try hands.map { h in
            try checkBudget()
            let targets = goals(h, keys, request.events, clock, depths, spreadIDs, spread)
            return try solve(h, targets, checkBudget: checkBudget)
        }
        return try clock.indices.compactMap { i -> Sample? in
            guard request.window.contains(clock[i]) else { return nil }
            let values = paths.flatMap { samples in (0..<27).map { samples[i].x[$0] } }
            guard values.allSatisfy(\.isFinite) else { throw Generation.Failure.unsupportedPose }
            return .init(time: clock[i], values: values)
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

    // Equal angle increments need not give equal wrist travel. Keep the clock
    // and both endpoints fixed; shift only the arm along its original chord.
    static func balanceArm(_ h: Hand, _ states: inout [State], times: [Double]) -> Bool {
        guard states.count == times.count, states.count >= 3,
              zip(times, times.dropFirst()).allSatisfy({ $0 < $1 }) else { return false }
        let n = states.count - 1, a = states[0].x, b = states[n].x
        func legal(_ x: Vars, _ y: Vars, _ i: Int) -> Bool {
            let dt = (times[i + 1] - times[i]) / 1.25
            return dt > 0 && armCost(h, x, y) <= dt && wristRate(h, x, y, dt).upper <= 6
        }
        func valid() -> Bool {
            (0..<n).allSatisfy { legal(states[$0].x, states[$0 + 1].x, $0) }
        }
        if valid() { return true }
        func pose(_ t: Double) -> Vars {
            t == 0 ? a : t == 1 ? b : a + (b - a) * t
        }
        func boundary(from feasible: Double, toward target: Double, fits: (Double) -> Bool) -> Double {
            if fits(target) { return target }
            var good = feasible, bad = target
            // Nonnegative phases have ordered IEEE bits: stop at adjacent
            // representable phases, even if a feasible band is very narrow.
            while good.nextUp < bad || bad.nextUp < good {
                let mid = Double(bitPattern: (good.bitPattern + bad.bitPattern) / 2)
                if fits(mid) { good = mid } else { bad = mid }
            }
            return good
        }
        // Reserve enough movement for the suffix, then stay as close as
        // possible to the authored phase. Recheck the actual child edges.
        var lower = Array(repeating: 1.0, count: n + 1)
        for i in (1..<n).reversed() {
            let next = lower[i + 1]
            lower[i] = boundary(from: next, toward: 0) { legal(pose($0), pose(next), i) }
        }
        var previous = 0.0
        for i in 1..<n {
            let upper = boundary(from: previous, toward: 1) { legal(pose(previous), pose($0), i - 1) }
            let minimum = max(previous, lower[i])
            guard minimum <= upper else { return false }
            previous = clamp((times[i] - times[0]) / (times[n] - times[0]), minimum, upper)
            let arm = pose(previous)
            for k in 0..<7 { states[i].x[k] = arm[k] }
            states[i].refreshArm(h)
        }
        return valid()
    }

    // A held finger cuts into the adjacent upcoming key. The second key
    // identifies the preparation, not the finger responsible for the cut.
    static func transfer(
        events: [Event], between start: Double, and end: Double,
        witnesses: [Generation.SurfaceWitness], issues: [Generation.SurfaceIssue],
        owns: (Event, Int, Int, Int) -> Bool
    ) -> (held: Event, approaching: Event)? {
        let keys = Set(witnesses.map(\.midi))
        guard start < end, keys.count == 2 else { return nil }
        let held = events.filter { keys.contains($0.midi) && $0.strike <= start && end <= $0.release }
        let preparing = events.filter {
            keys.contains($0.midi) && end <= $0.start && $0.start - end < approachHorizon
        }
        guard held.count == 1, preparing.count == 1, let pressed = held.first, let next = preparing.first,
              pressed.hand == next.hand, pressed.finger != next.finger, pressed.midi != next.midi,
              !events.contains(where: {
                  $0.id != next.id && ($0.midi == next.midi || ($0.hand == next.hand && $0.finger == next.finger)) &&
                      $0.start <= next.start && start < $0.end
              }),
              witnesses.allSatisfy({
                  $0.depthLowerBoundMeters > 0 && owns(pressed, $0.midi, $0.part, $0.compactTriangleIndex)
              }),
              issues.allSatisfy({ issue in
                  guard issue.reason == "ambiguousBoundary", let midi = issue.midi,
                        let part = issue.part, let face = issue.triangle, issue.vertex == nil,
                        issue.secondTriangle == nil else { return false }
                  return keys.contains(midi) && owns(pressed, midi, part, face)
              })
        else { return nil }
        return (pressed, next)
    }

    // The landmark and the lowest deformed point are different witnesses.
    // Guide the former across the key while the latter follows its normal.
    private static func recenter(
        _ state: inout State, hand: Hand, finger: Int, key: Key, normal: V, top: V,
        depth: Double, window: Window
    ) {
        let j = 7 + 4 * finger
        for _ in 0..<10 {
            let pose = state.forward(hand, finger)
            let (point, mark, tip, pip) = pose.samples(hand.digits[finger], normal)
            let gap = simd_dot(normal, point - top)
            let residual = V(key.x - mark.x, 0.00018 - gap, depth - mark.z)
            if simd_length(residual) < 0.000006 { return }
            func column(_ axis: V, _ pivot: V, _ tipArm: V? = nil) -> V {
                let velocity = simd_cross(axis, tipArm ?? (point - pivot))
                let tangent = simd_cross(axis, mark - pivot)
                return V(tangent.x, simd_dot(normal, velocity), tangent.z)
            }
            let columns = [
                column(pose.flex0, pose.a), column(pose.spread, pose.a),
                column(pose.flex1, pose.b, pip), column(pose.flex2, pose.c, tip),
            ]
            var system = simd_double3x3(diagonal: V(1e-6, 1e-8, 1e-6))
            for c in columns {
                system.columns.0 += c * c.x
                system.columns.1 += c * c.y
                system.columns.2 += c * c.z
            }
            let solution = system.inverse * residual
            var delta = Vars.zero
            for k in 0..<4 { delta[j + k] = simd_dot(solution, columns[k]) }
            window.apply(&state, delta, j)
        }
    }

    // Propose interior knots for an already validated pair of event samples.
    // Keep the music clock and both endpoints fixed. The native sampler and
    // full surface checks, not this reduced pad model, decide acceptance.
    static func refine(
        _ a: Sample, _ b: Sample, hands: [Hand], request: Generation.Request,
        geometry: PianoGeometry, inserting count: Int,
        detour: (held: Event, approaching: Event)? = nil
    ) throws -> [Sample]? {
        try Task.checkCancellation()
        guard (1...3).contains(count), (detour == nil || count == 1), a.time < b.time, a.values.count == 54, b.values.count == 54,
            hands.count == 2, hands[0].left, !hands[1].left
        else { return nil }
        let active = request.events.filter { $0.start < b.time && a.time < $0.end }
        guard !active.isEmpty, active.allSatisfy({ $0.start <= a.time && b.time <= $0.end })
        else { return nil }
        var times = [a.time]
        for i in 1...count {
            let t = a.time + (b.time - a.time) * (Double(i) / Double(count + 1))
            guard t > times[i - 1], t < b.time else { return nil }
            times.append(t)
        }
        times.append(b.time)
        let depths = times.map { request.pianoMotion.keyDepths(at: $0) }
        var result = Array(repeating: [Double](), count: count)
        for (side, h) in hands.enumerated() {
            var states = times.map { t in
                let u = (t - a.time) / (b.time - a.time)
                var s = State()
                for j in 0..<27 {
                    let k = 27 * side + j
                    s.x[j] = (1 - u) * a.values[k] + u * b.values[k]
                }
                if detour == nil { s.limit(h) } else { s.refreshArm(h) }
                return s
            }
            // A two-finger correction must leave the other 46 axes on their chord.
            if detour == nil, !balanceArm(h, &states, times: times) { return nil }
            for i in 1...count {
                let window = Window(
                    left: states[i - 1], right: states[i + 1], dl: (times[i] - times[i - 1]) / 1.25,
                    dr: (times[i + 1] - times[i]) / 1.25, lower: h.lower, upper: h.upper)
                if let note = detour?.approaching, (note.hand == .left) == h.left {
                    let f = note.finger - 1, j = 7 + 4 * f
                    let pose = states[i].forward(h, f)
                    let (hit, _, tip, pip) = pose.samples(h.digits[f], -down)
                    var g = Vars.zero
                    g[j] = simd_cross(pose.flex0, hit - pose.a).y
                    g[j + 2] = simd_cross(pose.flex1, pip).y
                    g[j + 3] = simd_cross(pose.flex2, tip).y
                    // Provide clearance for the approaching pad while the held one recenters.
                    window.apply(&states[i], g * (0.002 / ((g * g).sum() + 1e-8)), j)
                }
                for e in active where (e.hand == .left) == h.left {
                    if let detour, e.id != detour.held.id { continue }
                    let f = e.finger - 1
                    let j = 7 + 4 * f
                    let index = e.midi - 21
                    let key = Key(geometry.keys[index])
                    let turn = Q(angle: Double(Float(key.maxAngle) * depths[i][index]), axis: keyAxis)
                    let normal = turn.act(-down)
                    let top = key.pivot + turn.act(V(key.x, key.top, key.front) - key.pivot)
                    if e.id == detour?.held.id {
                        let z0 = states[0].forward(h, f).samples(h.digits[f], normal).1.z
                        let z1 = states[count + 1].forward(h, f).samples(h.digits[f], normal).1.z
                        recenter(&states[i], hand: h, finger: f, key: key, normal: normal,
                                 top: top, depth: (z0 + z1) / 2, window: window)
                        continue
                    }
                    for step in 0...4 {
                        let pose = states[i].forward(h, f)
                        let (point, _, tip, pip) = pose.samples(h.digits[f], normal)
                        let gap = simd_dot(normal, point - top)
                        let residual = 0.00018 - gap
                        if abs(residual) < 0.000008 { break }
                        if step == 4 {
                            guard (0...0.0004).contains(gap) else { return nil }
                            break
                        }
                        var g = Vars.zero
                        g[j] = simd_dot(simd_cross(pose.flex0, point - pose.a), normal)
                        g[j + 2] = simd_dot(simd_cross(pose.flex1, pip), normal)
                        g[j + 3] = simd_dot(simd_cross(pose.flex2, tip), normal)
                        let delta = g * (residual / ((g * g).sum() + 1e-8))
                        window.apply(&states[i], delta, j)
                    }
                }
                result[i - 1].append(contentsOf: (0..<27).map { states[i].x[$0] })
            }
        }
        return result.indices.map { Sample(time: times[$0 + 1], values: result[$0]) }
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
    }
    struct Hand {
        let left: Bool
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
    struct Target {
        let occurrence: String
        let key: Key
        let weight: Double
        let center, normal: V
        let phase: Double
        var active: Bool { phase == 0 }
    }
    struct Goal {
        let t: Double
        let blackFront, whiteTop, blackTop: Double
        var targets: [Target?]
        let anchor: Bool
        let seed: State
        let nominal: V
        let relaxed: Bool
    }

    private static func goals(
        _ h: Hand, _ keys: [Key], _ events: [Event], _ times: [Double], _ depths: [[Float]],
        _ spreadIDs: Set<String>, _ spread: Double
    ) -> [Goal] {
        let notes = events.filter { ($0.hand == .left) == h.left }
        let focused = notes.filter { spreadIDs.contains($0.id) }
        let lists = (1...5).map { f in notes.filter { $0.finger == f } }
        var cursors = Array(repeating: 0, count: 5)
        let blackFront = keys.filter(\.black).map(\.front).max()!
        let blackTop = keys.filter(\.black).map(\.top).max()!
        let whiteTop = keys.filter { !$0.black }.map(\.top).max()!
        return times.enumerated().map { (i, t) in
            var primary = false
            var targets = [Target?](repeating: nil, count: 5)
            var seed = State()
            var mean = zero
            var denom = 0.0
            var nearest = Double.infinity
            for f in 0..<5 {
                let col = lists[f]
                while cursors[f] < col.count && col[cursors[f]].end < t { cursors[f] += 1 }
                let c = cursors[f]
                let before = c > 0 ? t - col[c - 1].end : .infinity
                let after = c < col.count ? max(0, col[c].start - t) : .infinity
                guard min(before, after).isFinite else { continue }
                let n = col[before < after ? c - 1 : c]
                let gap = min(before, after)
                if t == n.start || t == n.strike || t == n.release || t == n.end {
                    primary = true
                }
                nearest = min(nearest, gap)
                let k = keys[n.midi - 21]
                let depth = gap == 0 ? depths[i][n.midi - 21] : 0
                let turn = Q(angle: Double(Float(k.maxAngle) * depth), axis: keyAxis)
                let pivot = k.pivot
                let normal = turn.act(-down)
                let pt = pivot + turn.act(k.restingContact(finger: f + 1) - pivot)
                let center = pt + normal * (0.00018 + 0.018 * smooth(gap / 0.10))
                let w = 1 - smooth(gap / approachHorizon)
                if w > 0 {
                    targets[f] = Target(occurrence: n.id, key: k, weight: w, center: center, normal: normal, phase: gap)
                }
                let weight = 1 - smooth(gap / releaseHorizon)
                mean += (pt - (h.digits[f].restMark - h.wrist)) * weight
                denom += weight
            }
            let hold = 1 - smooth(nearest / releaseHorizon)
            let distance = focused.reduce(Double.infinity) { min($0, max(0, $1.start - t, t - $1.end)) }
            let activeSpread = spread * (1 - smooth(distance / releaseHorizon))
            let relaxed = h.wrist + V(h.left ? 0.046 : -0.046, 0.02, 0.068)
            let anchor = denom > 0 ? mean / denom : relaxed
            var nominal = simd_mix(
                relaxed, V(anchor.x, whiteTop + 0.074, anchor.z - 0.014), V(repeating: hold))
            nominal.y += 0.014 * smooth(nearest / 0.16) * hold
            for f in 0..<5 {
                let j = 7 + 4 * f
                if f > 0 && activeSpread != 0 { seed.x[j + 1] = activeSpread * (Double(f) - 2.5) * (h.left ? -1 : 1) }
                seed.x[j] = f == 0 ? 0.015 : 0.075
                seed.x[j + 2] = f == 0 ? 0.055 : 0.205
                seed.x[j + 3] = f == 0 ? 0.04 : 0.115
            }
            seed.limit(h)
            return Goal(
                t: t, blackFront: blackFront, whiteTop: whiteTop, blackTop: blackTop, targets: targets,
                anchor: primary, seed: seed, nominal: nominal, relaxed: hold == 0)
        }
    }

    private static func fit(
        _ h: Hand, _ goal: Goal, _ start: State, _ prior: State, steps: Int, _ update: inout Update
    ) -> State {
        var s = start
        s.limit(h)
        for _ in 0..<steps {
            update.reset((prior.x - s.x) / scales)
            let arm = ArmFrame(h, s.x)
            for axis in [keyAxis, -down, V(0, 0, 1)] {
                update.add(arm.jacobian(h, s.p, axis), simd_dot(goal.nominal - s.p, axis), 0.037, 0)
            }
            for f in 0..<5 {
                let d = h.digits[f]
                let finger = s.forward(h, f)
                let tar = goal.targets[f]
                let normal = tar?.normal ?? -down
                let (hit, mark, tip, pip) = finger.samples(d, normal)
                func grad(_ p: V, _ dir: V, _ tip: V? = nil, _ pip: V? = nil) -> Vars {
                    var g = arm.jacobian(h, p, dir)
                    let j = 7 + 4 * f
                    let a = simd_cross(p - finger.a, dir)
                    g[j] = simd_dot(finger.flex0, a)
                    g[j + 1] = simd_dot(finger.spread, a)
                    g[j + 2] = simd_dot(finger.flex1, simd_cross(pip ?? p - finger.b, dir))
                    g[j + 3] = simd_dot(finger.flex2, simd_cross(tip ?? p - finger.c, dir))
                    return g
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
                if let t = tar {
                    let gap = smooth(t.phase / 0.115)
                    let xSigma = (t.key.black ? 0.00080 : 0.0015) + 0.015 * gap
                    let zSigma = (t.key.black ? 0.004 : 0.006) + 0.012 * gap
                    let ySigma = 0.00011 + 0.006 * gap
                    let center = t.center
                    let side = mark
                    update.add(grad(side, keyAxis), center.x - side.x, xSigma / t.weight, f)
                    if !t.key.black && t.phase < 0.08 {
                        if t.active {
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
                        }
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
                    update.add(grad(hit, normal, tip, pip), simd_dot(center - hit, normal), ySigma / t.weight, f)
                    update.add(grad(mark, V(0, 0, 1)), center.z - mark.z, zSigma / t.weight, f)
                }
                if (tar?.phase ?? .infinity) > 0.080 {
                    let floor =
                        hit.z < goal.blackFront + 0.014 ? goal.blackTop + 0.006 : goal.whiteTop + 0.008
                    if hit.y < floor { update.add(grad(hit, -down, tip, pip), floor - hit.y, 0.002, f) }
                }
            }
            let step = update.step(h, s)
            s.x += step * 0.80
            s.limit(h)
            if (abs(step[0]) + abs(step[1]) + abs(step[2])) < 0.000001 && step.max() < 0.00005
                && step.min() > -0.00005
            {
                break
            }
        }
        return s
    }

    private static func solve(_ h: Hand, _ goals: [Goal], checkBudget: () throws -> Void) throws -> [State] {
        var u = Update()
        var knots = [0]
        for i in 1..<goals.count {
            if goals[i].anchor || i == goals.count - 1 || goals[i].t - goals[knots.last!].t >= 0.16 {
                knots.append(i)
            }
        }
        var keyStates = try knots.map { i in
            try checkBudget()
            return fit(h, goals[i], goals[i].seed, goals[i].seed, steps: 10, &u)
        }
        var finalPriors = [Vars]()
        finalPriors.reserveCapacity(knots.count)
        for pass in 0..<2 {
            try checkBudget()
            let old = keyStates
            let radius = pass == 0 ? 0.180 : 0.100
            var a = 0
            for k in knots.indices {
                try checkBudget()
                let i = knots[k]
                let t = goals[i].t
                while goals[knots[a]].t < t - radius { a += 1 }
                var j = a
                var den = 0.0
                var mean = Vars.zero
                while j < knots.count && goals[knots[j]].t <= t + radius {
                    let dt = min(
                        0.065,
                        (goals[knots[min(j + 1, knots.count - 1)]].t - goals[knots[max(j - 1, 0)]].t) / 2)
                    let w = (1 - smooth(abs(t - goals[knots[j]].t) / radius)) * dt
                    mean += old[j].x * w
                    den += w
                    j += 1
                }
                let prior = State(x: mean / den)
                if pass == 1 { finalPriors.append(prior.x) }
                keyStates[k] = fit(h, goals[i], prior, prior, steps: 7, &u)
            }
        }
        var states = goals.map(\.seed)
        for k in 1..<knots.count {
            try checkBudget()
            let i = knots[k - 1]
            let j = knots[k]
            let t0 = goals[i].t
            let t1 = goals[j].t
            states[i] = keyStates[k - 1]
            for m in (i + 1)..<j {
                let fraction = (goals[m].t - t0) / (t1 - t0)
                if goals[m].relaxed {
                    // Use the same prior and iteration count as the surrounding knots.
                    // Fitting an already fitted hand again makes a stationary rest oscillate.
                    let a = finalPriors[k - 1]
                    let prior = State(x: a + (finalPriors[k] - a) * fraction)
                    states[m] = fit(h, goals[m], prior, prior, steps: 7, &u)
                    continue
                }
                let prior = State(x: keyStates[k - 1].x * (1 - fraction) + keyStates[k].x * fraction)
                states[m] = fit(h, goals[m], prior, prior, steps: 3, &u)
            }
        }
        states[states.count - 1] = keyStates.last!
        states = try repair(h, states, goals, checkBudget: checkBudget)
        if let prefix = try commonStroke(h, goals, states) {
            // Keep later proposals untouched. A speed discontinuity at the seam
            // must split the review windows, not move the following attacks.
            states.replaceSubrange(prefix.indices, with: prefix)
        }
        try checkBudget()
        return states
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

    private static func repair(_ h: Hand, _ source: [State], _ goals: [Goal], checkBudget: () throws -> Void) throws -> [State] {
        var x = source
        for pass in 0..<30 {
            try checkBudget()
            if pass < 12 {
                redistribute(h, &x, goals, false)
                redistribute(h, &x, goals, true)
            }
            if pass == 12 {
                for _ in 0..<4 {
                    redistribute(h, &x, goals, true)
                    redistribute(h, &x, goals, false)
                }
                redistribute(h, &x, goals, false, final: true)
            }
            for ii in 0..<x.count {
                if ii.isMultiple(of: 32) { try checkBudget() }
                let i = pass % 2 == 0 ? ii : x.count - 1 - ii
                let a = max(0, i - 1)
                let b = min(x.count - 1, i + 1)
                let window = Window(
                    left: x[a], right: x[b], dl: a == i ? 1 : (goals[i].t - goals[a].t) / 1.25,
                    dr: b == i ? 1 : (goals[b].t - goals[i].t) / 1.25,
                    lower: h.lower, upper: h.upper)
                var s = x[i]
                for fi in 0..<5 {
                    let f = pass % 2 == 0 ? fi : 4 - fi
                    guard let t = goals[i].targets[f], t.active else { continue }
                    let d = h.digits[f]
                    let j = 7 + 4 * f
                    let finger = s.forward(h, f)
                    let (hit, mark, tip, pip) = finger.samples(d, t.normal)
                    let v = t.center - hit
                    let along = simd_dot(v, t.normal)
                    var dz = clamp(hit.z, 0.006, t.key.front - 0.003) - hit.z
                    var dx = abs(v.x) > 0.39 * t.key.width ? (t.center.x - (mark.x + hit.x) * 0.5) : 0
                    if !t.key.black && (pass < 9 || (12...18).contains(pass)) {
                        let goal = goals[i]
                        let b = finger.bounds(
                            d, front: goal.blackTop + 0.0005, white: goal.whiteTop + 0.00075)
                        if b.back.z < goal.blackFront + 0.0012 {
                            dz = min(0.015, goal.blackFront + 0.0012 - b.back.z)
                        }
                        if b.left.x.isFinite {
                            let centerX = (b.left.x + b.right.x) * 0.5
                            let inset = max(0, (t.key.width - b.right.x + b.left.x) * 0.5 - 0.00082)
                            let err = t.key.x - centerX
                            dx = err - clamp(err, -inset, inset)
                        }
                    }
                    if abs(along) < 0.000045 && dx == 0 && dz == 0 { continue }
                    let m = simd_cross(finger.flex0, hit - finger.a)
                    let r = simd_cross(finger.spread, hit - finger.a)
                    let c = simd_cross(finger.flex1, pip)
                    let e = simd_cross(finger.flex2, tip)
                    var dX = Vars.zero
                    func add(_ dir: V, _ value: Double, _ weight: Double) {
                        let da = simd_dot(dir, m)
                        let db = simd_dot(dir, r)
                        let dc = simd_dot(dir, c)
                        let dd = simd_dot(dir, e)
                        let q = value / (weight + da * da + db * db + dc * dc + dd * dd)
                        if pass < 12 {
                            let g = ArmFrame(h, s.x).jacobian(h, hit, dir)
                            var norm = 0.00012
                            for k in 0..<7 { norm += g[k] * g[k] }
                            for k in 0..<7 { dX[k] += weight * q * g[k] / norm }
                        }
                        dX[j] += q * da
                        dX[j + 1] += q * db
                        dX[j + 2] += q * dc
                        dX[j + 3] += q * dd
                    }
                    if pass < 9 || (12...18).contains(pass) {
                        add(keyAxis, 0.54 * dx, 0.00092)
                        add(V(0, 0, 1), 0.55 * dz, 0.0024)
                    }
                    add(t.normal, 0.84 * along, pass < 12 ? 0.0015 : 0.000015)
                    if pass < 12 {
                        s.x += dX
                        s.limit(h)
                    } else {
                        window.apply(&s, dX, j)
                    }
                }
                x[i] = s
            }
        }
        repairSameStrokeSupport(h, &x, goals)
        separateIdle(h, &x, times: goals.map(\.t)) { i, f in
            guard let target = goals[i].targets[f] else { return .idle }
            return target.active ? .playing : .transition
        }
        return x
    }

    // Two samples can move together even when their shared velocity budget is
    // exhausted. Preserve the internal displacement, projecting an already
    // saturated axis back to the same planning speed used by redistribute.
    private static let planningSpeed = 11.65
    static let correctionSpeed = 11.85

    static func linkedPress(
        _ a: State, _ b: State, axis j: Int, dt: Double, outer: Window,
        observe: (State, Bool) -> (Double, SIMD4<Double>)
    ) -> (State, State)? {
        let (ea, _) = observe(a, false)
        guard abs(ea) > 0.0004 else { return nil }
        let (eb, _) = observe(b, true)
        guard abs(eb) > 0.0004, ea * eb > 0, dt > 0 else { return nil }
        var offset = b.x - a.x
        let radius = planningSpeed * dt
        let mcp = hypot(offset[j], offset[j + 1])
        if mcp > radius {
            offset[j] *= radius / mcp
            offset[j + 1] *= radius / mcp
        }
        for k in (j + 2)...(j + 3) { offset[k] = clamp(offset[k], -radius, radius) }
        // Parameterize b = a + offset. Both outer velocity balls and both
        // joint boxes now constrain a single four-axis correction.
        let shared = Window(
            left: outer.left, right: State(x: outer.right.x - offset), dl: outer.dl, dr: outer.dr,
            lower: pointwiseMax(outer.lower, outer.lower - offset),
            upper: pointwiseMin(outer.upper, outer.upper - offset))
        var l = a, r = b
        for _ in 0..<4 {
            let (u, du) = observe(l, false), (v, dv) = observe(r, true)
            let norm = simd_length_squared(du) + simd_length_squared(dv)
            let grad = (u * du + v * dv) / (norm + 0.00003)
            var step = Vars.zero
            for k in 0..<4 { step[j + k] = grad[k] }
            var m = l, n = r
            shared.apply(&m, step, j)
            for k in j..<(j + 4) { n.x[k] = m.x[k] + offset[k] }
            guard abs(observe(m, false).0) < abs(u), abs(observe(n, true).0) < abs(v) else { break }
            l = m
            r = n
        }
        let left = Window(left: outer.left, right: r, dl: outer.dl, dr: dt, lower: outer.lower, upper: outer.upper)
        let right = Window(left: l, right: outer.right, dl: dt, dr: outer.dr, lower: outer.lower, upper: outer.upper)
        guard max(abs(observe(l, false).0), abs(observe(r, true).0)) < 0.00015,
              left.contains(l, j), right.contains(r, j) else { return nil }
        return (l, r)
    }

    // Attack and rebound also follow each sample's posed key cap within the same stroke.
    private static func repairSameStrokeSupport(_ h: Hand, _ states: inout [State], _ goals: [Goal]) {
        guard states.count >= 4 else { return }
        for i in 1..<(states.count - 2) {
            for f in 0..<5 {
                guard let a = goals[i].targets[f], let b = goals[i + 1].targets[f],
                      a.active, b.active, a.occurrence == b.occurrence else { continue }
                let window = Window(
                    left: states[i - 1], right: states[i + 2], dl: (goals[i].t - goals[i - 1].t) / 1.25,
                    dr: (goals[i + 2].t - goals[i + 1].t) / 1.25, lower: h.lower, upper: h.upper)
                let adjusted = linkedPress(
                    states[i], states[i + 1], axis: 7 + f * 4, dt: (goals[i + 1].t - goals[i].t) / 1.25, outer: window
                ) { s, second in
                    let t = second ? b : a
                    let p = s.forward(h, f)
                    let (hit, _, tip, pip) = p.samples(h.digits[f], t.normal)
                    return (simd_dot(t.center - hit, t.normal), SIMD4(
                        simd_dot(t.normal, simd_cross(p.flex0, hit - p.a)),
                        simd_dot(t.normal, simd_cross(p.spread, hit - p.a)),
                        simd_dot(t.normal, simd_cross(p.flex1, pip)),
                        simd_dot(t.normal, simd_cross(p.flex2, tip))))
                }
                if let (first, second) = adjusted {
                    states[i] = first
                    states[i + 1] = second
                }
            }
        }
    }

    // fit's adjacent-ray prior acts before the contact passes. Once a held
    // finger moves, let genuinely crowded idle neighbours follow, including a
    // second idle digit. No thumb, wrist, playing joint or clock is retargeted.
    private static func spreadLimit(_ bend: Double) -> Double { 0.014 + 0.060 * min(0.6, abs(bend)) }

    enum DigitUse { case idle, transition, playing }

    static func separateIdle(
        _ h: Hand, _ states: inout [State], times: [Double], use: (Int, Int) -> DigitUse
    ) {
        for direction in [1, -1] {
            let sign = (h.left ? 1.0 : -1.0) * Double(direction)
            for f in (direction == 1 ? [2, 3, 4] : [3, 2, 1]) {
                let j = 8 + 4 * f
                let k = j - 4 * direction
                var requested = states.map { $0.x[j] * sign }
                var fixed = states.indices.map { use($0, f) != .idle }
                var changed = false
                for i in states.indices where !fixed[i] {
                    var anchor = f - direction
                    while anchor > 0 && anchor < 5 && use(i, anchor) == .idle { anchor -= direction }
                    guard anchor > 0 && anchor < 5 && use(i, anchor) == .playing else {
                        fixed[i] = true
                        continue
                    }
                    let adjacent = states[i].x[k] * sign
                    // Once past even the bent limit, aim for the uncrowded
                    // neutral offset instead of resting on the bent limit.
                    if requested[i] - adjacent > spreadLimit(.infinity) {
                        requested[i] = adjacent + spreadLimit(0)
                        changed = true
                    }
                }
                guard changed else { continue }
                // Remaining spread after flex has spent its component of the
                // MCP velocity disk. Don't tighten an already faster old edge.
                var caps = [0.0]
                for i in 1..<states.count {
                    let radius = planningSpeed * ((times[i] - times[i - 1]) / 1.25)
                    let bend = states[i].x[j - 1] - states[i - 1].x[j - 1]
                    let old = abs(states[i].x[j] - states[i - 1].x[j])
                    caps.append(max(old, sqrt(max(0, radius * radius - bend * bend))))
                }
                let minimum = sign > 0 ? h.lower[j] : -h.upper[j]
                var reachable = minimum
                for i in states.indices.reversed() {
                    if fixed[i] { reachable = requested[i] }
                    requested[i] = max(requested[i], reachable)
                    reachable = max(minimum, reachable - caps[i])
                }
                for i in states.indices {
                    if fixed[i] { continue }
                    if i > 0 {
                        requested[i] = clamp(requested[i], requested[i - 1] - caps[i], requested[i - 1] + caps[i])
                    }
                    states[i].x[j] = sign * requested[i]
                }
            }
        }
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
    private static func redistribute(
        _ h: Hand, _ states: inout [State], _ goals: [Goal], _ reverse: Bool, final: Bool = false
    ) {
        for q in 1..<states.count {
            let i = reverse ? states.count - q : q
            let dt = (goals[i].t - goals[i - 1].t) / 1.25
            var a = states[i - 1].x
            var b = states[i].x
            func reduce(_ j: Int, _ n: Int, _ cost: Double, _ share: Double) {
                if cost <= dt { return }
                let ratio = 1 - dt / cost
                for k in j..<(j + n) {
                    let step = ratio * (b[k] - a[k])
                    a[k] += share * step
                    b[k] -= (1 - share) * step
                }
            }
            var wa = 1.0
            var wb = 1.0
            for f in 0..<5 {
                let aa = goals[i - 1].targets[f]?.active == true
                let bb = goals[i].targets[f]?.active == true
                wa += aa ? 3 : 0
                wb += bb ? 3 : 0
                let u = final ? 0.0 : aa == bb ? 0.5 : (aa ? 0.10 : 0.90)
                let j = 7 + 4 * f
                reduce(j, 2, hypot(a[j] - b[j], a[j + 1] - b[j + 1]) / planningSpeed, u)
                reduce(j + 2, 1, abs(a[j + 2] - b[j + 2]) / planningSpeed, u)
                reduce(j + 3, 1, abs(a[j + 3] - b[j + 3]) / planningSpeed, u)
            }
            for _ in 0..<(final ? 10 : 1) {
                let required = armCost(h, a, b)
                if required <= dt { break }
                reduce(0, 7, 1.003 * required, final ? 0.0 : wb / (wa + wb))
            }
            states[i - 1].x = a
            states[i].x = b
        }
        for i in states.indices { states[i].limit(h) }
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
            let arm = try indices(chain.arm).map { xyz(stageWorlds[$0].columns.3) }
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
                let vertices = try pad.material.map { point -> E.PadVertex in
                    guard let r = try ray(point, joints, pivots) else {
                        throw RecitalNativeMotionGeneration.Failure.input("Pad uses a joint outside its digit: \(side) \(finger + 1)")
                    }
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
                return E.Digit(edges: edges, pivots: pivots, axes: axes, vertices: vertices, restMark: mark)
            }
            return E.Hand(
                left: side == .left, shoulder: arm[0], elbow: arm[1], wrist: arm[2],
                l1: simd_distance(arm[0], arm[1]), l2: simd_distance(arm[1], arm[2]),
                digits: digits, axes: Array(directions.prefix(6)), lower: lower, upper: upper)
        }
    }
}

extension RecitalEventMotion {

    /// Project four-axis digit corrections for two authored knots onto the
    /// linearized signed margins. The outer poses never change. Rate disks
    /// couple the inner knots even when their individual updates look legal.
    struct PairedMargin {
        let edge: Int
        let lower, upper: SIMD4<Double>
        let slack: Double
    }

    /// Shared nonlinear line search for finite native margin problems.
    /// The caller supplies the same deterministic signed-distance objective
    /// and limits; only caller-owned posterior verification may accept output.
    static func improvingMaterialStep<T>(
        from base: T, toward target: T, before: Double, tolerance: Double = 0,
        fractions: [Double],
        blend: (T, T, Double) -> T,
        assess: (T) throws -> Double?
    ) throws -> T? {
        for amount in fractions {
            try Task.checkCancellation()
            let trial = blend(base, target, amount)
            if let loss = try assess(trial), loss < before - tolerance { return trial }
        }
        return nil
    }

    /// Admit only a single arriving digit with one different digit holding
    /// its key throughout the full (including verified continuation) corridor.
    static func supportedMaterialArrival(
        _ events: [Generation.Event], between left: Double, and firstVerified: Double, through last: Double,
        owns: (Generation.Event) -> Bool
    ) -> Generation.Event? {
        guard left < firstVerified, firstVerified <= last else { return nil }
        let overlapping = events.filter { $0.start < last && left < $0.end }
        let possible = overlapping.filter { arriving in
            left < arriving.start && arriving.start < firstVerified && last <= arriving.strike && owns(arriving)
        }
        guard possible.count == 1, let arriving = possible.first else { return nil }
        let sameHand = overlapping.filter { $0.hand == arriving.hand && $0.id != arriving.id }
        guard sameHand.count == 1, let held = sameHand.first, held.finger != arriving.finger,
              held.midi != arriving.midi, held.strike <= left, last <= held.release,
              !overlapping.contains(where: {
                  $0.hand != arriving.hand && ($0.midi == arriving.midi || $0.midi == held.midi)
              }) else { return nil }
        return arriving
    }

    static func pairedMarginCandidate(
        _ frames: [Sample], hand: Int, digit: Int, hands: [Hand],
        observe: ([Sample], Int) throws -> [PairedMargin]?,
        layeredResolution: Int? = nil, confirm: ([Sample], Int) async throws -> Bool = { _, _ in false },
        verify: ([Sample]) throws -> Bool
    ) async throws -> [Sample]? {
        typealias U = SIMD4<Double>
        guard frames.count == 4, hands.indices.contains(hand), (0..<5).contains(digit),
              frames.allSatisfy({ $0.values.count == 54 }) else { return nil }
        let h = hands[hand], j = 7 + 4 * digit, start = hand * 27 + j
        let low = U((j..<j + 4).map { h.lower[$0] }), high = U((j..<j + 4).map { h.upper[$0] })
        let limits = zip(frames, frames.dropFirst()).map { correctionSpeed * (($1.time - $0.time) / 1.25) }
        guard limits.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        let initial = frames.map { U(Array($0.values[start..<start + 4])) }
        func inside(_ q: [U]) -> Bool {
            guard q.allSatisfy({ v in (0..<4).allSatisfy { (low[$0]...high[$0]).contains(v[$0]) } })
            else { return false }
            return limits.indices.allSatisfy {
                let d = q[$0 + 1] - q[$0]
                return max(hypot(d.x, d.y), abs(d.z), abs(d.w)) <= limits[$0]
            }
        }
        func poses(_ q: [U]) -> [Sample] {
            var candidate = frames
            for i in 1...2 {
                var x = frames[i].values
                for k in 0..<4 { x[start + k] = q[i][k] }
                candidate[i] = .init(time: frames[i].time, values: x)
            }
            return candidate
        }
        func project(_ rows: [PairedMargin], at base: [U]) throws -> [U] {
            var q = base
            // Project onto the velocity and angle domains alone in the final sweeps.
            let rowSweeps = layeredResolution != nil ? 120 : 350
            let closureSweeps = layeredResolution != nil ? 40 : 80
            for pass in 0..<(rowSweeps + closureSweeps) {
                if pass.isMultiple(of: 32) { try Task.checkCancellation() }
                if pass < rowSweeps {
                    for r in rows {
                        let i = r.edge
                        let a = i == 0 ? U.zero : r.lower, b = i == 2 ? U.zero : r.upper
                        let slack = r.slack + simd_dot(a, q[i] - base[i]) + simd_dot(b, q[i + 1] - base[i + 1])
                        guard slack < 0 else { continue }
                        let n = simd_length_squared(a) + simd_length_squared(b)
                        if layeredResolution == nil ? n < 1e-14 : n <= 0 { continue }
                        q[i] -= a * (slack / n)
                        q[i + 1] -= b * (slack / n)
                    }
                }
                for i in 1...2 { q[i] = simd_clamp(q[i], low, high) }
                for k in 0...2 {
                    let i = pass.isMultiple(of: 2) ? k : 2 - k
                    let d = q[i + 1] - q[i], radius = limits[i].nextDown
                    let m = hypot(d.x, d.y)
                    let s = m > radius ? radius / m : 1
                    let extra = d - U(d.x * s, d.y * s, clamp(d.z, -radius, radius), clamp(d.w, -radius, radius))
                    if i > 0 { q[i] += extra * (i == 2 ? 1 : 0.5) }
                    if i < 2 { q[i + 1] -= extra * (i == 0 ? 1 : 0.5) }
                }
            }
            return q
        }
        func cost(_ rows: [PairedMargin]) -> Double {
            rows.reduce(0) { $0 + min(0, $1.slack) * min(0, $1.slack) }
        }
        guard inside(initial) else { return nil }
        var q = initial
        let resolutions = layeredResolution.map { Set([4, 8, $0]).sorted() } ?? [4, 8]
        for resolution in resolutions {
            for _ in 0..<(layeredResolution == nil ? 8 : 6) {
                try Task.checkCancellation()
                if let last = layeredResolution, q != initial, inside(q), try await confirm(poses(q), resolution) {
                    if resolution == last { return Array(poses(q)[1...2]) }
                    break
                }
                guard let rows = try observe(poses(q), resolution), !rows.isEmpty,
                      rows.allSatisfy({ (0...2).contains($0.edge) && $0.slack.isFinite &&
                          simd_length_squared($0.lower).isFinite && simd_length_squared($0.upper).isFinite })
                else { return nil }
                let before = cost(rows)
                guard before > (layeredResolution == nil ? 1e-18 : 0) else { break }
                let target = try project(rows, at: q)
                guard let trial = try improvingMaterialStep(
                    from: q, toward: target, before: before, fractions: [1, 0.5, 0.25, 0.125],
                    blend: { base, target, amount in zip(base, target).map { $0 + ($1 - $0) * amount } },
                    assess: { trial in
                        // Rounded addition can leave an analytically closed disk.
                        guard inside(trial), let fresh = try observe(poses(trial), resolution), !fresh.isEmpty
                        else { return nil }
                        return cost(fresh)
                    }) else { break }
                q = trial
                if layeredResolution == nil, q != initial, try verify(poses(q)) { return Array(poses(q)[1...2]) }
            }
        }
        if let last = layeredResolution, q != initial, inside(q), try await confirm(poses(q), last) {
            return Array(poses(q)[1...2])
        }
        return nil
    }

    /// A measured signed slack (positive is legal) and its derivative for the
    /// four source axes of one digit. Caller uses actual key and material
    /// supports. These rows are predictors only; native posterior owns acceptance.
    struct DigitMarginRow {
        let signed: Double
        let derivative: SIMD4<Double>
        let cap: Bool
    }

    /// One bounded material candidate for an already identified, single-digit
    /// failure. No endpoint, event, hand assignment, wrist, or other digit moves.
    /// The callback obtains local native observations; it need not replay an arc.
    static func singleDigitMarginCandidate(
        at sample: Sample, between a: Sample, and b: Sample, hand: Int, digit: Int,
        hands: [Hand], observe: (Sample) throws -> [DigitMarginRow]?
    ) throws -> Sample? {
        guard hands.indices.contains(hand), (0..<5).contains(digit), a.time < sample.time, sample.time < b.time,
            a.values.count == 54, b.values.count == 54, sample.values.count == 54
        else { return nil }
        let h = hands[hand]
        let offset = hand * 27
        let j = 7 + 4 * digit
        func local(_ f: Sample) -> State {
            var x = State()
            for i in 0..<27 { x.x[i] = f.values[offset + i] }
            return x
        }
        let window = Window(
            left: local(a), right: local(b), dl: (sample.time - a.time) / 1.25,
            dr: (b.time - sample.time) / 1.25, lower: h.lower, upper: h.upper)
        var state = local(sample)
        guard window.contains(state, j) else { return nil }
        func coordinates(_ s: State) -> SIMD4<Double> {
            .init(s.x[j], s.x[j + 1], s.x[j + 2], s.x[j + 3])
        }
        func output(_ s: State) -> Sample {
            var values = sample.values
            for i in 0..<4 { values[offset + j + i] = s.x[j + i] }
            return Sample(time: sample.time, values: values)
        }
        func lowest(_ rows: [DigitMarginRow], _ delta: SIMD4<Double>) -> Double {
            rows.map { $0.signed + simd_dot($0.derivative, delta) }.min() ?? -.infinity
        }
        guard var observed = try observe(sample), observed.contains(where: { !$0.cap && $0.signed < 0 }),
            let capMax = observed.filter(\.cap).map(\.signed).min(), capMax > 0
        else { return nil }
        for _ in 0..<6 {
            try Task.checkCancellation()
            guard observed.allSatisfy({ $0.signed.isFinite && simd_length_squared($0.derivative).isFinite }) else {
                return nil
            }
            // Share the actual remaining cap slack. The scalar search is on the
            // local affine rows, not on poses, time, notes or key hypotheses.
            let origin = coordinates(state)
            var best = state
            var bestSlack = lowest(observed, .zero)
            var lo = 0.0
            var hi = capMax / 2
            for _ in 0..<7 {
                let target = (lo + hi) / 2
                var projected = state
                for _ in 0..<64 {
                    var displaced = false
                    for w in observed {
                        let n = simd_length_squared(w.derivative)
                        if n == 0 { continue }
                        let deficit = target - w.signed - simd_dot(w.derivative, coordinates(projected) - origin)
                        if deficit <= 0 { continue }
                        let step = w.derivative * (deficit / n)
                        var delta = Vars.zero
                        for k in 0..<4 { delta[j + k] = step[k] }
                        let previous = coordinates(projected)
                        window.apply(&projected, delta, j)
                        displaced = displaced || coordinates(projected) != previous
                    }
                    let m = lowest(observed, coordinates(projected) - origin)
                    if m > bestSlack {
                        bestSlack = m
                        best = projected
                    }
                    if m >= target || !displaced { break }
                }
                let hit = lowest(observed, coordinates(projected) - origin) >= target
                if hit { lo = target } else { hi = target }
            }
            guard coordinates(best) != coordinates(state) else { break }
            let start = lowest(observed, .zero)
            let delta = coordinates(best) - coordinates(state)
            var accepted = false
            for fraction in [1.0, 0.5, 0.25] {
                var x = state
                var step = Vars.zero
                for k in 0..<4 { step[j + k] = delta[k] * fraction }
                window.apply(&x, step, j)
                guard window.contains(x, j) else { continue }
                let candidate = output(x)
                guard let next = try observe(candidate), !next.isEmpty else { continue }
                let predicted = lowest(next, .zero)
                if predicted <= start { continue }
                state = x
                observed = next
                accepted = true
                if predicted > 0 { return candidate }
                break
            }
            if !accepted { break }
        }
        return nil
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
