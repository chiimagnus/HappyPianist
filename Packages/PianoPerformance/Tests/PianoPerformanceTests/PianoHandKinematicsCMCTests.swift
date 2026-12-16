import Foundation
import simd
import Testing
import PianoPerformance

private typealias CMCHand = PianoHandKinematics

private func cmcMaterialFixture() throws -> (CMCHand, [CMCHand.MaterialPoint], [Double]) {
    let authorLeft = simd_quatd(angle: -0.23, axis: simd_normalize(SIMD3<Double>(1, 2, -1)))
    let authorRight = simd_quatd(angle: 0.17, axis: [0, 0, 1])
    let joints: [CMCHand.Joint] = [
        .init(parent: nil, translation: [0.4, -0.2, 0.1], rotation: .init(angle: 0.2, axis: [0, 0, 1]),
              scale: [1.1, 0.9, 1.2]),
        .init(parent: 0, translation: [-0.07, 0.1, 0.03],
              rotation: authorLeft * simd_quatd(angle: 0.11, axis: [0, 1, 0]), scale: [0.7, 1.3, 1.1]),
        .init(parent: 0, translation: [0.08, 0.06, -0.02],
              rotation: authorRight * simd_quatd(angle: -0.13, axis: [1, 0, 0]), scale: [1.2, 0.8, 0.9]),
        .init(parent: 1, translation: [0, 0.04, 0], rotation: .init(angle: -0.3, axis: [1, 0, 0]),
              scale: [1, 1.1, 0.8])
    ]
    let rotations: [CMCHand.Rotation] = [
        .init(joint: 1, axis: [0, 0, 1], range: -0.6...0.6),
        .init(joint: 0, axis: [1, 0, 0], range: -0.2...0.2),
        .init(joint: 1, axis: [0, 1, 0], range: -0.6...0.6),
        .init(joint: 2, axis: [0, 0, 1], range: -0.2...0.2),
        .init(joint: 1, axis: [1, 0, 0], range: -0.6...0.6),
        .init(joint: 3, axis: [1, 0, 0], range: 0.05...0.05)
    ]
    let drivers: [PianoCMCCorrectiveField.Driver] = [
        .init(joint: 1, restLocalRotation: authorLeft, side: .left),
        .init(joint: 2, restLocalRotation: authorRight, side: .right)
    ]
    let kinematics = try CMCHand(joints: joints, rotations: rotations, cmcDrivers: drivers)
    let influences: [CMCHand.Influence] = [
        .init(joint: 2, localPosition: [0.01, 0.03, -0.02, 2], weight: 0.6),
        .init(joint: 2, localPosition: [-0.04, 0.02, 0.01, 0], weight: 0.35),
        .init(joint: 3, localPosition: [1e200, -1e200, 1e200, 7], weight: 0)
    ]
    func corrected(_ influences: [CMCHand.Influence], driver: Int) -> CMCHand.MaterialPoint {
        let offsets = influences.indices.map { row in
            (0..<27).map { channel -> SIMD4<Double> in
                let x = Double(channel / 9 - 1), y = Double((channel / 3) % 3 - 1), z = Double(channel % 3 - 1)
                let factor = Double(row + 1)
                return [0.001 * factor * (x + y * z), 0.002 * factor * (y - x * z),
                        0.003 * (z + x * y), 0.03 * factor * (x - y + z)]
            }
        }
        return .init(influences: influences, cmcCorrection: .init(driver: driver, influenceOffsets: offsets))
    }
    let points: [CMCHand.MaterialPoint] = [
        .init(influences: influences),
        corrected(influences, driver: 0),
        corrected([.init(joint: 3, localPosition: [0.02, 0.04, -0.01, 1], weight: 0.3),
                   .init(joint: 2, localPosition: [-0.01, 0.02, 0.03, 0.4], weight: 0.5)], driver: 0),
        corrected([.init(joint: 0, localPosition: [0.05, -0.02, 0.01, 1], weight: 0.8)], driver: 1)
    ]
    return (kinematics, points, [0.17, 0.04, -0.13, -0.05, 0.12, 0.05])
}

