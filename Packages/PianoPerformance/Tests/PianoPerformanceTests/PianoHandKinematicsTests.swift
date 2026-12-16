import simd
import Testing
import PianoPerformance

private typealias Kinematics = PianoHandKinematics

@Test
func handKinematicsJacobianMatchesCentralDifferencesThroughOrderedScaledParents() throws {
    let fixture = handKinematicsFixture()
    let kinematics = try Kinematics(joints: fixture.joints, rotations: fixture.rotations)
    let samples: [[Double]] = [
        [0.17, -0.11, 0.23, -0.19, 0.13, 0.07],
        Array(repeating: 0, count: 6),
        [-0.41, 0.32, -0.37, 0.22, -0.28, 0.31]
    ]
    for values in samples {
        let result = try kinematics.evaluate(values: values, points: fixture.points)
        #expect(result.localMatrices.count == 4 && result.worldMatrices.count == 4)
        #expect(result.pointPositions.count == fixture.points.count)
        #expect(result.pointJacobians.allSatisfy { $0.count == values.count })
        for parameter in values.indices {
            var plus = values, minus = values
            let h = 1e-6
            plus[parameter] += h
            minus[parameter] -= h
            let positive = try kinematics.evaluate(values: plus, points: fixture.points)
            let negative = try kinematics.evaluate(values: minus, points: fixture.points)
            for point in fixture.points.indices {
                let difference = (positive.pointPositions[point] - negative.pointPositions[point]) / (2 * h)
                #expect(simd_length(difference - result.pointJacobians[point][parameter]) < 2e-9)
            }
        }
        // The material point on joint 2 cannot depend on the separate branch's joint 3 rotation.
        #expect(result.pointJacobians[0][4] == .zero)
    }
}

@Test
func handKinematicsSelectedColumnsPreserveLaterRotationsOfTheSameJoint() throws {
    let fixture = handKinematicsFixture()
    let kinematics = try Kinematics(joints: fixture.joints, rotations: fixture.rotations)
    let values = [0.17, -0.11, 0.23, -0.19, 0.13, 0.07]
    let full = try kinematics.evaluate(values: values, points: fixture.points).pointJacobians
    for i in 0...values.count {
        for j in i...values.count {
            let rows = try kinematics.pointJacobians(values: values, points: fixture.points, columns: i..<j)
            #expect(rows == full.map { Array($0[i..<j]) })
        }
    }
    for i in [-1, values.count] {
        #expect(throws: Kinematics.Failure.invalidRotation(i)) {
            try kinematics.pointJacobians(values: values, points: fixture.points, columns: i..<i + 1)
        }
    }
}

@Test
func handKinematicsUsesRestThenDeclaredRotationOrderAndScaleLast() throws {
    let fixture = handKinematicsFixture()
    let values = [0.17, -0.11, 0.23, -0.19, 0.13, 0.07]
    let kinematics = try Kinematics(joints: fixture.joints, rotations: fixture.rotations)
    let result = try kinematics.evaluate(values: values, points: [])
    let rest = fixture.joints[1]
    let expectedRotation = rest.rotation
        * simd_quatd(angle: values[0], axis: [0, 0, 1])
        * simd_quatd(angle: values[3], axis: [0, 1, 0])
        * simd_quatd(angle: values[5], axis: [1, 0, 0])
    var expected = simd_double4x4(expectedRotation)
    expected.columns.3 = SIMD4(rest.translation, 1)
    expected = expected * simd_double4x4(diagonal: SIMD4(rest.scale, 1))
    #expect(handMatrixDifference(result.localMatrices[1], expected) < 1e-12)
    #expect(handMatrixDifference(result.worldMatrices[2],
        result.localMatrices[0] * expected * result.localMatrices[2]) < 1e-12)
    for (index, joint) in fixture.joints.enumerated() {
        let offset = result.localMatrices[index].columns.3
        #expect(offset == SIMD4(joint.translation, 1))
    }
    #expect(result.pointPositions.isEmpty && result.pointJacobians.isEmpty)
}

