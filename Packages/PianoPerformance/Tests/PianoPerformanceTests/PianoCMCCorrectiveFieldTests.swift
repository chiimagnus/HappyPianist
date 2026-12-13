import Foundation
import simd
import Testing
import PianoPerformance

private typealias CMCField = PianoCMCCorrectiveField

private func cmcRotation(_ vector: SIMD3<Double>) -> simd_quatd {
    let angle = simd_length(vector)
    return angle == 0 ? simd_quatd(vector: [0, 0, 0, 1]) : simd_quatd(angle: angle, axis: vector / angle)
}

private func cmcAuthorWeights(_ canonical: SIMD3<Double>) -> [Double] {
    let t = (canonical + SIMD3<Double>(repeating: 0.8)) / 1.6
    func basis(_ value: Double, _ index: Int) -> Double {
        switch index {
        case 0: return pow(1 - value, 2)
        case 1: return 2 * value * (1 - value)
        default: return pow(value, 2)
        }
    }
    return (0..<27).map { channel in
        let x = channel / 9, y = (channel / 3) % 3, z = channel % 3
        return basis(t.x, x) * basis(t.y, y) * basis(t.z, z)
            - basis(0.5, x) * basis(0.5, y) * basis(0.5, z)
    }
}

@Test
func cmcFieldMatchesAuthorTensorOrderSignedWeightsAndMirrors() throws {
    let rest = simd_quatd(angle: 0.57, axis: simd_normalize(SIMD3<Double>(1, -2, 3)))
    for canonical in [SIMD3<Double>(0.12, -0.37, 0.55), [-0.73, 0.61, -0.23], .zero] {
        for side in [CMCField.Side.left, .right] {
            let mirror = side == .left ? SIMD3<Double>(1, -1, -1) : SIMD3<Double>(repeating: 1)
            let current = rest * cmcRotation(mirror * canonical)
            let field = try CMCField.evaluate(driver: .init(joint: 7, restLocalRotation: rest, side: side),
                                              currentLocalRotation: current)
            #expect(simd_distance(field.canonicalRotationVector, canonical) < 4e-16)
            let expected = cmcAuthorWeights(canonical)
            #expect(zip(field.weights, expected).allSatisfy { abs($0 - $1) < 3e-16 })
            #expect(abs(field.weights.reduce(0, +)) < 8e-16)
            #expect(field.weights.allSatisfy { (-0.125...0.984375).contains($0) })
            if canonical != .zero { #expect(field.weights.contains { $0 < 0 }) }
        }
    }
}

@Test
func cmcFieldPreservesExactNeutralAndQuaternionSignEquivalence() throws {
    let rest = simd_quatd(vector: simd_quatd(angle: 0.44, axis: [0, 1, 0]).vector * (1 + 1e-8))
    let driver = CMCField.Driver(joint: 0, restLocalRotation: rest, side: .left)
    for current in [rest, simd_quatd(vector: -rest.vector)] {
        let neutral = try CMCField.evaluate(driver: driver, currentLocalRotation: current)
        #expect(neutral.canonicalRotationVector == .zero)
        #expect(neutral.weights == Array(repeating: 0, count: 27))
        #expect(neutral.weightGradients.contains { simd_length($0) > 0 })
    }
    let current = rest * cmcRotation([0.17, -0.31, 0.24])
    let plus = try CMCField.evaluate(driver: driver, currentLocalRotation: current)
    let minus = try CMCField.evaluate(driver: driver, currentLocalRotation: simd_quatd(vector: -current.vector))
    #expect(plus.weights == minus.weights)
    #expect(plus.canonicalRotationVector == minus.canonicalRotationVector)
    #expect(zip(plus.weightGradients, minus.weightGradients).allSatisfy { $0 == -$1 })
    #expect(plus.weightGradients.allSatisfy { abs(simd_dot($0, current.vector)) < 3e-16 })
}

@Test(arguments: [0.0, 1e-14, 1e-9, 1e-5, 0.001999, 0.002001, 0.31])
func cmcFieldQuaternionGradientsMatchIndependentCentralDifferences(_ angle: Double) throws {
    let rest = simd_quatd(angle: -0.41, axis: simd_normalize(SIMD3<Double>(2, 1, -3)))
    let current = rest * cmcRotation(angle * simd_normalize(SIMD3<Double>(1, 3, -2)))
    for side in [CMCField.Side.left, .right] {
        let driver = CMCField.Driver(joint: 1, restLocalRotation: rest, side: side)
        let field = try CMCField.evaluate(driver: driver, currentLocalRotation: current)
        for component in 0..<4 {
            let h = 1e-7
            var high = current.vector, low = current.vector
            high[component] += h
            low[component] -= h
            let highWeights = try CMCField.evaluate(driver: driver, currentLocalRotation: .init(vector: high)).weights
            let lowWeights = try CMCField.evaluate(driver: driver, currentLocalRotation: .init(vector: low)).weights
            for channel in 0..<27 {
                let numeric = (highWeights[channel] - lowWeights[channel]) / (2 * h)
                #expect(abs(numeric - field.weightGradients[channel][component]) < 3e-9)
            }
        }
    }
}

@Test
func cmcFieldClosedDomainIncludesAxisBoundariesAndRejectsOutsideWithoutClamp() throws {
    let driver = CMCField.Driver(joint: 0, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .right)
    for axis in 0..<3 {
        for value in [-0.8, 0.8] {
            var vector = SIMD3<Double>.zero
            vector[axis] = value
            let field = try CMCField.evaluate(driver: driver, currentLocalRotation: cmcRotation(vector))
            #expect(abs(field.canonicalRotationVector[axis] - value) <= 2e-16)
            #expect(zip(field.weights, cmcAuthorWeights(vector)).allSatisfy { abs($0 - $1) <= 2e-16 })
            vector[axis] = value.sign == .minus ? -0.800000000001 : 0.800000000001
            #expect(throws: CMCField.Failure.self) {
                try CMCField.evaluate(driver: driver, currentLocalRotation: cmcRotation(vector))
            }
        }
    }
    for axis in [SIMD3<Double>(1, 0, 0), [0, 1, 0], [0, 0, 1], simd_normalize(SIMD3<Double>(1, 1, 1))] {
        #expect(throws: CMCField.Failure.self) {
            try CMCField.evaluate(driver: driver, currentLocalRotation: simd_quatd(angle: .pi, axis: axis))
        }
    }
}