@Test(arguments: [0.0, 0.2, -0.15])
func cmcMaterialJacobianMatchesFiniteDifferencesThroughOrderedScaledMixedSkeleton(_ shift: Double) throws {
    let (kinematics, points, initial) = try cmcMaterialFixture()
    var values = initial
    for index in [0, 2, 4] { values[index] += shift }
    let evaluation = try kinematics.evaluate(values: values, points: points)
    #expect(try kinematics.positions(values: values, points: points) == evaluation.pointPositions)
    let h = 1e-6
    for parameter in 0..<5 {
        var high = values, low = values
        high[parameter] += h
        low[parameter] -= h
        let above = try kinematics.positions(values: high, points: points)
        let below = try kinematics.positions(values: low, points: points)
        for point in points.indices {
            let numeric = (above[point] - below[point]) / (2 * h)
            #expect(simd_distance(numeric, evaluation.pointJacobians[point][parameter]) < 2e-9)
        }
    }
    // The receiver has no CMC-joint LBS influence, yet its shape derivative is nonzero.
    #expect(simd_length(evaluation.pointJacobians[1][0]) > 1e-5)
    #expect(evaluation.pointJacobians[0][0] == .zero)
}

@Test
func cmcMaterialWeightsUseAuthorRestAndDeclaredLocalRotationOrder() throws {
    let (kinematics, _, values) = try cmcMaterialFixture()
    let weights = try kinematics.cmcWeights(values: values)
    #expect(weights.count == 2)
    for (driverIndex, driver) in kinematics.cmcDrivers.enumerated() {
        var current = kinematics.joints[driver.joint].rotation
        for (index, rotation) in kinematics.rotations.enumerated() where rotation.joint == driver.joint {
            current = current * simd_quatd(angle: values[index], axis: rotation.axis)
        }
        let independent = try PianoCMCCorrectiveField.evaluate(driver: driver, currentLocalRotation: current)
        #expect(zip(weights[driverIndex], independent.weights).allSatisfy { abs($0 - $1) < 3e-16 })
    }
    var neutralParameters = values
    for index in [0, 2, 4] { neutralParameters[index] = 0 }
    // The seed differs from author rest, so zero search parameters are deliberately not the zero field.
    #expect(try kinematics.cmcWeights(values: neutralParameters)[0].contains { abs($0) > 1e-4 })
}

@Test
func cmcMaterialPreservesAllHomogeneousOffsetsWeightsAndStaticResults() throws {
    let (kinematics, points, values) = try cmcMaterialFixture()
    let evaluation = try kinematics.evaluate(values: values, points: points)
    let pose = try kinematics.pose(values: values, points: points)
    #expect(pose.worldMatrices == evaluation.worldMatrices)
    #expect(pose.pointPositions == evaluation.pointPositions)
    for i in values.indices {
        let column = try kinematics.pointJacobians(values: values, points: points, columns: i..<i + 1)
        #expect(column == evaluation.pointJacobians.map { [$0[i]] })
    }
    let weights = try kinematics.cmcWeights(values: values)
    for (index, point) in points.enumerated() {
        var expected = SIMD4<Double>.zero
        for (row, influence) in point.influences.enumerated() where influence.weight != 0 {
            var local = influence.localPosition
            if let correction = point.cmcCorrection {
                for channel in 0..<27 {
                    local += weights[correction.driver][channel] * correction.influenceOffsets[row][channel]
                }
            }
            expected += influence.weight * (evaluation.worldMatrices[influence.joint] * local)
        }
        #expect(evaluation.pointPositions[index] == SIMD3(expected.x, expected.y, expected.z))
    }
    let staticOnly = try CMCHand(joints: kinematics.joints, rotations: kinematics.rotations)
        .evaluate(values: values, points: [points[0]])
    #expect(staticOnly.localMatrices == evaluation.localMatrices)
    #expect(staticOnly.worldMatrices == evaluation.worldMatrices)
    #expect(staticOnly.pointPositions[0] == evaluation.pointPositions[0])
    #expect(staticOnly.pointJacobians[0] == evaluation.pointJacobians[0])
    #expect(try CMCHand(joints: kinematics.joints, rotations: kinematics.rotations).cmcWeights(values: values).isEmpty)
}

@Test
func cmcMaterialDependenciesIncludeDriverWithoutItsBoneWeightAndExcludeFixedParameters() throws {
    let (kinematics, points, _) = try cmcMaterialFixture()
    #expect(try kinematics.parameterDependencies(of: points[0]) == [1, 3])
    #expect(try kinematics.parameterDependencies(of: points[1]) == [0, 1, 2, 3, 4])
    #expect(try kinematics.parameterDependencies(of: points[2]) == [0, 1, 2, 3, 4])
    #expect(try kinematics.parameterDependencies(of: points[3]) == [1, 3])
    // An instantaneously zero field and even identically zero offsets retain declared structural support.
    let zero = CMCHand.MaterialPoint(influences: points[0].influences,
        cmcCorrection: .init(driver: 0, influenceOffsets:
            points[0].influences.map { _ in Array(repeating: .zero, count: 27) }))
    #expect(try kinematics.parameterDependencies(of: zero) == [0, 1, 2, 3, 4])
}

