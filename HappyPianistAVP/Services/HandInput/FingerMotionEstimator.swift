import Foundation
import simd
import Practice

struct FingerMotionEstimate: Equatable {
    enum Status: Equatable {
        case initializing
        case valid
        case invalidInterval
        case trackingJump
        case lowConfidence
    }

    let status: Status
    let position: SIMD3<Float>
    let previousPosition: SIMD3<Float>?
    let sampleIntervalSeconds: TimeInterval?
    let normalVelocityMetersPerSecond: Float?
    let normalAccelerationMetersPerSecondSquared: Float?
    let confidence: Float

    var isPositionReliable: Bool {
        status == .initializing || status == .valid
    }

    var hasValidMotion: Bool {
        status == .valid
    }
}

struct FingerMotionEstimator {
    private struct State {
        let position: SIMD3<Float>
        let timestamp: PerformanceMonotonicInstant
        let normalVelocityMetersPerSecond: Float?
    }

    private let minimumSampleIntervalSeconds: TimeInterval
    private let maximumSampleIntervalSeconds: TimeInterval
    private let maximumTrackingJumpMeters: Float
    private let minimumConfidence: Float
    private var stateByFinger: [TrackedFingerID: State] = [:]

    // 这些仅是 ARKit 样本合理性范围，不是钢琴触键校准。
    // Add a tracked-device profile only if another hand provider has different timing or jump characteristics.
    init(
        minimumSampleIntervalSeconds: TimeInterval = 1.0 / 240.0,
        maximumSampleIntervalSeconds: TimeInterval = FingerTipsSnapshot.maximumSampleAge,
        maximumTrackingJumpMeters: Float = 0.15,
        minimumConfidence: Float = 0.5
    ) {
        self.minimumSampleIntervalSeconds = max(0, minimumSampleIntervalSeconds)
        self.maximumSampleIntervalSeconds = max(self.minimumSampleIntervalSeconds, maximumSampleIntervalSeconds)
        self.maximumTrackingJumpMeters = max(0, maximumTrackingJumpMeters)
        self.minimumConfidence = min(1, max(0, minimumConfidence))
    }

    mutating func estimate(
        fingerID: TrackedFingerID,
        position: SIMD3<Float>,
        at delivery: PerformanceMonotonicInstant,
        sampleTime: Double? = nil,
        confidence: Float = 1
    ) -> FingerMotionEstimate {
        let clampedConfidence = min(1, max(0, confidence))
        guard clampedConfidence >= minimumConfidence else {
            stateByFinger.removeValue(forKey: fingerID)
            return estimateWithoutMotion(
                status: .lowConfidence,
                position: position,
                confidence: clampedConfidence
            )
        }

        let timestamp = sampleTime.map { PerformanceMonotonicInstant(seconds: $0) } ?? delivery
        // A snapshot contains both hands, but ARKit updates only one at a time.
        // Keep an unchanged sample available for holds without inventing velocity.
        if sampleTime != nil, let last = stateByFinger[fingerID],
           last.timestamp == timestamp, last.position == position {
            return estimateWithoutMotion(status: .initializing, position: position, confidence: clampedConfidence)
        }
        guard let previous = stateByFinger[fingerID] else {
            stateByFinger[fingerID] = State(
                position: position,
                timestamp: timestamp,
                normalVelocityMetersPerSecond: nil
            )
            return estimateWithoutMotion(status: .initializing, position: position, confidence: clampedConfidence)
        }

        let intervalNanoseconds = timestamp.nanoseconds - previous.timestamp.nanoseconds
        let interval = TimeInterval(intervalNanoseconds) / 1_000_000_000
        guard interval > 0, interval <= maximumSampleIntervalSeconds else {
            stateByFinger[fingerID] = State(
                position: position,
                timestamp: timestamp,
                normalVelocityMetersPerSecond: nil
            )
            return estimateWithoutMotion(
                status: .invalidInterval,
                position: position,
                previousPosition: previous.position,
                sampleIntervalSeconds: interval,
                confidence: clampedConfidence
            )
        }
        guard interval >= minimumSampleIntervalSeconds else {
            return estimateWithoutMotion(
                status: .invalidInterval,
                position: position,
                previousPosition: previous.position,
                sampleIntervalSeconds: interval,
                confidence: clampedConfidence
            )
        }

        let delta = position - previous.position
        guard simd_length(delta) <= maximumTrackingJumpMeters else {
            stateByFinger[fingerID] = State(
                position: position,
                timestamp: timestamp,
                normalVelocityMetersPerSecond: nil
            )
            return estimateWithoutMotion(
                status: .trackingJump,
                position: position,
                previousPosition: previous.position,
                sampleIntervalSeconds: interval,
                confidence: clampedConfidence
            )
        }

        let normalVelocity = delta.y / Float(interval)
        let normalAcceleration = previous.normalVelocityMetersPerSecond.map {
            (normalVelocity - $0) / Float(interval)
        }
        stateByFinger[fingerID] = State(
            position: position,
            timestamp: timestamp,
            normalVelocityMetersPerSecond: normalVelocity
        )
        return FingerMotionEstimate(
            status: .valid,
            position: position,
            previousPosition: previous.position,
            sampleIntervalSeconds: interval,
            normalVelocityMetersPerSecond: normalVelocity,
            normalAccelerationMetersPerSecondSquared: normalAcceleration,
            confidence: clampedConfidence
        )
    }

    mutating func retainOnly(_ fingerIDs: Set<TrackedFingerID>) {
        stateByFinger = stateByFinger.filter { fingerIDs.contains($0.key) }
    }

    mutating func reset() {
        stateByFinger.removeAll(keepingCapacity: true)
    }

    private func estimateWithoutMotion(
        status: FingerMotionEstimate.Status,
        position: SIMD3<Float>,
        previousPosition: SIMD3<Float>? = nil,
        sampleIntervalSeconds: TimeInterval? = nil,
        confidence: Float
    ) -> FingerMotionEstimate {
        FingerMotionEstimate(
            status: status,
            position: position,
            previousPosition: previousPosition,
            sampleIntervalSeconds: sampleIntervalSeconds,
            normalVelocityMetersPerSecond: nil,
            normalAccelerationMetersPerSecondSquared: nil,
            confidence: confidence
        )
    }
}