@Test
func cmcFieldRejectsInvalidQuaternionInputs() throws {
    let identity = simd_quatd(vector: SIMD4<Double>(0, 0, 0, 1))
    for invalid in [SIMD4<Double>.zero, [0, 0, 0, 1.01], [.nan, 0, 0, 1], [0, .infinity, 0, 1]] {
        #expect(throws: CMCField.Failure.invalidRestRotation) {
            try CMCField.evaluate(driver: .init(joint: 0, restLocalRotation: .init(vector: invalid), side: .right),
                                  currentLocalRotation: identity)
        }
        #expect(throws: CMCField.Failure.invalidCurrentRotation) {
            try CMCField.evaluate(driver: .init(joint: 0, restLocalRotation: identity, side: .right),
                                  currentLocalRotation: .init(vector: invalid))
        }
    }
}

@Test
func cmcFieldCancellationDoesNotAffectSubsequentFreshEvaluation() async throws {
    let driver = CMCField.Driver(joint: 0, restLocalRotation: .init(vector: [0, 0, 0, 1]), side: .left)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try CMCField.evaluate(driver: driver, currentLocalRotation: driver.restLocalRotation)
    }
    do {
        _ = try await cancelled.value
        Issue.record("Cancelled CMC evaluation unexpectedly succeeded")
    } catch is CancellationError {}
    let fresh = try await Task {
        try CMCField.evaluate(driver: driver, currentLocalRotation: driver.restLocalRotation)
    }.value
    #expect(fresh.weights.allSatisfy { $0 == 0 })
}
