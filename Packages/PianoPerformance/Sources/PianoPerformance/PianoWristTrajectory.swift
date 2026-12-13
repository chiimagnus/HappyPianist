public struct PianoWristTrajectory: Sendable {
    public struct State: Equatable, Sendable {
        public let position: SIMD3<Double>
        public let velocity: SIMD3<Double>
        public let acceleration: SIMD3<Double>

        public init(position: SIMD3<Double>, velocity: SIMD3<Double>, acceleration: SIMD3<Double>) {
            self.position = position
            self.velocity = velocity
            self.acceleration = acceleration
        }
    }

    public enum Failure: Error, Equatable {
        case invalidTimeInterval
        case nonfiniteState
        case arithmeticOverflow
        case timeOutsideInterval
        case invalidSpeedBoundRequest
    }

    public struct SpeedBounds: Equatable, Sendable {
        public let lowerBound: Double
        public let upperBound: Double
        public let isConverged: Bool
        public let subdivisionCount: Int
    }

    public let startTime: Double
    public let endTime: Double
    public let duration: Double
    public let start: State
    public let end: State

    private let positionControls: [SIMD3<Double>]
    private let velocityControls: [SIMD3<Double>]
    private let accelerationControls: [SIMD3<Double>]
    private let boundedVelocityControls: [VectorInterval]

    // ponytail: 位置为米，时间为同一时基的秒，导数分别为米/秒、米/秒²。
    // 时长采用存储的 Double(endTime - startTime)；播放倍率由调用者统一换算时刻和导数。
    // 这是给定边界状态的五次 Hermite 段；机械事件不隐式改写导数，也不证明触键或碰撞可行。
    public init(startTime: Double, endTime: Double, start: State, end: State) throws {
        guard startTime.isFinite, endTime.isFinite, endTime > startTime,
              (endTime - startTime).isFinite else {
            throw Failure.invalidTimeInterval
        }
        guard Self.finite(start.position), Self.finite(start.velocity), Self.finite(start.acceleration),
              Self.finite(end.position), Self.finite(end.velocity), Self.finite(end.acceleration) else {
            throw Failure.nonfiniteState
        }
        let duration = endTime - startTime
        let delta = end.position - start.position
        let firstVelocity = start.velocity * duration
        let lastVelocity = end.velocity * duration
        let firstAcceleration = (start.acceleration * duration) * duration
        let lastAcceleration = (end.acceleration * duration) * duration
        let positionControls: [SIMD3<Double>] = [
            .zero,
            firstVelocity / 5,
            (firstVelocity / 5) * 2 + firstAcceleration / 20,
            delta - (lastVelocity / 5) * 2 + lastAcceleration / 20,
            delta - lastVelocity / 5,
            delta
        ]
        let velocityControls = [
            start.velocity,
            start.velocity + (start.acceleration * duration) / 4,
            (delta / duration) * 5 - start.velocity * 2 - end.velocity * 2
                + ((end.acceleration - start.acceleration) * duration) / 4,
            end.velocity - (end.acceleration * duration) / 4,
            end.velocity
        ]
        let accelerationControls = [
            start.acceleration,
            ((velocityControls[2] - velocityControls[1]) / duration) * 4,
            ((velocityControls[3] - velocityControls[2]) / duration) * 4,
            end.acceleration
        ]
        guard Self.finite(delta), Self.finite(firstVelocity), Self.finite(lastVelocity),
              Self.finite(firstAcceleration), Self.finite(lastAcceleration),
              positionControls.allSatisfy(Self.finite),
              positionControls.allSatisfy({ Self.finite(start.position + $0) }),
              velocityControls.allSatisfy(Self.finite),
              accelerationControls.allSatisfy(Self.finite) else {
            throw Failure.arithmeticOverflow
        }

        let v0 = VectorInterval(start.velocity), v1 = VectorInterval(end.velocity)
        let a0 = VectorInterval(start.acceleration), a1 = VectorInterval(end.acceleration)
        let boundedDelta = try VectorInterval(end.position).subtracting(VectorInterval(start.position))
        let middle = try boundedDelta.divided(by: duration).scaled(by: 5)
            .subtracting(v0.scaled(by: 2)).subtracting(v1.scaled(by: 2))
            .adding(a1.subtracting(a0).scaled(by: duration).divided(by: 4))
        self.boundedVelocityControls = try [
            v0,
            v0.adding(a0.scaled(by: duration).divided(by: 4)),
            middle,
            v1.subtracting(a1.scaled(by: duration).divided(by: 4)),
            v1
        ]
        self.startTime = startTime
        self.endTime = endTime
        self.duration = duration
        self.start = start
        self.end = end
        self.positionControls = positionControls
        self.velocityControls = velocityControls
        self.accelerationControls = accelerationControls
    }

    public func sample(at time: Double) throws -> State {
        guard time.isFinite, time >= startTime, time <= endTime else {
            throw Failure.timeOutsideInterval
        }
        if time == startTime { return start }
        if time == endTime { return end }
        let u = (time - startTime) / duration
        let state = State(
            position: start.position + Self.evaluate(positionControls, at: u),
            velocity: Self.evaluate(velocityControls, at: u),
            acceleration: Self.evaluate(accelerationControls, at: u)
        )
        guard Self.finite(state.position), Self.finite(state.velocity), Self.finite(state.acceleration) else {
            throw Failure.arithmeticOverflow
        }
        return state
    }

    // ponytail: 四次速度 Bézier 的控制点凸包给出上界，实际分割点给出下界。
    // 每步计算向外舍入；预算或浮点精度耗尽仍返回未决区间，不将采样最大值冒充峰值。
    // 绝对误差仍为米/秒；细分预算限定 0...4096，避免调用者触发无界计算。
    // 上界不超过门限才可证明此位置轨迹的速度通过；区间收敛不等于演奏可行。
    public func peakSpeedBounds(
        absoluteTolerance: Double = 1e-5,
        maximumSubdivisions: Int = 256
    ) throws -> SpeedBounds {
        guard absoluteTolerance.isFinite, absoluteTolerance >= 0,
              (0...4096).contains(maximumSubdivisions) else {
            throw Failure.invalidSpeedBoundRequest
        }
        var lower = try max(boundedVelocityControls[0].normLower(), boundedVelocityControls[4].normLower())
        var leaves = [SpeedLeaf(
            controls: boundedVelocityControls, start: 0, end: 1,
            upper: try Self.controlUpper(boundedVelocityControls)
        )]
        var count = 0
        while true {
            let index = leaves.indices.max { leaves[$0].upper < leaves[$1].upper }!
            let leaf = leaves[index]
            let upper = leaf.upper
            guard lower <= upper else { throw Failure.arithmeticOverflow }
            if upper - lower <= absoluteTolerance || count == maximumSubdivisions {
                return SpeedBounds(
                    lowerBound: lower, upperBound: upper,
                    isConverged: upper - lower <= absoluteTolerance, subdivisionCount: count
                )
            }
            let middle = leaf.start + (leaf.end - leaf.start) / 2
            if middle == leaf.start || middle == leaf.end {
                return SpeedBounds(lowerBound: lower, upperBound: upper, isConverged: false, subdivisionCount: count)
            }
            let (left, right) = try Self.split(leaf.controls)
            lower = try max(lower, left[4].normLower())
            leaves[index] = SpeedLeaf(
                controls: left, start: leaf.start, end: middle,
                upper: min(upper, try Self.controlUpper(left))
            )
            leaves.append(SpeedLeaf(
                controls: right, start: middle, end: leaf.end,
                upper: min(upper, try Self.controlUpper(right))
            ))
            count += 1
        }
    }

    private struct SpeedLeaf {
        let controls: [VectorInterval]
        let start: Double
        let end: Double
        let upper: Double
    }

    private static func finite(_ value: SIMD3<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }

    private static func evaluate(_ controls: [SIMD3<Double>], at u: Double) -> SIMD3<Double> {
        var level = controls
        for count in stride(from: level.count - 1, through: 1, by: -1) {
            for i in 0..<count {
                level[i] = level[i] * (1 - u) + level[i + 1] * u
            }
        }
        return level[0]
    }

    private static func controlUpper(_ controls: [VectorInterval]) throws -> Double {
        try controls.map { try $0.normUpper() }.max()!
    }

    private static func split(_ controls: [VectorInterval]) throws -> ([VectorInterval], [VectorInterval]) {
        var level = controls
        var left = [level[0]], right = [level[level.count - 1]]
        while level.count > 1 {
            level = try (0..<(level.count - 1)).map {
                try level[$0].midpoint(with: level[$0 + 1])
            }
            left.append(level[0])
            right.append(level[level.count - 1])
        }
        return (left, right.reversed())
    }

    private struct Interval: Sendable {
        let lower: Double
        let upper: Double

        init(_ value: Double) { lower = value; upper = value }
        private init(lower: Double, upper: Double) { self.lower = lower; self.upper = upper }
        private var isZero: Bool { lower == 0 && upper == 0 }

        private static func enclosing(_ lower: Double, _ upper: Double) throws -> Self {
            let low = lower.nextDown, high = upper.nextUp
            guard low.isFinite, high.isFinite else { throw Failure.arithmeticOverflow }
            return Self(lower: low, upper: high)
        }

        func adding(_ other: Self) throws -> Self {
            if isZero { return other }
            if other.isZero { return self }
            return try Self.enclosing(lower + other.lower, upper + other.upper)
        }

        func subtracting(_ other: Self) throws -> Self {
            if other.isZero { return self }
            if lower == upper && lower == other.lower && other.lower == other.upper { return Self(0) }
            return try Self.enclosing(lower - other.upper, upper - other.lower)
        }

        func scaled(by factor: Double) throws -> Self {
            if isZero || factor == 0 { return Self(0) }
            if factor == 1 { return self }
            if factor < 0 { return try Self.enclosing(upper * factor, lower * factor) }
            return try Self.enclosing(lower * factor, upper * factor)
        }

        func divided(by divisor: Double) throws -> Self {
            if isZero { return Self(0) }
            if divisor == 1 { return self }
            return try Self.enclosing(lower / divisor, upper / divisor)
        }

        func midpoint(with other: Self) throws -> Self {
            if lower == other.lower && upper == other.upper { return self }
            return try scaled(by: 0.5).adding(other.scaled(by: 0.5))
        }

        var minimumMagnitude: Double {
            lower <= 0 && upper >= 0 ? 0 : min(abs(lower), abs(upper))
        }

        var maximumMagnitude: Double { max(abs(lower), abs(upper)) }
    }

    private struct VectorInterval: Sendable {
        let x: Interval, y: Interval, z: Interval

        init(_ value: SIMD3<Double>) {
            x = Interval(value.x); y = Interval(value.y); z = Interval(value.z)
        }

        private init(_ x: Interval, _ y: Interval, _ z: Interval) { self.x = x; self.y = y; self.z = z }

        func adding(_ other: Self) throws -> Self {
            try Self(x.adding(other.x), y.adding(other.y), z.adding(other.z))
        }

        func subtracting(_ other: Self) throws -> Self {
            try Self(x.subtracting(other.x), y.subtracting(other.y), z.subtracting(other.z))
        }

        func scaled(by factor: Double) throws -> Self {
            try Self(x.scaled(by: factor), y.scaled(by: factor), z.scaled(by: factor))
        }

        func divided(by divisor: Double) throws -> Self {
            try Self(x.divided(by: divisor), y.divided(by: divisor), z.divided(by: divisor))
        }

        func midpoint(with other: Self) throws -> Self {
            try Self(x.midpoint(with: other.x), y.midpoint(with: other.y), z.midpoint(with: other.z))
        }

        func normLower() throws -> Double {
            try Self.norm([x.minimumMagnitude, y.minimumMagnitude, z.minimumMagnitude], upward: false)
        }

        func normUpper() throws -> Double {
            try Self.norm([x.maximumMagnitude, y.maximumMagnitude, z.maximumMagnitude], upward: true)
        }

        private static func norm(_ magnitudes: [Double], upward: Bool) throws -> Double {
            let scale = magnitudes.max()!
            if scale == 0 { return 0 }
            func rounded(_ value: Double) throws -> Double {
                let result = upward ? value.nextUp : max(0, value.nextDown)
                guard result.isFinite else { throw Failure.arithmeticOverflow }
                return result
            }
            var squares = 0.0
            for magnitude in magnitudes where magnitude != 0 {
                let ratio = try rounded(magnitude / scale)
                squares = try rounded(squares + rounded(ratio * ratio))
            }
            let root = try rounded(squares.squareRoot())
            return try rounded(scale * root)
        }
    }
}
