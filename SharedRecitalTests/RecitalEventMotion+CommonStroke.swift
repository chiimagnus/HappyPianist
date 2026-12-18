#if DEBUG
import Foundation
import RecitalAssets
import simd
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

/// Co-moving white keys rotate about the same hinge. Solve one material
/// support, then move the wrist with the keys instead of solving each finger
/// independently at every depth. A proposal, never proof of contact.
extension RecitalEventMotion {
    // Proposal geometry, not contact tolerances. Keep material clear of the
    // front bevel, and reserve the same thumb band for arrival and release.
    private static let sideInset = 0.001, frontInset = 0.0015, thumbFraction = 1.0 / 8

    private struct SupportPoint {
        let key: Key
        let normal, front: V
        let angle: Double
        init(_ key: Key, _ angle: Double) {
            self.key = key
            self.angle = angle
            let turn = Q(angle: angle, axis: keyAxis)
            normal = turn.act(-down)
            front = key.pivot + turn.act(V(key.x, key.top, key.front) - key.pivot)
        }

        init(_ target: Target) {
            self.init(target.key, atan2(target.normal.z, target.normal.y))
        }

        func misses(_ point: V, _ tolerance: Double) -> Bool {
            let delta = point - front
            return abs(delta.x) > key.width / 2 || dot(delta, cross(keyAxis, normal)) > 0
                || abs(dot(delta, normal)) > tolerance
        }
    }

    private struct ContactStep {
        var update = Update()
        var cost = 0.0
        init() {
            update.reset(.zero)
        }

        mutating func add(_ row: Vars, _ error: Double, _ weight: Double, _ f: Int) {
            if error == 0 { return }
            cost += error * error * weight * weight
            update.add(row, error, 0.00008 / weight, f)
        }
    }

    private static func supportRow(
        _ arm: ArmFrame, _ h: Hand, _ g: FingerPose, _ j: Int, _ v: V, _ r: V, _ dip: V, _ pip: V? = nil
    ) -> Vars {
        var a = arm.jacobian(h, v, r)
        a[j] = dot(cross(g.flex0, v - g.a), r)
        a[j + 1] = dot(cross(g.spread, v - g.a), r)
        a[j + 2] = dot(cross(g.flex1, pip ?? v - g.b), r)
        a[j + 3] = dot(cross(g.flex2, dip), r)
        return a
    }

    private static func supportStep(_ h: Hand, _ s: State, _ goal: Goal) -> ContactStep {
        var step = ContactStep()
        let arm = ArmFrame(h, s.x)
        let up = -down, forward = cross(keyAxis, up)
        for f in 0 ..< 5 {
            let g = s.forward(h, f), d = h.digits[f], j = 7 + f * 4
            let target = goal.targets[f].flatMap { $0.active ? SupportPoint($0) : nil }
            let n = target?.normal ?? up
            let (p, _, tip, pip) = g.samples(d, n)
            func row(_ v: V, _ r: V, _ dip: V, _ pip: V? = nil) -> Vars {
                supportRow(arm, h, g, j, v, r, dip, pip)
            }
            guard let t = target else {
                step.add(row(p, up, tip, pip), max(0, goal.whiteTop + 0.016 - p.y), 0.35, f)
                continue
            }
            // One actual low point controls all three coordinates. Keep the short thumb
            // on the leading edge, slightly outward. The long digits have a free band.
            let width = t.key.width, half = width * 0.5 - sideInset
            let off = t.front - p, along = cross(keyAxis, n), behind = dot(off, along)
            step.add(row(p, n, tip, pip), dot(off, n) + 0.00018, 1.5, f)
            step.add(row(p, keyAxis, tip, pip),
                     f == 0 ? off.x + (h.left ? width : -width) * thumbFraction : off.x - clamp(off.x, -half, half), 1, f)
            step.add(row(p, along, tip, pip),
                     f == 0 ? behind - width / 10 : behind - clamp(behind, frontInset, 0.057), 1, f)

            // Proposal penalties only. Skin triangles and exact key solids are checked separately.
            let r0 = simd_double3x3(g.q0), r1 = simd_double3x3(g.q1), r2 = simd_double3x3(g.q2)
            for edge in d.edges {
                let w = edge.weights, tip = r2 * edge.tip, mid = r1 * edge.middle
                let v = (g.a * w.x + r0 * edge.proximal) + (g.b * w.y + mid) + (g.c * w.z + tip)
                let pip = (g.c - g.b) * w.z + mid + tip
                let own = dot(t.front - v, n) + 0.000045
                let z = t.key.front + 0.0003 - v.z
                if own > 0, z > 0 { step.add(row(v, n, tip, pip), own, 0.7, f) }
                let dx = abs(v.x - t.key.x) - (width * 0.5 + 0.0005)
                let y = goal.whiteTop + 0.0003 - v.y
                let gap = min(dx, y, z)
                if gap > 0 {
                    let dir = gap == dx ? (v.x > t.front.x ? -keyAxis : keyAxis) : (gap == y ? up : forward)
                    step.add(row(v, dir, tip, pip), gap, 0.7, f)
                }
                let by = goal.blackTop + 0.0003 - v.y, bz = goal.blackFront + 0.0003 - v.z
                if min(by, bz) > 0 {
                    step.add(row(v, by < bz ? up : forward, tip, pip), min(by, bz), 0.6, f)
                }
            }
        }
        return step
    }