@Test
func cmcMaterialBarycentricCompositionRetainsSeparateInfluenceOffsetRows() throws {
    let (kinematics, points, values) = try cmcMaterialFixture()
    let selected = [points[0], points[1], points[2]]
    let barycentric = [0.2, 0.3, 0.5]
    var influences: [CMCHand.Influence] = []
    var offsets: [[SIMD4<Double>]] = []
    for (pointIndex, point) in selected.enumerated() {
        for (row, influence) in point.influences.enumerated() {
            influences.append(.init(joint: influence.joint, localPosition: influence.localPosition,
                                    weight: barycentric[pointIndex] * influence.weight))
            offsets.append(point.cmcCorrection?.influenceOffsets[row] ?? Array(repeating: .zero, count: 27))
        }
    }
    let combined = CMCHand.MaterialPoint(influences: influences,
                                         cmcCorrection: .init(driver: 0, influenceOffsets: offsets))
    let evaluation = try kinematics.evaluate(values: values, points: selected + [combined])
    let expected = selected.indices.reduce(SIMD3<Double>.zero) {
        $0 + barycentric[$1] * evaluation.pointPositions[$1]
    }
    #expect(simd_distance(expected, evaluation.pointPositions[3]) < 2e-16)
    for parameter in kinematics.rotations.indices {
        let expected = selected.indices.reduce(SIMD3<Double>.zero) {
            $0 + barycentric[$1] * evaluation.pointJacobians[$1][parameter]
        }
        #expect(simd_distance(expected, evaluation.pointJacobians[3][parameter]) < 2e-16)
    }
}

@Test
func cmcMaterialRejectsMalformedDriversOffsetsAndNonfiniteComputedPosition() throws {
    let (kinematics, points, values) = try cmcMaterialFixture()
    let valid = kinematics.cmcDrivers[0]
    for driver in [
        PianoCMCCorrectiveField.Driver(joint: -1, restLocalRotation: valid.restLocalRotation, side: .left),
        .init(joint: 4, restLocalRotation: valid.restLocalRotation, side: .left),
        .init(joint: 1, restLocalRotation: .init(vector: [0, 0, 0, 0]), side: .left)
    ] {
        #expect(throws: CMCHand.Failure.invalidCMCDriver(0)) {
            try CMCHand(joints: kinematics.joints, rotations: kinematics.rotations, cmcDrivers: [driver])
        }
    }
    #expect(throws: CMCHand.Failure.invalidCMCDriver(1)) {
        try CMCHand(joints: kinematics.joints, rotations: kinematics.rotations, cmcDrivers: [valid, valid])
    }
    let base = points[1]
    let correction = try #require(base.cmcCorrection)
    var nonfinite = correction.influenceOffsets
    nonfinite[2][0].w = .infinity // Zero-weight input rows still need complete valid material data.
    let invalid: [CMCHand.CMCCorrection] = [
        .init(driver: -1, influenceOffsets: correction.influenceOffsets),
        .init(driver: 2, influenceOffsets: correction.influenceOffsets),
        .init(driver: 0, influenceOffsets: []),
        .init(driver: 0, influenceOffsets: correction.influenceOffsets.map { Array($0.dropLast()) }),
        .init(driver: 0, influenceOffsets: nonfinite)
    ]
    for correction in invalid {
        let point = CMCHand.MaterialPoint(influences: base.influences, cmcCorrection: correction)
        #expect(throws: CMCHand.Failure.invalidMaterialPoint(0)) {
            try kinematics.evaluate(values: values, points: [point])
        }
        #expect(throws: CMCHand.Failure.invalidMaterialPoint(0)) {
            try kinematics.positions(values: values, points: [point])
        }
        #expect(throws: CMCHand.Failure.invalidMaterialPoint(0)) {
            try kinematics.parameterDependencies(of: point)
        }
    }
    let weights = try kinematics.cmcWeights(values: values)[0]
    let hugeOffsets = weights.map { SIMD4<Double>($0.sign == .minus ? -1e308 : 1e308, 0, 0, 0) }
    let huge = CMCHand.MaterialPoint(influences: [.init(joint: 0, localPosition: .zero, weight: 1e308)],
        cmcCorrection: .init(driver: 0, influenceOffsets: [hugeOffsets]))
    #expect(throws: CMCHand.Failure.nonfiniteEvaluation) { try kinematics.positions(values: values, points: [huge]) }
}

