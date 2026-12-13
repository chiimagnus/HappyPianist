import Testing
@testable import PianoPerformance

private typealias WristTrajectory = PianoWristTrajectory

private func expectWristVector(
    _ actual: SIMD3<Double>, _ expected: SIMD3<Double>, tolerance: Double = 1e-11
) {
    for axis in 0..<3 { #expect(abs(actual[axis] - expected[axis]) <= tolerance) }
}

private func wristCubicState(_ time: Double) -> WristTrajectory.State {
    WristTrajectory.State(
        position: [0.01 * time, 0.003 * time * time, 0.002 * time * time * time],
        velocity: [0.01, 0.006 * time, 0.006 * time * time],
        acceleration: [0, 0.006, 0.012 * time]
    )
}

@Test func wristTrajectoryPreservesNonzeroDerivativesAcrossMechanicalTimes() throws {
    let times = [1.625, 1.67, 1.7983333333333336, 1.8333333333333335]
    let segments = try zip(times, times.dropFirst()).map {
        try WristTrajectory(
            startTime: $0, endTime: $1, start: wristCubicState($0), end: wristCubicState($1)
        )
    }
    for segment in segments {
        for u in [0.0, 0.125, 0.5, 0.875, 1.0] {
            let time = segment.startTime + u * segment.duration
            let actual = try segment.sample(at: time)
            let expected = wristCubicState(time)
            expectWristVector(actual.position, expected.position)
            expectWristVector(actual.velocity, expected.velocity)
            expectWristVector(actual.acceleration, expected.acceleration)
        }
    }
    for index in 1..<segments.count {
        let before = try segments[index - 1].sample(at: times[index])
        let after = try segments[index].sample(at: times[index])
        #expect(before == after)
        #expect(after.velocity.x == 0.01)
        #expect(after.acceleration.y == 0.006)
    }
}

@Test func wristTrajectoryMatchesLinearPositionAndPhysicalSpeed() throws {
    let velocity = SIMD3<Double>(3, -4, 0)
    let start = WristTrajectory.State(position: [1, 2, 3], velocity: velocity, acceleration: .zero)
    let end = WristTrajectory.State(position: [7, -6, 3], velocity: velocity, acceleration: .zero)
    let trajectory = try WristTrajectory(startTime: 10, endTime: 12, start: start, end: end)
    for time in [10.0, 10.25, 11, 11.75, 12] {
        let state = try trajectory.sample(at: time)
        expectWristVector(state.position, start.position + velocity * (time - 10))
        expectWristVector(state.velocity, velocity)
        expectWristVector(state.acceleration, .zero)
    }
    let bounds = try trajectory.peakSpeedBounds(absoluteTolerance: 1e-11, maximumSubdivisions: 0)
    #expect(bounds.lowerBound <= 5)
    #expect(bounds.upperBound >= 5)
    #expect(bounds.upperBound - bounds.lowerBound <= 1e-11)
    #expect(bounds.isConverged)
    #expect(bounds.subdivisionCount == 0)
}

@Test func wristTrajectoryZeroEndDerivativesRecoverKnownQuinticPeak() throws {
    let trajectory = try WristTrajectory(
        startTime: 0, endTime: 2,
        start: .init(position: .zero, velocity: .zero, acceleration: .zero),
        end: .init(position: [3, 4, 0], velocity: .zero, acceleration: .zero)
    )
    let middle = try trajectory.sample(at: 1)
    expectWristVector(middle.position, [1.5, 2, 0])
    expectWristVector(middle.velocity, [2.8125, 3.75, 0])
    expectWristVector(middle.acceleration, .zero)
    let coarse = try trajectory.peakSpeedBounds(absoluteTolerance: 1e-11, maximumSubdivisions: 0)
    let refined = try trajectory.peakSpeedBounds(absoluteTolerance: 1e-11, maximumSubdivisions: 1)
    let analyticPeak = 1.875 * 5 / 2
    #expect(!coarse.isConverged)
    #expect(refined.lowerBound <= analyticPeak)
    #expect(refined.upperBound >= analyticPeak)
    #expect(refined.upperBound < coarse.upperBound)
    #expect(refined.lowerBound > coarse.lowerBound)
    #expect(refined.isConverged)
    #expect(refined.subdivisionCount == 1)
}

@Test func wristTrajectoryZeroDisplacementDoesNotImplyZeroSpeed() throws {
    let state = WristTrajectory.State(position: .zero, velocity: [2, 0, 0], acceleration: .zero)
    let trajectory = try WristTrajectory(startTime: 0, endTime: 1, start: state, end: state)
    let bounds = try trajectory.peakSpeedBounds()
    #expect(bounds.lowerBound > 1.99)
    #expect(bounds.upperBound >= 2)
    #expect(try trajectory.sample(at: 0.5).velocity.x < 0)
}

@Test(arguments: [0.25, 1.25, 3.0])
func wristTrajectoryRetimingScalesBothDerivativesAndSpeedBounds(factor: Double) throws {
    let start = WristTrajectory.State(position: [-0.12, 0.78, 0.22], velocity: [0.3, -0.04, -0.15], acceleration: [0.5, 0.1, -0.3])
    let end = WristTrajectory.State(position: [-0.086, 0.786, 0.231], velocity: [0.22, 0.07, 0.08], acceleration: [-0.3, 0.25, 0.2])
    let original = try WristTrajectory(startTime: 1.67, endTime: 1.7983333333333336, start: start, end: end)
    func retimed(_ state: WristTrajectory.State) -> WristTrajectory.State {
        .init(position: state.position, velocity: state.velocity / factor, acceleration: state.acceleration / (factor * factor))
    }
    let scaled = try WristTrajectory(
        startTime: 10, endTime: 10 + original.duration * factor, start: retimed(start), end: retimed(end)
    )
    for u in [0.0, 0.125, 0.25, 0.5, 0.75, 0.875, 1.0] {
        let a = try original.sample(at: original.startTime + u * original.duration)
        let b = try scaled.sample(at: scaled.startTime + u * scaled.duration)
        expectWristVector(b.position, a.position, tolerance: 1e-12)
        expectWristVector(b.velocity, a.velocity / factor, tolerance: 1e-10)
        expectWristVector(b.acceleration, a.acceleration / (factor * factor), tolerance: 1e-8)
    }
    let a = try original.peakSpeedBounds(absoluteTolerance: 1e-7)
    let b = try scaled.peakSpeedBounds(absoluteTolerance: 1e-7 / factor)
    #expect(a.isConverged && b.isConverged)
    #expect(a.lowerBound / factor <= b.upperBound)
    #expect(b.lowerBound <= a.upperBound / factor)
}

@Test func wristTrajectoryCurvedVelocityHasBoundedPeak() throws {
    let trajectory = try WristTrajectory(
        startTime: -0.1, endTime: 0.1,
        start: .init(position: .zero, velocity: [0.2, 0.4, -0.1], acceleration: [2, -1, 0.5]),
        end: .init(position: [0.1, -0.03, 0.02], velocity: [-0.1, -0.2, 0.3], acceleration: [-1, 2, -0.5])
    )
    let coarse = try trajectory.peakSpeedBounds(absoluteTolerance: 1e-8, maximumSubdivisions: 0)
    let refined = try trajectory.peakSpeedBounds(absoluteTolerance: 1e-8)
    #expect(refined.isConverged)
    #expect(refined.upperBound <= coarse.upperBound)
    #expect(refined.lowerBound >= coarse.lowerBound)
    for index in 0...1000 {
        let velocity = try trajectory.sample(at: -0.1 + 0.2 * Double(index) / 1000).velocity
        let speed = (velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z).squareRoot()
        #expect(speed <= refined.upperBound)
    }
}

@Test func wristTrajectoryPrecisionOrBudgetExhaustionStaysUnresolved() throws {
    let trajectory = try WristTrajectory(
        startTime: 0, endTime: 2,
        start: .init(position: .zero, velocity: .zero, acceleration: .zero),
        end: .init(position: [3, 4, 0], velocity: .zero, acceleration: .zero)
    )
    let bounds = try trajectory.peakSpeedBounds(absoluteTolerance: 0, maximumSubdivisions: 1)
    #expect(bounds.lowerBound.isFinite && bounds.upperBound.isFinite)
    #expect(bounds.upperBound > bounds.lowerBound)
    #expect(!bounds.isConverged)
    #expect(bounds.subdivisionCount == 1)
}

@Test(arguments: [Double.leastNonzeroMagnitude, 1e300])
func wristTrajectoryConstantPositionAllowsFiniteExtremeDuration(duration: Double) throws {
    let state = WristTrajectory.State(position: [0.1, 0.2, 0.3], velocity: .zero, acceleration: .zero)
    let trajectory = try WristTrajectory(startTime: 0, endTime: duration, start: state, end: state)
    #expect(try trajectory.sample(at: 0) == state)
    #expect(try trajectory.sample(at: duration) == state)
    #expect(try trajectory.sample(at: duration / 2) == state)
    let bounds = try trajectory.peakSpeedBounds(absoluteTolerance: 0, maximumSubdivisions: 0)
    #expect(bounds.lowerBound == 0 && bounds.upperBound == 0)
    #expect(bounds.isConverged)
}

@Test(arguments: [1e-200, 1e200])
func wristTrajectorySpeedNormAvoidsSquaringOverflowOrUnderflow(speed: Double) throws {
    let velocity = SIMD3<Double>(speed, 0, 0)
    let trajectory = try WristTrajectory(
        startTime: 0, endTime: 1,
        start: .init(position: .zero, velocity: velocity, acceleration: .zero),
        end: .init(position: velocity, velocity: velocity, acceleration: .zero)
    )
    let bounds = try trajectory.peakSpeedBounds(absoluteTolerance: speed * 1e-12, maximumSubdivisions: 0)
    #expect(bounds.lowerBound <= speed && bounds.upperBound >= speed)
    #expect(bounds.lowerBound > 0)
    #expect(bounds.upperBound.isFinite && bounds.isConverged)
}

@Test func wristTrajectoryRejectsInvalidTimeIntervals() {
    let state = WristTrajectory.State(position: .zero, velocity: .zero, acceleration: .zero)
    let intervals: [(Double, Double)] = [
        (0, 0), (1, 0), (-.infinity, 0), (0, .infinity), (.nan, 1), (0, .nan),
        (-.greatestFiniteMagnitude, .greatestFiniteMagnitude)
    ]
    for (start, end) in intervals {
        #expect(throws: WristTrajectory.Failure.invalidTimeInterval) {
            try WristTrajectory(startTime: start, endTime: end, start: state, end: state)
        }
    }
}