    private static func fullSupport(_ source: Hand, _ goal: Goal, _ original: State) -> State? {
        let h = Hand(left: source.left, shoulder: source.shoulder, elbow: source.elbow,
                     wrist: source.wrist, l1: source.l1, l2: source.l2, digits: source.digits,
                     axes: source.axes, lower: source.lower + 0.03, upper: source.upper - 0.03)
        var s = original
        s.limit(h)
        var step = supportStep(h, s, goal)
        for _ in 0 ..< 28 {
            if step.cost < 1e-12 { break }
            let delta = step.update.step(h, s)
            var next = s, best = step
            for fraction in [1.0, 0.5, 0.2, 0.08, 0.02] {
                var pose = s
                pose.x += delta * fraction
                pose.limit(h)
                let trial = supportStep(h, pose, goal)
                if trial.cost < best.cost {
                    next = pose
                    best = trial
                    if fraction >= 0.5, trial.cost < 0.64 * step.cost { break }
                }
            }
            guard best.cost < step.cost - 1e-16 else { break }
            s = next
            step = best
        }
        guard step.cost < 1e-10 else { return nil }
        let held = (1 ..< 5).filter { goal.targets[$0]?.active == true }
        for f in 1 ..< 5 where !held.contains(f) {
            let j = 8 + 4 * f
            let before = held.last(where: { $0 < f }).map { s.x[8 + 4 * $0] }
            let after = held.first(where: { $0 > f }).map { s.x[8 + 4 * $0] }
            if let a = before, let b = after {
                s.x[j] = (a + b) / 2
            } else if let a = before {
                s.x[j] = h.left ? min(a, s.x[j]) : max(a, s.x[j])
            } else if let b = after {
                s.x[j] = h.left ? max(b, s.x[j]) : min(b, s.x[j])
            }
        }
        s.limit(h)
        return s
    }