@Test
func cmcMaterialRejectsOutOfFieldDomainEvenWhenSearchParameterIsWithinItsDomain() throws {
    let identity = simd_quatd(vector: SIMD4<Double>(0, 0, 0, 1))
    let kinematics = try CMCHand(joints: [.init(parent: nil, translation: .zero, rotation: identity, scale: .one)],
        rotations: [.init(joint: 0, axis: [1, 0, 0], range: -1...1)],
        cmcDrivers: [.init(joint: 0, restLocalRotation: identity, side: .right)])
    #expect(try kinematics.cmcWeights(values: [0.8])[0].count == 27)
    #expect(throws: PianoCMCCorrectiveField.Failure.self) { try kinematics.cmcWeights(values: [0.81]) }
    #expect(throws: PianoCMCCorrectiveField.Failure.self) { try kinematics.positions(values: [0.81], points: []) }
    #expect(throws: CMCHand.Failure.invalidValue(0)) { try kinematics.cmcWeights(values: [.nan]) }
    #expect(throws: CMCHand.Failure.valueCount(expected: 1, actual: 0)) { try kinematics.cmcWeights(values: []) }
}

@Test
func cmcMaterialCancellationPropagatesThroughEveryPublicComputation() async throws {
    let (kinematics, points, values) = try cmcMaterialFixture()
    for operation in 0..<8 {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            switch operation {
            case 0: _ = try kinematics.evaluate(values: values, points: points)
            case 1: _ = try kinematics.positions(values: values, points: points)
            case 2: _ = try kinematics.cmcWeights(values: values)
            case 3: _ = try kinematics.parameterDependencies(of: points[0])
            case 4: _ = try kinematics.cmcDomainViolations(values: values)
            case 5: _ = try kinematics.pose(values: values, points: points)
            case 6: _ = try kinematics.pointJacobians(values: values, points: points, columns: 0..<1)
            default: _ = try CMCHand(joints: kinematics.joints, rotations: kinematics.rotations, cmcDrivers: kinematics.cmcDrivers)
            }
        }
        do {
            try await task.value
            Issue.record("Cancelled kinematics computation unexpectedly succeeded")
        } catch is CancellationError {}
    }
    let fresh = try await Task { try kinematics.positions(values: values, points: points) }.value
    #expect(fresh.count == points.count)
}

@Test
func cmcMaterialMirrorsTheCompleteFieldSkeletonAndJacobian() throws {
    let (kinematics, points, values) = try cmcMaterialFixture()
    let polar = SIMD3<Double>(-1, 1, 1), axial = SIMD3<Double>(1, -1, -1)
    func mirroredQuaternion(_ q: simd_quatd) -> simd_quatd {
        .init(vector: SIMD4(axial * q.imag, q.real))
    }
    func mirroredPoint(_ value: SIMD4<Double>) -> SIMD4<Double> {
        SIMD4(polar * SIMD3(value.x, value.y, value.z), value.w)
    }
    let mirrored = try CMCHand(joints: kinematics.joints.map {
        .init(parent: $0.parent, translation: polar * $0.translation,
              rotation: mirroredQuaternion($0.rotation), scale: $0.scale)
    }, rotations: kinematics.rotations.map {
        .init(joint: $0.joint, axis: axial * $0.axis, range: $0.range)
    }, cmcDrivers: kinematics.cmcDrivers.map {
        .init(joint: $0.joint, restLocalRotation: mirroredQuaternion($0.restLocalRotation),
              side: $0.side == .left ? .right : .left)
    })
    let mirroredPoints = points.map { point in
        CMCHand.MaterialPoint(influences: point.influences.map {
            .init(joint: $0.joint, localPosition: mirroredPoint($0.localPosition), weight: $0.weight)
        }, cmcCorrection: point.cmcCorrection.map {
            .init(driver: $0.driver, influenceOffsets: $0.influenceOffsets.map { $0.map(mirroredPoint) })
        })
    }
    let original = try kinematics.evaluate(values: values, points: points)
    let reflected = try mirrored.evaluate(values: values, points: mirroredPoints)
    #expect(try kinematics.cmcWeights(values: values) == mirrored.cmcWeights(values: values))
    for point in points.indices {
        #expect(simd_distance(polar * original.pointPositions[point], reflected.pointPositions[point]) < 2e-15)
        for parameter in values.indices {
            #expect(simd_distance(polar * original.pointJacobians[point][parameter],
                                  reflected.pointJacobians[point][parameter]) < 2e-15)
        }
    }
}