@Test func wristTrajectoryRejectsEveryNonfiniteBoundaryComponent() {
    for value in [Double.nan, .infinity, -.infinity] {
        for field in 0..<6 {
            for axis in 0..<3 {
                var vectors = [SIMD3<Double>](repeating: .zero, count: 6)
                vectors[field][axis] = value
                let start = WristTrajectory.State(position: vectors[0], velocity: vectors[1], acceleration: vectors[2])
                let end = WristTrajectory.State(position: vectors[3], velocity: vectors[4], acceleration: vectors[5])
                #expect(throws: WristTrajectory.Failure.nonfiniteState) {
                    try WristTrajectory(startTime: 0, endTime: 1, start: start, end: end)
                }
            }
        }
    }
}

@Test func wristTrajectoryRejectsArithmeticOverflow() {
    let zero = WristTrajectory.State(position: .zero, velocity: .zero, acceleration: .zero)
    let largest = Double.greatestFiniteMagnitude
    let cases: [(Double, WristTrajectory.State, WristTrajectory.State)] = [
        (1, .init(position: [-largest, 0, 0], velocity: .zero, acceleration: .zero),
         .init(position: [largest, 0, 0], velocity: .zero, acceleration: .zero)),
        (1e-200, zero, .init(position: [1, 0, 0], velocity: .zero, acceleration: .zero)),
        (1e200, .init(position: .zero, velocity: .zero, acceleration: [1, 0, 0]), zero),
        (1, .init(position: .zero, velocity: [largest, 0, 0], acceleration: .zero), zero)
    ]
    for (duration, start, end) in cases {
        #expect(throws: WristTrajectory.Failure.arithmeticOverflow) {
            try WristTrajectory(startTime: 0, endTime: duration, start: start, end: end)
        }
    }
}