    private static func followHinge(_ h: Hand, _ full: State, _ a: SupportPoint) -> State? {
        let turn = Q(angle: a.angle - a.key.maxAngle, axis: keyAxis)
        let target = a.key.pivot + turn.act(full.p - a.key.pivot)
        let q = turn * full.q
        var s = full
        for _ in 0 ..< 6 {
            let arm = ArmFrame(h, s.x)
            var u = Update()
            u.reset(.zero)
            let error = q * s.q.inverse
            let d = error.imag * (error.real < 0 ? -2.0 : 2.0)
            if simd_length(target - s.p) < 1e-9, simd_length(d) < 1e-8 { return s }
            let axes = [arm.shoulderX, arm.shoulderY, arm.shoulderZ, arm.elbowBend,
                        arm.elbowTwist, arm.wristFlex, arm.wristSpread]
            for i in 0 ..< 3 {
                var e = V.zero, row = Vars.zero
                e[i] = 1
                for j in 0 ..< 7 {
                    row[j] = axes[j][i]
                }
                u.add(arm.jacobian(h, s.p, e), target[i] - s.p[i], 0.000015, 0)
                u.add(row, d[i], 0.00015, 0)
            }
            s.x += u.step(h, s)
            s.limit(h)
        }
        return nil
    }

    private static func depart(_ h: Hand, _ pose: State, _ f: Int,
                               _ t: SupportPoint, _ lift: Double) -> State?
    {
        let n = t.normal, j = 7 + f * 4
        var s = pose
        for _ in 0 ..< 7 {
            let g = s.forward(h, f), d = h.digits[f]
            let (v, _, tip, pip) = g.samples(d, n)
            let residual = 0.00018 + lift - dot(v - t.front, n)
            if abs(residual) < 1e-7 { return s }
            var r = Vars.zero
            r[j] = dot(cross(g.flex0, v - g.a), n)
            r[j + 2] = dot(cross(g.flex1, pip), n)
            r[j + 3] = dot(cross(g.flex2, tip), n)
            s.x += r * (residual / ((r * r).sum() + 1e-9))
            s.limit(h)
        }
        return nil
    }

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

    private static func canConnect(_ h: Hand, _ u: State, _ v: State, _ elapsed: Double) -> Bool {
        let dt = elapsed / 1.25
        guard dt > 0, armCost(h, u.x, v.x) <= dt, wristRate(h, u.x, v.x, dt).upper <= 6 else { return false }
        let d = v.x - u.x
        for j in stride(from: 7, to: 27, by: 4) {
            guard max(hypot(d[j], d[j + 1]), abs(d[j + 2]), abs(d[j + 3])) <= correctionSpeed * dt else { return false }
        }
        return true
    }

    static func heldSupport(_ frames: ArraySlice<Sample>, events: [Event]) -> [Sample]? {
        guard frames.count >= 3, let first = frames.first, let last = frames.last,
              first.values.count == 54, last.values.count == 54,
              zip(frames, frames.dropFirst()).allSatisfy({ $0.time < $1.time }) else { return nil }
        let active = events.filter { $0.start < last.time && first.time < $0.end }
        guard !active.isEmpty, active.allSatisfy({ $0.strike <= first.time && last.time <= $0.release }) else {
            return nil
        }
        return frames.dropFirst().dropLast().map { frame in
            let progress = (frame.time - first.time) / (last.time - first.time)
            return Sample(time: frame.time, values: zip(first.values, last.values).map {
                $0 + ($1 - $0) * progress
            })
        }
    }

    /// A release bridge must start during exactly one upstroke. No other key may
    /// change before the next anchor, and the other hand must be stationary throughout.
    static func releaseSupport(_ frames: ArraySlice<Sample>, events: [Event])
        -> (hand: Int, pivot: Int, guide: [Event])?
    {
        guard let a = frames.first, let b = frames.last, frames.count >= 3,
              frames.allSatisfy({ $0.values.count == 54 }),
              zip(frames, frames.dropFirst()).allSatisfy({ $0.time < $1.time })
        else { return nil }
        let active = events.filter { $0.start < b.time && a.time < $0.end }
        let releases = active.filter { $0.end < b.time }
        guard releases.count == 1, let exit = releases.first, exit.release <= a.time,
              let pivot = frames.firstIndex(where: { $0.time == exit.end }),
              active.allSatisfy({ $0.id == exit.id || ($0.strike <= a.time && b.time <= $0.release) })
        else { return nil }
        let guide = active.filter { $0.hand == exit.hand }
        let side = exit.hand == .left ? 0 : 1
        let fixed = (1 - side) * 27 ..< (2 - side) * 27
        guard guide.count >= 2, Set(guide.map(\.finger)).count == guide.count,
              Set(guide.map(\.midi)).count == guide.count,
              frames.allSatisfy({ $0.values[fixed] == a.values[fixed] }) else { return nil }
        return (side, pivot, guide)
    }

