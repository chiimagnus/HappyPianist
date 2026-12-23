import simd

extension RecitalEventMotion {
    typealias FingerAngles = SIMD4<Double>

    static func articulateDigits(
        _ hand: Hand, _ goal: Goal, along palm: State, from previous: State,
        elapsed: Double, continueReference: Bool
    ) throws -> (fitted: State, reachable: State) {
        var local = palm
        for finger in 0..<5 {
            local.setDigitAngles(previous.digitAngles(finger), for: finger)
        }
        var reference = local
        if !continueReference {
            for finger in 0..<5 where goal.targets[finger]?.followsKey != true {
                reference.setDigitAngles(goal.seed.digitAngles(finger), for: finger)
            }
        }
        let fitted = try fingerPose(hand, goal, local, reference, steps: 8)
        return (fitted, connectedFingers(from: previous, toward: fitted, over: elapsed))
    }

    private struct PassiveFingerForm {
        let geometry: FingerMaterialArch
        let target: FingerMaterialArch.Measure
        let freedom: Double

        init?(_ hand: Hand, _ goal: Goal, _ digit: Int) {
            guard goal.targets[digit]?.followsKey != true,
                  let geometry = hand.digits[digit].arch else { return nil }
            var neutral = State()
            neutral.refreshArm(hand)
            let reference = neutral.forward(hand, digit, angles: goal.seed.digitAngles(digit))
            guard let relaxed = geometry.measure(reference, forward: hand.form.forward,
                                                 normal: hand.form.normal) else { return nil }
            let idle: Double
            if let role = goal.targets[digit] {
                switch role.duty {
                case let .release(progress): idle = smooth(progress)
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

    static func fingerPose(
        _ hand: Hand, _ goal: Goal, _ palm: State, _ prior: State, steps: Int, recoverPassiveForm: Bool = true
    ) throws -> State {
        let first = (0 ..< 5).map { palm.digitAngles($0) }
        let preferred = (0 ..< 5).map { prior.digitAngles($0) }
        let fitted = try fitDigits(hand, goal, palm: palm, initial: first, prior: preferred, steps: steps,
                                   recoverPassiveForm: recoverPassiveForm)
        var result = palm
        for (finger, angles) in fitted.enumerated() {
            result.setDigitAngles(angles, for: finger)
        }
        return result
    }

    private static func fitDigits(
        _ hand: Hand, _ goal: Goal, palm: State, initial: [FingerAngles], prior: [FingerAngles], steps: Int,
        recoverPassiveForm: Bool
    ) throws -> [FingerAngles] {
        var shape = initial
        var shapePrior = prior
        for digit in 0 ..< 5 where goal.targets[digit]?.followsKey != true {
            var handForm = goal.carry
            if let target = goal.targets[digit], case let .release(progress) = target.duty {
                handForm = max(handForm, smooth(progress))
            }
            shapePrior[digit] += (goal.seed.digitAngles(digit) - shapePrior[digit]) * handForm
        }
        let passiveForms = (0 ..< 5).map { recoverPassiveForm ? PassiveFingerForm(hand, goal, $0) : nil }
        let scales = FingerAngles(0.17, 0.13, 0.17, 0.11)
        var update = RecitalMotionLeastSquares(scales: scales)
        let lower = (0 ..< 5).map { State(x: hand.lower).digitAngles($0) }
        let upper = (0 ..< 5).map { State(x: hand.upper).digitAngles($0) }
        for _ in 0 ..< steps {
            var next = shape
            var largestStep = 0.0
            for fingerIndex in 0 ..< 5 {
                let angles = shape[fingerIndex]
                update.reset(toward: shapePrior[fingerIndex] - angles)
                let digitRig = hand.digits[fingerIndex]
                let finger = palm.forward(hand, fingerIndex, angles: angles)
                let target = goal.targets[fingerIndex]
                let normal = target?.normal ?? -down
                let (hit, mark, tip, pip) = finger.samples(digitRig, normal)
                func grad(_ point: V, _ dir: V, _ tip: V? = nil, _ pip: V? = nil) -> FingerAngles {
                    let joint = simd_cross(point - finger.a, dir)
                    return .init(simd_dot(finger.flex0, joint), simd_dot(finger.spread, joint),
                                 simd_dot(finger.flex1, simd_cross(pip ?? point - finger.b, dir)),
                                 simd_dot(finger.flex2, simd_cross(tip ?? point - finger.c, dir)))
                }
                if let posture = passiveForms[fingerIndex], let measured = posture.measure(finger, hand: hand, rotation: palm.q) {
                    func row(_ site: FingerMaterialArch.Site, _ axis: V) -> FingerAngles {
                        grad(site.point, axis, site.distal, site.middle)
                    }
                    let deficit = measured.deficit(to: posture.target)
                    let flexibility = posture.geometry.length * (0.10 * posture.freedom)
                    if deficit.x > 0 {
                        let axis = measured.archGradient
                        let gradient = row(measured.middle, axis) - row(measured.base, axis) * (1 - measured.fraction)
                            - row(measured.pad, axis) * measured.fraction
                        update.add(gradient, deficit.x, flexibility)
                    }
                    if deficit.y > 0 {
                        let axis = measured.palmNormal
                        update.add(row(measured.base, axis) - row(measured.pad, axis), deficit.y, flexibility)
                    }
                }
                if fingerIndex > 0 {
                    let inward = hand.left ? 1.0 : -1.0
                    let gradient = FingerAngles(0, 1, 0, 0)
                    for other in [fingerIndex - 1, fingerIndex + 1] where other > 0 && other < 5 {
                        let sign = fingerIndex > other ? inward : -inward
                        let squeeze = (angles[1] - shape[other][1]) * sign
                        let flexGap = abs(angles[0] - shape[other][0])
                        let ceiling = 0.014 + 0.060 * min(0.6, flexGap)
                        if squeeze > ceiling {
                            update.add(gradient, -0.56 * sign * (squeeze - ceiling), 0.006)
                        }
                    }
                }
                if fingerIndex > 0 {
                    // Curvature is relative to the moving palm and to the
                    // natural arch for this phase, not a single fixed angle.
                    // Contact remains free to drive actual pressing fingers.
                    let reference = goal.seed.digitAngles(fingerIndex)
                    let arc = FingerArc(reference: V(reference[0], reference[2], reference[3]))
                    let bend = V(angles[0], angles[2], angles[3])
                    let deviation = arc.independentBend(bend)
                    let joints = [0, 2, 3]
                    let freedom = target?.followsKey == true ? 0.16 : 0.065
                    let extraCurl = arc.curlingTowardPalm(bend)
                    if extraCurl > 0 {
                        var curl = FingerAngles.zero
                        for axisIndex in 0 ..< 3 {
                            curl[joints[axisIndex]] = arc.axis[axisIndex]
                        }
                        update.add(curl, -extraCurl, freedom)
                    }
                    for axisIndex in 0 ..< 3 {
                        var derivative = FingerAngles.zero
                        for column in 0 ..< 3 {
                            derivative[joints[column]] = (axisIndex == column ? 1 : 0) - arc.axis[axisIndex] * arc.axis[column]
                        }
                        update.add(derivative, -deviation[axisIndex], freedom)
                    }
                }
                if let contactTarget = target {
                    let gap = smooth(contactTarget.phase / 0.115)
                    let xSigma = (contactTarget.key.black ? 0.00080 : 0.0015) + 0.015 * gap
                    let zSigma = (contactTarget.key.black ? 0.004 : 0.006) + 0.012 * gap
                    let ySigma = 0.00011 + 0.006 * gap
                    let center = contactTarget.center
                    let side = mark
                    if contactTarget.followsKey {
                        let contact = try contactTarget.bearingError(at: hit)
                        if contact.edge > 0 {
                            update.add(grad(hit, contact.inward, tip, pip), contact.edge, xSigma)
                        }
                        update.add(grad(hit, contact.normal, tip, pip), contact.rise, ySigma)
                    } else if case .release = contactTarget.duty {
                        // No pull toward the old key. Its posed top is still
                        // an obstacle while the finger follows the hand.
                        let contact = try contactTarget.bearingError(at: hit)
                        if contact.edge == 0, contact.rise > 0 {
                            update.add(grad(hit, contact.normal, tip, pip), contact.rise, ySigma)
                        }
                        if let exit = try finger.returningClearance(digitRig, over: goal.deck, excluding: contactTarget.event.midi) {
                            update.add(grad(exit.point, exit.direction, exit.tip, exit.middle),
                                       exit.distance, 0.00055)
                        }
                    } else {
                        update.add(grad(side, keyAxis), center.x - side.x, xSigma / contactTarget.weight)
                        update.add(grad(hit, normal, tip, pip), simd_dot(center - hit, normal), ySigma / contactTarget.weight)
                        update.add(grad(mark, V(0, 0, 1)), center.z - mark.z, zSigma / contactTarget.weight)
                    }
                    if !contactTarget.key.black, contactTarget.followsKey {
                        let (lo, hi, front, lift) = finger.clearance(digitRig, contactTarget, goal)
                        func resolve(_ lim: HitLimit, _ dir: V) {
                            guard lim.distance > 0 else { return }
                            var change = grad(lim.p / lim.mass, dir, lim.dip / lim.mass) * lim.mass
                            change[2] = simd_dot(finger.flex1, simd_cross(lim.pip, dir))
                            update.add(change, lim.distance, 0.00055)
                        }
                        resolve(lo, keyAxis)
                        resolve(hi, -keyAxis)
                        resolve(front, V(0, 0, 1))
                        resolve(lift, -down)
                        let bounds = finger.bounds(digitRig, front: goal.blackTop + 0.001, white: goal.whiteTop + 0.0005)
                        let edge = goal.blackFront + 0.0015
                        if bounds.back.z < edge {
                            update.add(
                                grad(bounds.back, V(0, 0, 1), bounds.backB, bounds.backM), edge - bounds.back.z,
                                0.00100 + 0.008 * gap
                            )
                        }
                        if bounds.left.x.isFinite {
                            let mid = (bounds.left + bounds.right) * 0.5
                            let inset = max(0, (contactTarget.key.width - bounds.right.x + bounds.left.x) * 0.5 - 0.00045)
                            let err = contactTarget.key.x - mid.x
                            update.add(
                                grad(mid, keyAxis, (bounds.leftB + bounds.rightB) * 0.5, (bounds.leftM + bounds.rightM) * 0.5),
                                err - clamp(err, -inset, inset),
                                0.00077 + 0.008 * gap
                            )
                        }
                    }
                }
                if recoverPassiveForm, (target?.phase ?? .infinity) > 0.080,
                   let local = try finger.passiveClearance(digitRig, over: goal.deck)
                {
                    update.add(grad(local.hit, local.gradient, local.tip, local.pip), local.lift, 0.002)
                }
                let step = update.step(at: angles, lower: lower[fingerIndex], upper: upper[fingerIndex])
                next[fingerIndex] = simd_clamp(angles + step * 0.80, lower[fingerIndex], upper[fingerIndex])
                largestStep = max(largestStep, simd_abs(step).max())
            }
            shape = next
            if largestStep < 0.00005 { break }
        }
        return shape
    }
}
