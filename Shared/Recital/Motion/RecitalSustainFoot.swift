import RealityKit
import simd

/// Foot poses calibrated against the actual sustain-pedal surface, sampled uniformly in pedal depth.
struct RecitalSustainFoot: Decodable, Sendable {
    let joints: [String]
    let depthRotations: [[[Float]]]

    struct Bound {
        let joints: [Int]
        let frames: [[simd_quatf]]

        func compose(depth: Float, into transforms: inout [Transform]) {
            let position = min(1, max(0, depth)) * Float(frames.count - 1)
            let lower = min(Int(position), frames.count - 2)
            let fraction = position - Float(lower)
            for (i, joint) in joints.enumerated() {
                transforms[joint].rotation = simd_slerp(frames[lower][i], frames[lower + 1][i], fraction)
            }
        }
    }

    func bind(paths: [String]) throws -> Bound {
        guard !joints.isEmpty, Set(joints).count == joints.count, depthRotations.count >= 2 else {
            throw RecitalCompleteMotionError.binding
        }
        let indices = try joints.map { path in
            guard let index = paths.firstIndex(of: path) else { throw RecitalCompleteMotionError.binding }
            return index
        }
        let frames = try depthRotations.map { row in
            guard row.count == indices.count else { throw RecitalCompleteMotionError.binding }
            return try row.map { values in
                guard values.count == 4, values.allSatisfy(\.isFinite),
                      abs(values.reduce(0, { $0 + $1 * $1 }) - 1) < 0.00001 else {
                    throw RecitalCompleteMotionError.binding
                }
                return simd_quatf(vector: SIMD4(values))
            }
        }
        return .init(joints: indices, frames: frames)
    }
}
