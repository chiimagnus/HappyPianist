import Foundation

struct RecitalMotionKey {
    let x, width, front, top, maxAngle: Double
    let black: Bool
    let pivot: SIMD3<Double>
    init(_ source: PianoGeometry.Key) {
        x = Double(source.x)
        width = Double(source.width)
        front = Double(source.front)
        top = Double(source.top)
        maxAngle = Double(source.maxAngle)
        black = source.black
        pivot = SIMD3<Double>(source.pivot.map(Double.init))
    }

    func restingContact(finger: Int) -> SIMD3<Double> {
        let z = black ? front - 0.012 : front - [0.010, 0.026, 0.029, 0.027, 0.021][finger - 1]
        return SIMD3<Double>(x, top, z)
    }
}

/// Plans the nominal wrist support route on one hand's mechanical clock.
/// Native skin and continuous movement are certified downstream, never here.
struct RecitalHandBearing {
    typealias V = SIMD3<Double>
    typealias Event = RecitalNativeMotionGeneration.Event
    typealias Interval = ClosedRange<Double>
    struct Sample {
        let bearing: V
        let effort: Double
        let activity: Double
        let carry: Double
        let arriving: String?
        let bearingInterval: Interval?
        let contestedBearing: Bool
        var catchingUp = false
    }
    /// Derived once from the performer before planning this hand.
    struct Calibration {
        let restOffsets: [V]
        let relaxedWrist: V
        let naturalSpan: Double
        let lateralReach: [Double]
        let guideSpeed: Double
    }

    struct Timing {
        let approachHorizon: Double
        let releaseHorizon: Double
        let wristSpeed: Double
        let armTimeMargin: Double
    }

    private let notes: [Event]
    private let keys: [RecitalMotionKey]
    private let calibration: Calibration
    private let timing: Timing
    private let whiteTop: Double

    init(notes: [Event], keys: [RecitalMotionKey], calibration: Calibration, timing: Timing) {
        self.notes = notes
        self.keys = keys
        self.calibration = calibration
        self.timing = timing
        whiteTop = keys.filter { !$0.black }.map(\.top).max()!
    }

    // These are guide intervals, not proof of reachability. A large
    // simultaneous conflict stays visible to the native surface checker.
    private func center(_ e: Event) -> V {
        keys[e.midi - 21].restingContact(finger: e.finger) - calibration.restOffsets[e.finger - 1]
    }
    private func range(_ e: Event) -> Interval {
        let point = center(e).x, half = calibration.lateralReach[e.finger - 1] + keys[e.midi - 21].width * 0.41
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
        var approach: (support: Interval, destination: Interval, origin: Double)?
        return try knots.enumerated().map { i, knot in
            if i.isMultiple(of: 32) { try checkBudget() }
            let radius = speed * (knot.time - time)
            let travel = (x - radius)...(x + radius)
            let preferred: Double
            if let support = knot.support, let destination = knot.nextSupport {
                let stable = contained(x, by: support)
                let origin: Double
                if let approach, approach.support == support, approach.destination == destination {
                    origin = approach.origin
                } else {
                    origin = stable
                    approach = (support, destination, origin)
                }
                let target = contained(origin, by: destination)
                let scheduled = origin + (target - origin) * knot.preparation
                let toward = contained(stable, by: destination)
                preferred = contained(scheduled, by: min(stable, toward)...max(stable, toward))
            } else if let support = knot.support {
                approach = nil
                preferred = contained(x, by: support)
            } else {
                approach = nil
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
        let speed = calibration.guideSpeed
        var z = calibration.relaxedWrist.z, time = times.first ?? 0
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
            let prior = active.filter { $0.strike < now && now <= $0.release }
            let remaining = active.filter { now <= $0.strike }
            let contestedBearing = intersection(prior).map { support in
                remaining.contains { event in
                    let destination = range(event)
                    let span = max(destination.lowerBound - support.upperBound,
                                   support.lowerBound - destination.upperBound)
                    let available = (event.strike - event.start) / timing.armTimeMargin
                    return span > timing.wristSpeed * available
                }
            } ?? false
            let pending = contestedBearing ? remaining : active.filter { $0.handDuty(at: now) == .press }
            let firstArrival = pending.map(\.strike).min()
            let entering = pending.filter { $0.strike == firstArrival }
            let bearing = contestedBearing ? prior : active.filter { $0.handDuty(at: now) == .hold }
            // A genuine overlap is available from the start of key
            // travel. If it does not share a region, retain the old
            // support; the native author still has to solve both duties.
            let physical = bearing.isEmpty ? entering : bearing
            let corridor = intersection(bearing + pending) ?? intersection(physical)
            let nearest = active.isEmpty ? min(last.map { now - $0.end } ?? .infinity,
                next.map { $0.start - now } ?? .infinity) : 0
            let activeLevel = 1 - phase(nearest / timing.releaseHorizon)
            let cue = entering.first ?? next
            var target = physical.isEmpty ? calibration.relaxedWrist :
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
                knot.preparation = 1 - phase(max(0, cue.strike - now) / timing.approachHorizon)
            } else if physical.isEmpty {
                if let old = released, let next, old.release < next.strike {
                    let a = center(old), b = center(next)
                    let span = next.strike - old.release
                    let departure = max(old.release, next.strike - max(timing.releaseHorizon, span * 0.5))
                    let v = phase((now - departure) / (next.strike - departure))
                    target = a + (b - a) * v
                } else if let cue = next ?? last {
                    target = calibration.relaxedWrist + (center(cue) - calibration.relaxedWrist) * activeLevel
                }
                knot = .init(time: now, nominal: target.x, support: corridor)
            }
            let dz = (now - time) * speed
            z += clip((target.z - 0.013) - z, -dz...dz)
            let ordered = physical.map { keys[$0.midi - 21].x }.sorted()
            let aperture = ordered.count <= 1 ? 0 :
                phase((ordered.last! - ordered.first!) / max(0.001, calibration.naturalSpan))
            let rise = carry * keys.first(where: \.black)!.width * 0.5
            output.append(.init(bearing: V(0, calibration.relaxedWrist.y + (whiteTop + 0.074 - calibration.relaxedWrist.y) * activeLevel + rise, z),
                                effort: aperture, activity: activeLevel, carry: carry, arriving: arriving,
                                bearingInterval: corridor, contestedBearing: contestedBearing))
            knots.append(knot)
            time = now
        }
        let lateral = try Self.lateralRoute(knots, startingAt: calibration.relaxedWrist.x, speed: speed, checkBudget: checkBudget)
        var owesTransfer = false
        return zip(output, lateral).map { sample, x in
            let catchingUp = owesTransfer && !sample.contestedBearing &&
                sample.bearingInterval.map { !$0.contains(x) } == true
            owesTransfer = sample.contestedBearing || catchingUp
            return .init(bearing: V(x, sample.bearing.y, sample.bearing.z), effort: sample.effort,
                  activity: sample.activity, carry: sample.carry, arriving: sample.arriving,
                  bearingInterval: sample.bearingInterval, contestedBearing: sample.contestedBearing,
                  catchingUp: catchingUp)
        }
    }
}