@Test
func handKinematicsMirrorsPositionsAndJacobianUsingAxialRotationDirections() throws {
    let fixture = handKinematicsFixture()
    func polar(_ value: SIMD3<Double>) -> SIMD3<Double> { [-value.x, value.y, value.z] }
    func axial(_ value: SIMD3<Double>) -> SIMD3<Double> { [value.x, -value.y, -value.z] }
    let mirroredJoints = fixture.joints.map { joint in
        Kinematics.Joint(parent: joint.parent, translation: polar(joint.translation),
            rotation: simd_quatd(real: joint.rotation.real, imag: axial(joint.rotation.imag)), scale: joint.scale)
    }
    let mirroredRotations = fixture.rotations.map {
        Kinematics.Rotation(joint: $0.joint, axis: axial($0.axis), range: $0.range)
    }
    let mirroredPoints = fixture.points.map { point in
        Kinematics.MaterialPoint(influences: point.influences.map { influence in
            let p = influence.localPosition
            return .init(joint: influence.joint, localPosition: [-p.x, p.y, p.z, p.w], weight: influence.weight)
        })
    }
    let values = [0.17, -0.11, 0.23, -0.19, 0.13, 0.07]
    let left = try Kinematics(joints: fixture.joints, rotations: fixture.rotations)
        .evaluate(values: values, points: fixture.points)
    let right = try Kinematics(joints: mirroredJoints, rotations: mirroredRotations)
        .evaluate(values: values, points: mirroredPoints)
    let mirror = simd_double4x4(diagonal: [-1, 1, 1, 1])
    for index in fixture.joints.indices {
        #expect(handMatrixDifference(right.worldMatrices[index], mirror * left.worldMatrices[index] * mirror) < 1e-12)
    }
    for point in fixture.points.indices {
        #expect(simd_length(right.pointPositions[point] - polar(left.pointPositions[point])) < 1e-12)
        for parameter in values.indices {
            #expect(simd_length(right.pointJacobians[point][parameter]
                - polar(left.pointJacobians[point][parameter])) < 1e-12)
        }
    }
}

@Test
func handKinematicsPreservesLBSWeightsHomogeneousWAndRepeatedInfluences() throws {
    let kinematics = try Kinematics(joints: [handJoint(translation: [1, 2, 3], scale: [2, 3, 4])],
        rotations: [.init(joint: 0, axis: [0, 0, 1], range: -1...1)])
    let point = Kinematics.MaterialPoint(influences: [
        .init(joint: 0, localPosition: [1, 0, 0, 2], weight: 0.25),
        .init(joint: 0, localPosition: [0, 1, 0, 0], weight: 0.5),
        .init(joint: 0, localPosition: [.greatestFiniteMagnitude, 0, 0, 7], weight: 0)
    ])
    let angle = 0.2
    let result = try kinematics.evaluate(values: [angle], points: [point])
    let c = cos(angle), s = sin(angle)
    let expected = SIMD3(0.5 + 0.5 * c - 1.5 * s, 1 + 0.5 * s + 1.5 * c, 1.5)
    let derivative = SIMD3(-0.5 * s - 1.5 * c, 0.5 * c - 1.5 * s, 0)
    #expect(simd_length(result.pointPositions[0] - expected) < 1e-12)
    #expect(simd_length(result.pointJacobians[0][0] - derivative) < 1e-12)
    #expect(simd_length(result.pointPositions[0] - expected / 0.75) > 0.1)
    #expect(simd_length(result.pointPositions[0] - expected / 0.5) > 0.1)
}

@Test
func handKinematicsPreservesAcceptedQuaternionAndFixedTRSWithoutParameters() throws {
    let original = simd_quatd(angle: 0.37, axis: simd_normalize(SIMD3(1.0, 2.0, -1.0)))
    let imported = simd_quatd(vector: original.vector * (1 + 1e-8))
    let joint = handJoint(translation: [0.3, -0.2, 0.7], rotation: imported, scale: [-1.2, 0.9, 1.3])
    let kinematics = try Kinematics(joints: [joint], rotations: [])
    let point = Kinematics.MaterialPoint(influences: [.init(joint: 0, localPosition: [0.1, 0.2, 0.3, 1], weight: 1)])
    let result = try kinematics.evaluate(values: [], points: [point])
    var expected = simd_double4x4(imported)
    expected.columns.3 = SIMD4(joint.translation, 1)
    expected = expected * simd_double4x4(diagonal: SIMD4(joint.scale, 1))
    #expect(handMatrixDifference(result.localMatrices[0], expected) == 0)
    #expect(handMatrixDifference(result.worldMatrices[0], expected) == 0)
    #expect(result.pointJacobians.count == 1 && result.pointJacobians[0].isEmpty)
    #expect(kinematics.joints[0].rotation.vector == imported.vector)
}

@Test
func handKinematicsAcceptsClosedDomainEndpointsAndRejectsOutOfDomainValues() throws {
    let kinematics = try Kinematics(joints: [handJoint()],
        rotations: [.init(joint: 0, axis: [1, 0, 0], range: -0.5...0.5)])
    for endpoint in [-0.5, 0.5] {
        #expect(try kinematics.evaluate(values: [endpoint], points: []).localMatrices.count == 1)
    }
    for invalid in [(-0.5).nextDown, 0.5.nextUp, Double.nan, Double.infinity, -Double.infinity] {
        #expect(throws: Kinematics.Failure.invalidValue(0)) {
            try kinematics.evaluate(values: [invalid], points: [])
        }
    }
    #expect(throws: Kinematics.Failure.valueCount(expected: 1, actual: 0)) {
        try kinematics.evaluate(values: [], points: [])
    }
    #expect(throws: Kinematics.Failure.valueCount(expected: 1, actual: 2)) {
        try kinematics.evaluate(values: [0, 0], points: [])
    }
    let fixed = try Kinematics(joints: [handJoint()],
        rotations: [.init(joint: 0, axis: [0, 1, 0], range: 0...0)])
    #expect(try fixed.evaluate(values: [0], points: []).localMatrices.count == 1)
}