@Test
func cmcMaterialDomainQueryReportsEveryDriverWithoutChangingEvaluationErrors() throws {
    let identity = simd_quatd(vector: SIMD4<Double>(0, 0, 0, 1))
    let kinematics = try CMCHand(joints: [
        .init(parent: nil, translation: .zero, rotation: identity, scale: .one),
        .init(parent: 0, translation: .zero, rotation: identity, scale: .one),
        .init(parent: 0, translation: .zero, rotation: identity, scale: .one)
    ], rotations: [.init(joint: 1, axis: [0, 1, 0], range: -1...1),
                   .init(joint: 2, axis: [0, 0, 1], range: -1...1)], cmcDrivers: [
        .init(joint: 1, restLocalRotation: identity, side: .left),
        .init(joint: 2, restLocalRotation: identity, side: .right)
    ])
    #expect(try kinematics.cmcDomainViolations(values: [0.8, -0.8]).isEmpty)
    let violations = try kinematics.cmcDomainViolations(values: [0.81, -0.82])
    #expect(violations.map(\.driver) == [0, 1])
    #expect(violations.map(\.joint) == [1, 2])
    #expect(simd_distance(violations[0].canonicalRotationVector, [0, -0.81, 0]) < 2e-15)
    #expect(simd_distance(violations[1].canonicalRotationVector, [0, 0, -0.82]) < 2e-15)
    do {
        _ = try kinematics.cmcWeights(values: [0.81, -0.82])
        Issue.record("Domain query must not make unsupported material evaluation legal.")
    } catch PianoCMCCorrectiveField.Failure.outOfDomain(let coordinates) {
        #expect(coordinates == violations[0].canonicalRotationVector)
    }
    #expect(throws: CMCHand.Failure.invalidValue(1)) {
        try kinematics.cmcDomainViolations(values: [0.81, .nan])
    }
    #expect(throws: CMCHand.Failure.invalidValue(1)) {
        try kinematics.cmcDomainViolations(values: [0.81, 2])
    }
    #expect(throws: CMCHand.Failure.valueCount(expected: 2, actual: 1)) {
        try kinematics.cmcDomainViolations(values: [0.81])
    }
}

@Test
func cmcMaterialDomainQueryReportsAnUnsupportedFixedDriverWithoutClampingIt() throws {
    let identity = simd_quatd(vector: SIMD4<Double>(0, 0, 0, 1))
    let kinematics = try CMCHand(joints: [.init(parent: nil, translation: .zero,
        rotation: .init(angle: 0.81, axis: [1, 0, 0]), scale: .one)], rotations: [],
        cmcDrivers: [.init(joint: 0, restLocalRotation: identity, side: .right)])
    let violation = try #require(kinematics.cmcDomainViolations(values: []).first)
    #expect(violation.driver == 0 && violation.joint == 0)
    #expect(abs(violation.canonicalRotationVector.x - 0.81) < 2e-15)
    #expect(throws: PianoCMCCorrectiveField.Failure.outOfDomain(violation.canonicalRotationVector)) {
        try kinematics.positions(values: [], points: [])
    }
}

@Test
func cmcMaterialFixedDriverStillEvaluatesItsNonzeroFieldWithoutMovableDependencies() throws {
    let identity = simd_quatd(vector: SIMD4<Double>(0, 0, 0, 1))
    let kinematics = try CMCHand(joints: [.init(parent: nil, translation: [0.3, 0.2, 0.1],
        rotation: identity, scale: [1, 1, 1])],
        rotations: [.init(joint: 0, axis: [0, 0, 1], range: 0.2...0.2)],
        cmcDrivers: [.init(joint: 0, restLocalRotation: identity, side: .right)])
    var offsets = Array(repeating: SIMD4<Double>.zero, count: 27)
    offsets[26] = [0.03, -0.02, 0.01, 0.4]
    let point = CMCHand.MaterialPoint(influences: [.init(joint: 0, localPosition: [0.1, 0.05, 0.02, 1], weight: 0.7)],
        cmcCorrection: .init(driver: 0, influenceOffsets: [offsets]))
    let evaluation = try kinematics.evaluate(values: [0.2], points: [point])
    let weights = try kinematics.cmcWeights(values: [0.2])[0]
    #expect(weights[26] != 0)
    #expect(try kinematics.parameterDependencies(of: point).isEmpty)
    let local = point.influences[0].localPosition + weights[26] * offsets[26]
    let expected = 0.7 * (evaluation.worldMatrices[0] * local)
    #expect(evaluation.pointPositions[0] == SIMD3(expected.x, expected.y, expected.z))
    #expect(simd_length(evaluation.pointJacobians[0][0]) > 0)
}