    /// Exactly one hand is landing its thumb beside held keys. The other hand
    /// may move freely, but cannot own the same key at the same time.
    static func entrySupport(_ frames: ArraySlice<Sample>, events: [Event])
        -> (hand: Int, pivot: Int, guide: [Event])?
    {
        guard let a = frames.first, let b = frames.last, frames.count >= 3,
              frames.allSatisfy({ $0.values.count == 54 }),
              zip(frames, frames.dropFirst()).allSatisfy({ $0.time < $1.time })
        else { return nil }
        let active = events.filter { $0.start <= b.time && a.time <= $0.end }
        var only: (Int, Int, [Event])?
        for e in active where e.finger == 1 && a.time < e.start && e.start < b.time && b.time <= e.strike {
            let guide = active.filter { $0.hand == e.hand }
            guard guide.count >= 2, guide.allSatisfy({ $0 == e || ($0.strike <= a.time && b.time <= $0.release) }),
                  Set(guide.map(\.finger)).count == guide.count, Set(guide.map(\.midi)).count == guide.count
            else { continue }
            guard only == nil, let pivot = frames.firstIndex(where: { $0.time == e.start }) else { return nil }
            for other in active where other.hand != e.hand {
                if guide.contains(where: { $0.midi == other.midi && $0.start <= other.end && other.start <= $0.end }) {
                    return nil
                }
            }
            only = (e.hand == .left ? 0 : 1, pivot, guide)
        }
        return only
    }

    /// Fit the mechanical endpoint first, then project both spans onto the actual caps.
    static func supportBridge(
        _ frames: ArraySlice<Sample>, hands: [Hand], request: Generation.Request, geometry: PianoGeometry
    ) throws -> [Sample]? {
        try Task.checkCancellation()
        let release = releaseSupport(frames, events: request.events)
        guard hands.count == 2, let (side, pivot, guide) = release ?? entrySupport(frames, events: request.events),
              guide.allSatisfy({ !geometry.keys[$0.midi - 21].black }) else { return nil }
        let h = hands[side]
        func state(_ sample: Sample) -> State {
            var s = State()
            for j in 0..<27 { s.x[j] = sample.values[side * 27 + j] }
            return s
        }
        let l = frames.startIndex, r = frames.index(before: frames.endIndex)
        var left = state(frames[l])
        let right = state(frames[r])
        var approach: Double?
        if release == nil, let thumb = guide.first(where: { $0.finger == 1 }) {
            left.limit(h)
            let key = Key(geometry.keys[thumb.midi - 21])
            let low = left.forward(h, 0).samples(h.digits[0], -down).0
            let half = key.width / 2 - sideInset
            guard half > 0 else { return nil }
            approach = clamp(low.x - key.x, -half, half)
        }
        func project(_ i: Int, from l: Int, to r: Int, _ left: State, _ right: State) -> State {
            let time = frames[i].time
            let fraction = (time - frames[l].time) / (frames[r].time - frames[l].time)
            var s = State(x: left.x + (right.x - left.x) * fraction)
            s.limit(h)
            let depths = request.pianoMotion.keyDepths(at: time)
            let support = guide.compactMap { e -> (Int, SupportPoint)? in
                guard e.start <= time, time <= e.end else { return nil }
                let k = e.midi - 21, key = geometry.keys[k]
                return (e.finger - 1, SupportPoint(Key(key), Double(key.maxAngle * depths[k])))
            }
            var update = Update()
            for pass in 0..<6 {
                update.reset(.zero)
                let arm = ArmFrame(h, s.x)
                for (f, t) in support {
                    let p = s.forward(h, f)
                    let (low, _, tip, pip) = p.samples(h.digits[f], t.normal)
                    let offset = t.front - low
                    func add(_ v: V, _ e: Double, _ tolerance: Double) {
                        update.add(supportRow(arm, h, p, 7 + 4 * f, low, v, tip, pip), e, tolerance, f)
                    }
                    add(t.normal, dot(offset, t.normal) + 0.00018, 0.00001)
                    // Center sustained contacts. Give the short thumb room behind the front bevel.
                    if i == pivot && pass < 4 {
                        let w = t.key.width
                        let thumb = approach ?? ((h.left ? w : -w) * thumbFraction)
                        add(keyAxis, offset.x + (f == 0 ? thumb : 0), 0.00005)
                        if f == 0 {
                            let along = cross(keyAxis, t.normal)
                            add(along, dot(offset, along) - (approach == nil ? 2 * w * thumbFraction : frontInset), 0.00005)
                        }
                    } else if approach != nil, f == 0, pass < 4 {
                        // Protect against a change of lowest pad vertex at the front bevel.
                        let along = cross(keyAxis, t.normal)
                        let retreat = dot(offset, along) - t.key.width * thumbFraction * (2 - fraction)
                        if retreat < 0 { add(along, retreat, 0.00005) }
                    }
                }
                s.x += update.step(h, s)
                s.limit(h)
            }
            return s
        }
        let contact = project(pivot, from: l, to: r, left, right)
        return try frames.indices.dropFirst().dropLast().map { i in
            try Task.checkCancellation()
            let s = i == pivot ? contact : i < pivot
                ? project(i, from: l, to: pivot, left, contact)
                : project(i, from: pivot, to: r, contact, right)
            var values = frames[i].values
            for j in 0..<27 { values[side * 27 + j] = s.x[j] }
            return Sample(time: frames[i].time, values: values)
        }
    }