@Test func wristTrajectoryRejectsSamplingOutsideItsClosedInterval() throws {
    let start = wristCubicState(1), end = wristCubicState(2)
    let trajectory = try WristTrajectory(startTime: 1, endTime: 2, start: start, end: end)
    #expect(try trajectory.sample(at: 1) == start)
    #expect(try trajectory.sample(at: 2) == end)
    for time in [Double(1).nextDown, Double(2).nextUp, .nan, .infinity, -.infinity] {
        #expect(throws: WristTrajectory.Failure.timeOutsideInterval) { try trajectory.sample(at: time) }
    }
}

@Test func wristTrajectoryRejectsInvalidBoundRequests() throws {
    let trajectory = try WristTrajectory(
        startTime: 0, endTime: 1, start: wristCubicState(0), end: wristCubicState(1)
    )
    for tolerance in [-1.0, .nan, .infinity, -.infinity] {
        #expect(throws: WristTrajectory.Failure.invalidSpeedBoundRequest) {
            try trajectory.peakSpeedBounds(absoluteTolerance: tolerance)
        }
    }
    for budget in [-1, 4097, Int.max] {
        #expect(throws: WristTrajectory.Failure.invalidSpeedBoundRequest) {
            try trajectory.peakSpeedBounds(maximumSubdivisions: budget)
        }
    }
}
