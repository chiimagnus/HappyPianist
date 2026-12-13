import Foundation
import simd

/// The author's 27 centered quadratic Bernstein CMC channels, in source-name order 000...222.
/// This field is a geometric correction model. Its coordinate cube is not a physiological or collision gate.
public enum PianoCMCCorrectiveField {
    public enum Side: Sendable { case left, right }

    public struct Driver: Sendable {
        public let joint: Int
        /// The author's local rest quaternion, independent of any pose used to seed a search.
        public let restLocalRotation: simd_quatd
        public let side: Side

        public init(joint: Int, restLocalRotation: simd_quatd, side: Side) {
            self.joint = joint
            self.restLocalRotation = restLocalRotation
            self.side = side
        }
    }

    public struct Evaluation: Sendable {
        public let canonicalRotationVector: SIMD3<Double>
        public let weights: [Double]
        /// One gradient per channel, with respect to currentLocalRotation.vector (x, y, z, w).
        /// Quaternion scale is immaterial to the represented rotation; these gradients include that fact.
        public let weightGradients: [SIMD4<Double>]
    }

    public enum Failure: Error, Equatable, Sendable {
        case invalidRestRotation
        case invalidCurrentRotation
        case outOfDomain(SIMD3<Double>)
        case nonfiniteEvaluation
    }

    public static let channelCount = 27
    public static let halfExtent = 0.8

    /// Evaluates log(inverse(authorRest) * current), with shortest-quaternion sign and the author's left mirror.
    /// Accepted imported quaternions have squared norm within 1e-6 of one. No domain clamping is performed.
    public static func evaluate(driver: Driver, currentLocalRotation: simd_quatd) throws -> Evaluation {
        try Task.checkCancellation()
        guard validRotation(driver.restLocalRotation) else { throw Failure.invalidRestRotation }
        guard validRotation(currentLocalRotation) else { throw Failure.invalidCurrentRotation }
        let inverse = driver.restLocalRotation.inverse
        var relative = inverse * currentLocalRotation
        // Equal authored rotations must produce the exact neutral field, including for preserved Float imports.
        if currentLocalRotation.vector == driver.restLocalRotation.vector {
            relative = simd_quatd(vector: SIMD4(0, 0, 0, 1))
        } else if currentLocalRotation.vector == -driver.restLocalRotation.vector {
            relative = simd_quatd(vector: SIMD4(0, 0, 0, -1))
        }
        let sign = relative.real < 0 ? -1.0 : 1.0
        let v = sign * relative.imag, w = sign * relative.real
        let s = simd_length(v)
        let squaredNorm = simd_length_squared(v) + w * w
        guard s.isFinite, squaredNorm.isFinite, squaredNorm > 0 else { throw Failure.nonfiniteEvaluation }

        // log(q).imag = a * q.imag. The series avoids cancellation in its radial derivative at zero.
        let a: Double
        let b: Double
        if w > 0 && s < 1e-3 * w {
            let u = s / w, u2 = u * u
            a = (2 / w) * (1 + u2 * (-1.0 / 3 + u2 * (1.0 / 5 + u2 * (-1.0 / 7 + u2 / 9))))
            b = (2 / (w * w * w)) * (-2.0 / 3 + u2 * (4.0 / 5 + u2 * (-6.0 / 7 + u2 * (8.0 / 9))))
        } else {
            let angle = 2 * atan2(s, w)
            a = angle / s
            b = (2 * w * s / squaredNorm - angle) / (s * s * s)
        }
        let mirror = driver.side == .left ? SIMD3<Double>(1, -1, -1) : SIMD3<Double>(repeating: 1)
        let canonical = mirror * (a * v)
        guard (0..<3).allSatisfy({ canonical[$0].isFinite }) else { throw Failure.nonfiniteEvaluation }
        guard (0..<3).allSatisfy({ (-halfExtent...halfExtent).contains(canonical[$0]) }) else {
            throw Failure.outOfDomain(canonical)
        }
        let c = -2 / squaredNorm
        var coordinateGradients = Array(repeating: SIMD4<Double>.zero, count: 3)
        for component in 0..<4 {
            var basis = SIMD4<Double>.zero
            basis[component] = 1
            let derivative = sign * (inverse * simd_quatd(vector: basis)).vector
            let dv = SIMD3(derivative.x, derivative.y, derivative.z)
            let column = mirror * (a * dv + v * (b * simd_dot(v, dv) + c * derivative.w))
            for axis in 0..<3 { coordinateGradients[axis][component] = column[axis] }
        }

        let t = (canonical + SIMD3(repeating: halfExtent)) / (2 * halfExtent)
        var basis: [[Double]] = [], basisDerivatives: [[Double]] = []
        for axis in 0..<3 {
            let value = t[axis], other = 1 - value
            basis.append([other * other, 2 * value * other, value * value])
            basisDerivatives.append([-2 * other / (2 * halfExtent),
                                     (2 - 4 * value) / (2 * halfExtent), 2 * value / (2 * halfExtent)])
        }
        let center = [0.25, 0.5, 0.25]
        var weights: [Double] = [], gradients: [SIMD4<Double>] = []
        weights.reserveCapacity(channelCount)
        gradients.reserveCapacity(channelCount)
        for x in 0..<3 {
            for y in 0..<3 {
                for z in 0..<3 {
                    weights.append(basis[0][x] * basis[1][y] * basis[2][z] - center[x] * center[y] * center[z])
                    gradients.append(
                        (basisDerivatives[0][x] * basis[1][y] * basis[2][z]) * coordinateGradients[0]
                        + (basis[0][x] * basisDerivatives[1][y] * basis[2][z]) * coordinateGradients[1]
                        + (basis[0][x] * basis[1][y] * basisDerivatives[2][z]) * coordinateGradients[2])
                }
            }
        }
        guard weights.allSatisfy(\.isFinite),
              gradients.allSatisfy({ gradient in (0..<4).allSatisfy { gradient[$0].isFinite } }) else {
            throw Failure.nonfiniteEvaluation
        }
        return Evaluation(canonicalRotationVector: canonical, weights: weights, weightGradients: gradients)
    }

    static func validRotation(_ value: simd_quatd) -> Bool {
        (0..<4).allSatisfy { value.vector[$0].isFinite }
            && abs(simd_length_squared(value.vector) - 1) <= 1e-6
    }
}