    static func commonStroke(_ h: Hand, _ goals: [Goal], _ states: [State]) throws -> [State]? {
        func active(_ i: Int) -> [Int] {
            (0 ..< 5).filter { goals[i].targets[$0]?.active == true }
        }
        func point(_ i: Int, _ f: Int) -> SupportPoint? {
            guard let target = goals[i].targets[f], target.active else { return nil }
            return SupportPoint(target)
        }
        guard goals.count == states.count,
              let attack = goals.indices.first(where: { !active($0).isEmpty }), attack >= 3 else { return nil }
        let digits = active(attack)
        guard (2 ... 3).contains(digits.count), digits.first == 0, let home = point(attack, 0) else { return nil }
        let k = home.key
        var keys = [Int: Key]()
        for f in digits {
            guard let t = point(attack, f), t.angle == 0, !t.key.black,
                  t.key.maxAngle == k.maxAngle, k.maxAngle > 0, t.key.width > 2 * sideInset,
                  t.key.pivot.y == k.pivot.y, t.key.pivot.z == k.pivot.z,
                  t.key.front == k.front, t.key.top == k.top,
                  keys.values.allSatisfy({ h.left ? $0.x > t.key.x : $0.x < t.key.x }) else { return nil }
            keys[f] = t.key
        }
        func same(_ i: Int, _ f: Int) -> Bool {
            guard let t = point(i, f), let key = keys[f] else { return false }
            return !t.key.black && t.key.pivot == key.pivot && t.key.x == key.x &&
                t.key.width == key.width && t.key.maxAngle == key.maxAngle &&
                t.key.top == key.top && t.key.front == key.front
        }
        var full: State?, path = Array(states[..<attack])
        while path.count < goals.count {
            try Task.checkCancellation()
            let first = path.count
            guard active(first) == digits,
                  digits.allSatisfy({ same(first, $0) && point(first, $0)?.angle == 0 }) else { break }
            // Only one earlier release is permitted, and only after a common full strike.
            var last = first, strike: Int?, early: Int?, free: Int?
            var common = 0.0, solo = 0.0
            var phases = [home]
            for i in (first + 1) ..< goals.count {
                try Task.checkCancellation()
                let on = active(i)
                guard on.count >= 2, on.allSatisfy({ same(i, $0) }) else { return nil }
                let pts = on.map { point(i, $0)! }
                let lead = pts.max(by: { $0.angle < $1.angle })!
                let a = lead.angle
                guard a >= 0, a <= k.maxAngle + 1e-12, pts.count(where: { $0.angle == a }) >= 2 else { return nil }
                if strike == nil {
                    guard on == digits, a >= common, pts.allSatisfy({ $0.angle == a }) else { return nil }
                    if abs(a - k.maxAngle) < 1e-12 { strike = i }
                } else {
                    guard a <= common else { return nil }
                    if let f = digits.first(where: { point(i, $0)?.angle != a }), early == nil {
                        early = f
                    }
                    if let f = early {
                        guard digits.filter({ $0 != f }).allSatisfy({ point(i, $0)?.angle == a }) else { return nil }
                        if let t = point(i, f) {
                            guard free == nil, t.angle >= 0, t.angle <= solo else { return nil }
                            if t.angle == 0 { free = i }
                            solo = t.angle
                        } else if free == nil { return nil }
                    }
                }
                if early == nil { solo = a }
                common = a
                phases.append(lead)
                if strike != nil, a == 0 { last = i; break }
            }
            guard let strike, last > strike else { return nil }
            if early != nil {
                // An independent release is supported only when the other keys stay
                // fully pressed until that finger is free. No phase guessing.
                guard let end = free, end < last,
                      abs(phases[end - first].angle - k.maxAngle) < 1e-12 else { return nil }
            }
            if full == nil {
                // Do not replace a passing passage just because another posture exists.
                let missed = (first ... strike).contains { i in
                    digits.contains { f in
                        let t = point(i, f)!
                        return t.misses(states[i].forward(h, f).samples(h.digits[f], t.normal).0, 0.0005)
                    }
                }
                guard missed else { return nil }
                full = fullSupport(h, goals[strike], states[strike])
            }
            guard let full else { return nil }
            for i in first ... last {
                guard var pose = followHinge(h, full, phases[i - first]) else { return nil }
                if let f = early, let end = free, end < last {
                    let t = point(i, f) ?? SupportPoint(keys[f]!, 0)
                    let u = max(0, goals[i].t - goals[end].t) / (goals[last].t - goals[end].t)
                    guard let p = depart(h, pose, f, t, 0.002 * pow(sin(.pi * u), 2)) else { return nil }
                    pose = p
                }
                for f in active(i) {
                    let t = point(i, f)!
                    if t.misses(pose.forward(h, f).samples(h.digits[f], t.normal).0, 0.0004) { return nil }
                }
                path.append(pose)
            }
        }
        // Approach from above, keeping the curved long digits out of the black-key plane.
        var prep = path[attack]
        prep.x[5] -= 0.13
        for f in digits where f != 0 {
            let j = 7 + f * 4
            prep.x[j] += 0.022
            prep.x[j + 2] += 0.022
            prep.x[j + 3] += 0.075
        }
        prep.limit(h)
        path[attack - 1] = prep
        let a = attack - 3, b = attack - 1
        let u = (goals[a + 1].t - goals[a].t) / (goals[b].t - goals[a].t)
        var mid = State(x: states[a].x + (prep.x - states[a].x) * u)
        mid.limit(h)
        path[a + 1] = mid
        for i in (a + 1) ..< path.count {
            guard canConnect(h, path[i - 1], path[i], goals[i].t - goals[i - 1].t) else { return nil }
            for j in 0 ..< 27 {
                guard min(h.upper[j] - path[i].x[j], path[i].x[j] - h.lower[j]) > 0.005 else { return nil }
            }
        }
        return path
    }
}
#endif