@Test
func handKinematicsRejectsInvalidSkeletonTransformsAndRotationDefinitions() throws {
    #expect(throws: Kinematics.Failure.invalidSkeleton) { try Kinematics(joints: [], rotations: []) }
    #expect(throws: Kinematics.Failure.invalidSkeleton) {
        try Kinematics(joints: [handJoint(), handJoint()], rotations: [])
    }
    for parent in [-1, 1, 2] {
        #expect(throws: Kinematics.Failure.invalidJoint(1)) {
            try Kinematics(joints: [handJoint(), handJoint(parent: parent)], rotations: [])
        }
    }
    #expect(throws: Kinematics.Failure.invalidJoint(0)) {
        try Kinematics(joints: [handJoint(parent: 0), handJoint()], rotations: [])
    }
    let invalidJoints: [Kinematics.Joint] = [
        handJoint(translation: [.nan, 0, 0]), handJoint(translation: [0, .infinity, 0]),
        handJoint(scale: [1, 0, 1]), handJoint(scale: [1, 1, .nan]), handJoint(scale: [.infinity, 1, 1]),
        handJoint(rotation: simd_quatd(real: 0, imag: .zero)),
        handJoint(rotation: simd_quatd(real: 2, imag: .zero)),
        handJoint(rotation: simd_quatd(vector: [0, .nan, 0, 1]))
    ]
    for joint in invalidJoints {
        #expect(throws: Kinematics.Failure.invalidJoint(0)) { try Kinematics(joints: [joint], rotations: []) }
    }
    let invalidRotations: [Kinematics.Rotation] = [
        .init(joint: -1, axis: [1, 0, 0], range: -1...1),
        .init(joint: 1, axis: [1, 0, 0], range: -1...1),
        .init(joint: 0, axis: .zero, range: -1...1),
        .init(joint: 0, axis: [2, 0, 0], range: -1...1),
        .init(joint: 0, axis: [0, .nan, 0], range: -1...1),
        .init(joint: 0, axis: [1, 0, 0], range: 0...Double.infinity),
        .init(joint: 0, axis: [1, 0, 0], range: -Double.infinity...0)
    ]
    for rotation in invalidRotations {
        #expect(throws: Kinematics.Failure.invalidRotation(0)) {
            try Kinematics(joints: [handJoint()], rotations: [rotation])
        }
    }
}

@Test
func handKinematicsRejectsIncompleteOrInvalidMaterialInfluencesIncludingZeroWeightEntries() throws {
    let kinematics = try Kinematics(joints: [handJoint()], rotations: [])
    let invalid: [[Kinematics.Influence]] = [
        [], [.init(joint: -1, localPosition: [0, 0, 0, 1], weight: 1)],
        [.init(joint: 1, localPosition: [0, 0, 0, 1], weight: 0),
         .init(joint: 0, localPosition: [0, 0, 0, 1], weight: 1)],
        [.init(joint: 0, localPosition: [.infinity, 0, 0, 1], weight: 1)],
        [.init(joint: 0, localPosition: [0, 0, 0, .nan], weight: 1)],
        [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: -0.1)],
        [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: .infinity)],
        [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: .nan)],
        [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: 0)],
        [.init(joint: 0, localPosition: [0, 0, 0, 1], weight: .greatestFiniteMagnitude),
         .init(joint: 0, localPosition: [0, 0, 0, 1], weight: .greatestFiniteMagnitude)]
    ]
    for influences in invalid {
        #expect(throws: Kinematics.Failure.invalidMaterialPoint(0)) {
            try kinematics.evaluate(values: [], points: [.init(influences: influences)])
        }
    }
}

@Test
func handKinematicsRejectsNonfiniteComputedTransformsAndMaterialPositions() throws {
    let scaleOverflow = try Kinematics(joints: [
        handJoint(scale: [.greatestFiniteMagnitude, 1, 1]), handJoint(parent: 0, scale: [2, 1, 1])
    ], rotations: [])
    #expect(throws: Kinematics.Failure.nonfiniteEvaluation) {
        try scaleOverflow.evaluate(values: [], points: [])
    }
    let pointOverflow = try Kinematics(joints: [handJoint(translation: [.greatestFiniteMagnitude, 0, 0])], rotations: [])
    #expect(throws: Kinematics.Failure.nonfiniteEvaluation) {
        try pointOverflow.evaluate(values: [], points: [.init(influences: [
            .init(joint: 0, localPosition: [0, 0, 0, 2], weight: 1)
        ])])
    }
}

