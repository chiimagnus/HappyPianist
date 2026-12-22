import Foundation

public struct RecitalHandRigSemantics: Codable, Sendable {
    public struct Chain: Codable, Sendable {
        public let arm: [String]
        public let digits: [[String]]
    }

    public struct Geometry: Codable, Sendable {
        public let bridges: [String: String]
        public let contactModelIDs: Set<String>?
    }

    private struct InvalidRig: LocalizedError {
        let errorDescription: String?
    }

    public let geometry: Geometry?
    public let version: Int
    public let modelSHA256: String
    public let left: Chain
    public let right: Chain

    public func validate(modelSHA256: String) throws {
        guard version == 1, self.modelSHA256 == modelSHA256 else {
            throw InvalidRig(errorDescription: "rig.json 的版本或模型身份与当前 USDZ 不一致。")
        }
        var used = Set<String>()
        for (side, chain) in [("left", left), ("right", right)] {
            guard chain.arm.count == 3, chain.digits.count == 5 else {
                throw InvalidRig(errorDescription: "\(side) 需要上臂、前臂、腕和五条手指链。")
            }
            for (index, digit) in chain.digits.enumerated() where digit.count < 3 {
                throw InvalidRig(errorDescription: "\(side).digits[\(index)] 至少需要三个关节。")
            }
            for joint in chain.arm + chain.digits.flatMap({ $0 }) {
                guard !joint.isEmpty, used.insert(joint).inserted else {
                    throw InvalidRig(errorDescription: "\(side) 的关节「\(joint)」为空或重复。")
                }
            }
        }
    }
}