@Test
func handKinematicsForwardPathPreservesExactFKLBSAndValidation() throws {
    let fixture = handKinematicsFixture()
    let kinematics = try Kinematics(joints: fixture.joints, rotations: fixture.rotations)
    for values in [[0.17, -0.11, 0.23, -0.19, 0.13, 0.07], Array(repeating: 0.0, count: 6)] {
        let positions = try kinematics.positions(values: values, points: fixture.points)
        let evaluated = try kinematics.evaluate(values: values, points: fixture.points)
        #expect(positions == evaluated.pointPositions)
        for points in [fixture.points, []] {
            let pose = try kinematics.pose(values: values, points: points)
            #expect(pose.pointPositions == (points.isEmpty ? [] : positions))
            #expect(pose.worldMatrices == evaluated.worldMatrices)
        }
    }
    #expect(try kinematics.positions(values: Array(repeating: 0, count: 6), points: []).isEmpty)
    #expect(throws: Kinematics.Failure.valueCount(expected: 6, actual: 0)) {
        try kinematics.pose(values: [], points: fixture.points)
    }
    #expect(throws: Kinematics.Failure.invalidValue(0)) {
        try kinematics.positions(values: [.nan, 0, 0, 0, 0, 0], points: fixture.points)
    }
    #expect(throws: Kinematics.Failure.invalidMaterialPoint(0)) {
        try kinematics.pose(values: Array(repeating: 0, count: 6), points: [.init(influences: [])])
    }
}

private func handJoint(parent: Int? = nil, translation: SIMD3<Double> = .zero,
                       rotation: simd_quatd = simd_quatd(real: 1, imag: .zero),
                       scale: SIMD3<Double> = SIMD3(repeating: 1)) -> Kinematics.Joint {
    .init(parent: parent, translation: translation, rotation: rotation, scale: scale)
}

private func handKinematicsFixture() -> (joints: [Kinematics.Joint], rotations: [Kinematics.Rotation], points: [Kinematics.MaterialPoint]) {
    let joints = [
        handJoint(translation: [0.4, -0.2, 0.7],
                  rotation: simd_quatd(angle: 0.23, axis: simd_normalize(SIMD3(1.0, 2.0, -1.0))), scale: [1.2, 0.8, 1.1]),
        handJoint(parent: 0, translation: [0.02, 0.11, -0.03],
                  rotation: simd_quatd(angle: -0.31, axis: [0, 0, 1]), scale: [0.7, 1.4, 0.9]),
        handJoint(parent: 1, translation: [0.01, 0.04, 0.005],
                  rotation: simd_quatd(angle: 0.19, axis: [1, 0, 0]), scale: [1.05, 0.95, 1.02]),
        handJoint(parent: 0, translation: [-0.06, 0.02, 0.03],
                  rotation: simd_quatd(angle: -0.14, axis: simd_normalize(SIMD3(2.0, -1.0, 0.5))), scale: [-0.9, 1.1, 1.3])
    ]
    let rotations: [Kinematics.Rotation] = [
        .init(joint: 1, axis: [0, 0, 1], range: -1...1),
        .init(joint: 0, axis: [0, 1, 0], range: -1...1),
        .init(joint: 2, axis: [1, 0, 0], range: -1...1),
        .init(joint: 1, axis: [0, 1, 0], range: -1...1),
        .init(joint: 3, axis: simd_normalize(SIMD3(1.0, -2.0, 1.0)), range: -1...1),
        .init(joint: 1, axis: [1, 0, 0], range: -1...1)
    ]
    let points: [Kinematics.MaterialPoint] = [
        .init(influences: [.init(joint: 2, localPosition: [0.015, -0.008, 0.004, 1], weight: 1)]),
        .init(influences: [.init(joint: 2, localPosition: [0.01, 0.02, -0.01, 1], weight: 0.35),
                           .init(joint: 1, localPosition: [0.04, -0.02, 0.03, 1], weight: 0.65)]),
        .init(influences: [.init(joint: 3, localPosition: [0.002, 0.005, 0.003, 0], weight: 0.6),
                           .init(joint: 0, localPosition: [0.1, 0, -0.1, 2], weight: 0.2)])
    ]
    return (joints, rotations, points)
}

private func handMatrixDifference(_ first: simd_double4x4, _ second: simd_double4x4) -> Double {
    (0..<4).flatMap { column in (0..<4).map { abs(first[column][$0] - second[column][$0]) } }.max() ?? 0
}
