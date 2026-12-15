import Foundation
import simd

struct RecitalSourcePrimitive: Codable, Hashable, Sendable {
    let nodeIndex: Int
    let meshIndex: Int
    let primitiveIndex: Int

    var isValid: Bool { nodeIndex >= 0 && meshIndex >= 0 && primitiveIndex >= 0 }
}

enum RecitalCompleteMotionError: LocalizedError, Equatable {
    case shape, binding, identity, coverage, contact, unreviewed

    var errorDescription: String? {
        switch self {
        case .shape: "完整人物动作文件格式无效。"
        case .binding: "人物动作与实际骨骼或网格不一致。"
        case .identity: "人物动作不属于当前人物、钢琴或演奏版本。"
        case .coverage: "人物动作没有覆盖完整曲目。"
        case .contact: "人物触键动作与演奏事实不一致。"
        case .unreviewed: "完整人物动作尚未通过联合验收。"
        }
    }
}

/// The raw document is also readable by offline diagnostics. Production uses RecitalCompleteMotion.
struct RecitalCompleteMotionDocument: Decodable, Sendable {
    struct Contract: Decodable, Sendable {
        let kind: String
        let interpolation: String
    }
    struct Hashes: Decodable, Sendable {
        let performer, rig, piano, performance, geometry: String
        let performanceDocument, geometryDocument: String
        var values: [String] { [performer, rig, piano, performance, geometry, performanceDocument, geometryDocument] }
    }
    struct JointTransform: Codable, Sendable {
        let position: [Double]
        let rotation: [Double]
        let scale: [Double]

        var isValid: Bool {
            Self.vector(position, count: 3) && Self.vector(rotation, count: 4)
                && Self.vector(scale, count: 3) && scale.allSatisfy { Float($0) > 0 }
                && abs(rotation.reduce(0) { $0 + $1 * $1 } - 1) < 0.00001
        }

        var matrix: simd_double4x4 {
            var result = simd_double4x4(simd_quatd(vector: SIMD4(rotation)))
            for axis in 0..<3 { result[axis] *= scale[axis] }
            result[3] = SIMD4(position[0], position[1], position[2], 1)
            return result
        }

        static func vector(_ value: [Double], count: Int) -> Bool {
            value.count == count && value.allSatisfy { $0.isFinite && Float($0).isFinite }
        }
    }
    struct Binding: Codable, Sendable {
        struct Joint: Codable, Sendable {
            let name: String
            let parent: String?
            let rest: JointTransform
            /// Only parentage compensation is permitted; this is not a free translation channel.
            var anatomicalParent: String? = nil
        }
        struct Morph: Codable, Sendable {
            let mesh: String
            let source: RecitalSourcePrimitive
            let names: [String]
        }
        let joints: [Joint]
        let morphs: [Morph]

        func jointPaths() throws -> [String] {
            guard !joints.isEmpty,
                  Set(joints.map(\.name)).count == joints.count,
                  joints.filter({ $0.parent == nil }).count == 1,
                  joints.allSatisfy({ !$0.name.isEmpty && !$0.name.contains("/") && $0.rest.isValid })
            else { throw RecitalCompleteMotionError.binding }
            let indexes = Dictionary(uniqueKeysWithValues: joints.enumerated().map { ($0.element.name, $0.offset) })
            var paths = [String?](repeating: nil, count: joints.count)
            for index in joints.indices where paths[index] == nil {
                var chain: [Int] = []
                var visiting = Set<Int>()
                var cursor = index
                var parentPath: String?
                while paths[cursor] == nil {
                    guard visiting.insert(cursor).inserted else { throw RecitalCompleteMotionError.binding }
                    chain.append(cursor)
                    guard let parent = joints[cursor].parent else { break }
                    guard let parentIndex = indexes[parent] else { throw RecitalCompleteMotionError.binding }
                    cursor = parentIndex
                }
                parentPath = paths[cursor]
                for child in chain.reversed() {
                    let name = joints[child].name
                    let path = parentPath.map { $0 + "/" + name } ?? name
                    paths[child] = path
                    parentPath = path
                }
            }
            // Validate the anatomical hierarchy as well as the imported hierarchy.
            // A different parent is pinned by the independent asset contract.
            for joint in joints {
                if let parent = joint.anatomicalParent {
                    guard joint.parent != nil, parent != joint.parent, parent != joint.name,
                          indexes[parent] != nil else { throw RecitalCompleteMotionError.binding }
                }
            }
            for index in joints.indices {
                var cursor: Int? = index
                var visiting = Set<Int>()
                while let current = cursor {
                    guard visiting.insert(current).inserted else { throw RecitalCompleteMotionError.binding }
                    let joint = joints[current]
                    cursor = (joint.anatomicalParent ?? joint.parent).flatMap { indexes[$0] }
                }
            }
            return paths.compactMap { $0 }
        }

        /// Build the same pinned binding for research export and native publication.
        static func make(assets: RecitalSpatialAssets) throws -> Self {
            let value = Self(joints: assets.joints.map {
                .init(name: $0.name, parent: $0.parent,
                      rest: .init(position: $0.translation.map(Double.init), rotation: $0.rotation.map(Double.init),
                                  scale: $0.scale.map(Double.init)), anatomicalParent: $0.anatomicalParent)
            }, morphs: assets.meshes.filter { !$0.morphChannels.isEmpty }.map {
                .init(mesh: $0.name, source: $0.source, names: $0.morphChannels.map(\.name))
            })
            try value.validateAssets(assets)
            return value
        }

        /// Checks the authored binding independently of a native entity's current pose.
        func validateAssets(_ assets: RecitalSpatialAssets) throws {
            _ = try jointPaths()
            try assets.validate(keyboardHash: assets.geometry.sha256)
            guard morphs.count <= 128,
                  Set(morphs.map(\.source)).count == morphs.count,
                  Set(morphs.map(\.mesh)).count == morphs.count,
                  morphs.allSatisfy({ !$0.mesh.isEmpty && $0.source.isValid && !$0.names.isEmpty
                      && $0.names.allSatisfy({ !$0.isEmpty }) && Set($0.names).count == $0.names.count })
            else { throw RecitalCompleteMotionError.binding }
            let declaredJoints = Dictionary(uniqueKeysWithValues: assets.joints.map { ($0.name, $0) })
            guard Set(declaredJoints.keys) == Set(joints.map(\.name)) else {
                throw RecitalCompleteMotionError.binding
            }
            for joint in joints {
                guard let source = declaredJoints[joint.name], source.parent == joint.parent,
                      source.anatomicalParent == joint.anatomicalParent,
                      joint.rest.position == source.translation.map(Double.init),
                      joint.rest.scale == source.scale.map(Double.init) else {
                    throw RecitalCompleteMotionError.binding
                }
                let rotation = source.rotation.map(Double.init)
                guard joint.rest.rotation == rotation || joint.rest.rotation == rotation.map({ -$0 }) else {
                    throw RecitalCompleteMotionError.binding
                }
            }
            let meshes = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.source, $0) })
            guard Set(morphs.map(\.source)) == Set(assets.meshes.filter { !$0.morphChannels.isEmpty }.map(\.source)),
                  morphs.allSatisfy({ meshes[$0.source]?.morphChannels.map(\.name) == $0.names }) else {
                throw RecitalCompleteMotionError.binding
            }
        }

        struct PoseValidation: Sendable {
            struct Compensation: Sendable {
                let joint: Int
                let parent: Int
                let offset: SIMD4<Double>
            }
            let joints: [Joint]
            let morphCounts: [Int]
            let parents: [Int?]
            let geometricParents: [Int?]
            let order: [Int]
            let compensation: [Compensation]
            let compensationIndexes: [Int: Int]

            /// Numerical allowance for native Float parentage conversion, not a reach or contact tolerance.
            static let maximumCompensationErrorMeters = 0.000002

            /// Interpolate relative to the calibrated parent, then return native local rotations.
            /// Translation and scale still go through the same pinned native writer.
            func rotations(from a: [[Double]], to b: [[Double]], at u: Double) -> [[Double]] {
                func local(_ worlds: [simd_quatd], parents: [Int?]) -> [simd_quatd] {
                    worlds.enumerated().map { index, world in
                        parents[index].map { worlds[$0].inverse * world } ?? world
                    }
                }
                func world(_ locals: [simd_quatd], parents: [Int?]) -> [simd_quatd] {
                    var result = locals
                    for i in order {
                        if let parent = parents[i] { result[i] = result[parent] * locals[i] }
                    }
                    return result
                }
                func geometric(_ values: [[Double]]) -> [simd_quatd] {
                    let rotations = values.map { simd_normalize(simd_quatd(vector: SIMD4($0))) }
                    return local(world(rotations, parents: parents), parents: geometricParents)
                }
                let left = geometric(a), right = geometric(b)
                let sample = zip(left, right).map { simd_slerp($0, $1, u) }
                let native = local(world(sample, parents: geometricParents), parents: parents)
                return native.map {
                    let q = simd_normalize($0).vector
                    return [q.x, q.y, q.z, q.w]
                }
            }

            /// Construct from rotations only. Fixed channels come from the captured binding;
            /// serialized poses must still pass validate and are never repaired here.
            func jointTransforms(rotations: [[Double]]) throws -> [JointTransform] {
                guard rotations.count == joints.count else { throw RecitalCompleteMotionError.shape }
                var result = zip(joints, rotations).map { joint, rotation in
                    JointTransform(position: joint.rest.position, rotation: rotation, scale: joint.rest.scale)
                }
                guard result.allSatisfy(\.isValid) else { throw RecitalCompleteMotionError.binding }
                var worlds = Array(repeating: matrix_identity_double4x4, count: joints.count)
                for index in order {
                    let parent = parents[index].map { worlds[$0] } ?? matrix_identity_double4x4
                    if let row = compensationIndexes[index] {
                        let constraint = compensation[row]
                        let target = worlds[constraint.parent] * constraint.offset
                        let local = simd_inverse(parent) * target
                        guard local.x.isFinite, local.y.isFinite, local.z.isFinite, abs(local.w - 1) <= 1e-8 else {
                            throw RecitalCompleteMotionError.binding
                        }
                        result[index] = .init(position: [local.x, local.y, local.z],
                                              rotation: result[index].rotation, scale: result[index].scale)
                    }
                    worlds[index] = parent * result[index].matrix
                }
                guard result.allSatisfy(\.isValid) else { throw RecitalCompleteMotionError.binding }
                return result
            }

            func validate(_ pose: Pose) throws {
                guard pose.time.isFinite, pose.time >= 0, pose.joints.count == joints.count,
                      pose.morphs.count == morphCounts.count else { throw RecitalCompleteMotionError.shape }
                for (index, value) in pose.joints.enumerated() {
                    let joint = joints[index]
                    guard value.isValid, value.scale == joint.rest.scale,
                          joint.anatomicalParent != nil || value.position == joint.rest.position
                    else { throw RecitalCompleteMotionError.binding }
                }
                for (index, values) in pose.morphs.enumerated() {
                    guard JointTransform.vector(values, count: morphCounts[index]) else {
                        throw RecitalCompleteMotionError.shape
                    }
                }
                guard !compensation.isEmpty else { return }
                var worlds = Array(repeating: matrix_identity_double4x4, count: joints.count)
                for index in order {
                    worlds[index] = (parents[index].map { worlds[$0] } ?? matrix_identity_double4x4)
                        * pose.joints[index].matrix
                }
                for constraint in compensation {
                    let expected = worlds[constraint.parent] * constraint.offset
                    let actual = worlds[constraint.joint].columns.3
                    guard simd_length(SIMD3(actual.x - expected.x, actual.y - expected.y, actual.z - expected.z))
                            <= Self.maximumCompensationErrorMeters else { throw RecitalCompleteMotionError.binding }
                }
            }
        }

        /// Prepare immutable parent indexes and offsets once for a clip or native publisher.
        func poseValidation() throws -> PoseValidation {
            _ = try jointPaths()
            let indexes = Dictionary(uniqueKeysWithValues: joints.enumerated().map { ($0.element.name, $0.offset) })
            let parents = joints.map { $0.parent.flatMap { indexes[$0] } }
            let anatomicalParents = joints.map { $0.anatomicalParent.flatMap { indexes[$0] } }
            var order: [Int] = []
            var ready = Set<Int>()
            while order.count < joints.count {
                let before = order.count
                for index in joints.indices where !ready.contains(index) {
                    guard parents[index].map({ ready.contains($0) }) ?? true,
                          anatomicalParents[index].map({ ready.contains($0) }) ?? true else { continue }
                    ready.insert(index)
                    order.append(index)
                }
                guard order.count > before else { throw RecitalCompleteMotionError.binding }
            }
            let restWorlds = worldMatrices(joints.map(\.rest))
            let compensation = try joints.enumerated().compactMap { index, joint -> PoseValidation.Compensation? in
                guard let name = joint.anatomicalParent, let parent = indexes[name] else { return nil }
                let offset = simd_inverse(restWorlds[parent]) * restWorlds[index].columns.3
                guard offset.x.isFinite, offset.y.isFinite, offset.z.isFinite,
                      abs(offset.w - 1) <= 1e-8 else { throw RecitalCompleteMotionError.binding }
                return .init(joint: index, parent: parent, offset: offset)
            }
            return .init(joints: joints, morphCounts: morphs.map { $0.names.count }, parents: parents,
                         geometricParents: zip(anatomicalParents, parents).map { $0 ?? $1 },
                         order: order, compensation: compensation,
                         compensationIndexes: Dictionary(uniqueKeysWithValues: compensation.enumerated().map { ($0.element.joint, $0.offset) }))
        }

        func validate(_ pose: Pose) throws {
            try poseValidation().validate(pose)
        }

        /// Kept at authored precision for source/native hierarchy checks, never used to repair a pose.
        func worldMatrices(_ transforms: [JointTransform]) -> [simd_double4x4] {
            let indexes = Dictionary(uniqueKeysWithValues: joints.enumerated().map { ($0.element.name, $0.offset) })
            var worlds = [simd_double4x4?](repeating: nil, count: joints.count)
            // The hierarchy was validated before sampling; build parent chains iteratively.
            for index in joints.indices where worlds[index] == nil {
                var chain: [Int] = []
                var cursor = index
                while worlds[cursor] == nil {
                    chain.append(cursor)
                    guard let parent = joints[cursor].parent else { break }
                    cursor = indexes[parent]!
                }
                var parentWorld = worlds[cursor] ?? matrix_identity_double4x4
                for child in chain.reversed() {
                    parentWorld = parentWorld * transforms[child].matrix
                    worlds[child] = parentWorld
                }
            }
            return worlds.compactMap { $0 }
        }
    }
    struct Pose: Codable, Sendable {
        let time: Double
        let joints: [JointTransform]
        let morphs: [[Double]]
    }
    struct Contact: Decodable, Sendable {
        let ids: [String]
        let midi: Int
        let rest: [Double]
        let surfaceIndex: Int
    }
    struct Frame: Decodable, Sendable {
        let pose: Pose
        let contacts: [[Contact?]]
        private enum CodingKeys: String, CodingKey { case contacts }

        init(from decoder: Decoder) throws {
            pose = try Pose(from: decoder)
            contacts = try decoder.container(keyedBy: CodingKeys.self).decode([[Contact?]].self, forKey: .contacts)
        }
    }
    struct Hand: Decodable, Sendable {
        struct Digit: Decodable, Sendable {
            struct Surface: Decodable, Sendable {
                let mesh: String
                let source: RecitalSourcePrimitive
                let index: Int
            }
            let number: Int
            let normalLocal: [Double]
            let surface: Surface
        }
        let side: String
        let digits: [Digit]
    }
    struct Review: Decodable, Sendable {
        let violationCount: Int
        let remainingRequirements: [String]
        let checkedIntervals: Int
        let actualFrameSamples: Int
        private enum CodingKeys: String, CodingKey {
            case violations, remainingRequirements, checkedIntervals, actualFrameSamples
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let violations = try values.nestedUnkeyedContainer(forKey: .violations)
            guard let count = violations.count else { throw RecitalCompleteMotionError.shape }
            violationCount = count
            remainingRequirements = try values.decode([String].self, forKey: .remainingRequirements)
            checkedIntervals = try values.decode(Int.self, forKey: .checkedIntervals)
            actualFrameSamples = try values.decode(Int.self, forKey: .actualFrameSamples)
        }
    }
    let version: Int
    let motionContract: Contract
    let hashes: Hashes
    let sourceHashes: [String: String]
    let binding: Binding
    let frames: [Frame]
    let hands: [Hand]
    let review: Review

    func validateShape() throws -> [String] {
        guard version == 6, motionContract.kind == "complete-local-trs/v1",
              motionContract.interpolation == RecitalPoseSampling.interpolation,
              hashes.values.allSatisfy(RecitalSpatialAssets.isDigest),
              !sourceHashes.isEmpty, sourceHashes.values.allSatisfy(RecitalSpatialAssets.isDigest),
              frames.count >= 2, binding.morphs.count <= 128,
              Set(binding.morphs.map(\.source)).count == binding.morphs.count,
              Set(binding.morphs.map(\.mesh)).count == binding.morphs.count,
              binding.morphs.allSatisfy({ !$0.mesh.isEmpty && $0.source.isValid && !$0.names.isEmpty
                  && $0.names.allSatisfy({ !$0.isEmpty }) && Set($0.names).count == $0.names.count }),
              hands.map(\.side) == ["left", "right"],
              review.checkedIntervals == frames.count - 1, review.actualFrameSamples >= frames.count
        else { throw RecitalCompleteMotionError.shape }
        let paths = try binding.jointPaths()
        for hand in hands {
            guard hand.digits.map(\.number) == Array(1...5),
                  hand.digits.allSatisfy({ digit in
                      JointTransform.vector(digit.normalLocal, count: 3)
                          && abs(digit.normalLocal.reduce(0) { $0 + $1 * $1 } - 1) <= 0.001
                          && !digit.surface.mesh.isEmpty && digit.surface.source.isValid && digit.surface.index >= 0
                  }) else { throw RecitalCompleteMotionError.shape }
        }
        var previous = -Double.infinity
        let poseValidation = try binding.poseValidation()
        for frame in frames {
            try poseValidation.validate(frame.pose)
            guard frame.pose.time > previous, frame.contacts.count == 2,
                  frame.contacts.allSatisfy({ $0.count == 5 }) else { throw RecitalCompleteMotionError.shape }
            previous = frame.pose.time
            for contact in frame.contacts.flatMap({ $0 }).compactMap({ $0 }) {
                guard !contact.ids.isEmpty, contact.ids.allSatisfy({ !$0.isEmpty }),
                      Set(contact.ids).count == contact.ids.count, (21...108).contains(contact.midi),
                      JointTransform.vector(contact.rest, count: 3), contact.surfaceIndex >= 0
                else { throw RecitalCompleteMotionError.shape }
            }
        }
        return paths
    }

    func validateAssets(_ assets: RecitalSpatialAssets, performanceHash: String, keyboardHash: String) throws {
        guard hashes.performer == assets.performerSourceSha256, hashes.rig == assets.rigSourceSha256,
              hashes.piano == assets.pianoSourceSha256, hashes.performanceDocument == performanceHash,
              hashes.geometryDocument == keyboardHash, assets.geometry.sha256 == keyboardHash
        else { throw RecitalCompleteMotionError.identity }
        try validateBinding(assets)
    }

    func validateBinding(_ assets: RecitalSpatialAssets) throws {
        try binding.validateAssets(assets)
        let meshes = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.source, $0) })
        for (handIndex, hand) in hands.enumerated() {
            for (digitIndex, digit) in hand.digits.enumerated() {
                guard let mesh = meshes[digit.surface.source], digit.surface.index < mesh.vertices,
                      mesh.name == digit.surface.mesh,
                      mesh.hand == (handIndex == 0 ? .left : .right) else {
                    throw RecitalCompleteMotionError.binding
                }
                if let morph = binding.morphs.first(where: { $0.source == digit.surface.source }), morph.mesh != digit.surface.mesh {
                    throw RecitalCompleteMotionError.binding
                }
                for frame in frames {
                    if let contact = frame.contacts[handIndex][digitIndex], contact.surfaceIndex >= mesh.vertices {
                        throw RecitalCompleteMotionError.binding
                    }
                }
            }
        }
    }

    func validatePerformance(_ performance: RecitalPerformance) throws {
        guard performance.duration.isFinite, performance.duration > 0,
              abs(frames[0].pose.time) <= 1e-8,
              abs(frames[frames.count - 1].pose.time - performance.duration) <= 1e-8
        else { throw RecitalCompleteMotionError.coverage }
        _ = try RecitalPianoMotion(performance: performance)
        guard Set(performance.notes.map(\.id)).count == performance.notes.count,
              performance.notes.allSatisfy({ ["left", "right"].contains($0.hand) })
        else { throw RecitalCompleteMotionError.contact }
        for (side, hand) in hands.enumerated() {
            let notes = performance.notes.filter { $0.hand == hand.side }
            let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
            for note in notes {
                guard let start = note.attackStart, let end = note.releaseEnd else { throw RecitalCompleteMotionError.contact }
                for time in [start, note.time, note.release, end] {
                    var index = lowerBound(time)
                    if index > 0, index == frames.count ||
                        time - frames[index - 1].pose.time < frames[index].pose.time - time { index -= 1 }
                    guard index < frames.count, abs(frames[index].pose.time - time) < 1e-8 else {
                        throw RecitalCompleteMotionError.contact
                    }
                    // Compare against the canonical event time as well as the nearby frame's own time.
                    try validateContacts(frames[index], side: side, musicTime: time, notes: byID)
                }
            }
            for frame in frames {
                try validateContacts(frame, side: side, musicTime: frame.pose.time, notes: byID)
            }
        }
    }

    func validateContacts(_ frame: Frame, side: Int, musicTime: Double, notes: [String: RecitalPerformance.Note]) throws {
        let expected = notes.values.filter {
            guard let start = $0.attackStart, let end = $0.releaseEnd else { return false }
            return start <= musicTime && musicTime <= end
        }.map(\.id).sorted()
        let actual = frame.contacts[side].flatMap { $0?.ids ?? [] }.sorted()
        guard expected == actual else { throw RecitalCompleteMotionError.contact }
        for (finger, contact) in frame.contacts[side].enumerated() {
            guard let contact else { continue }
            for id in contact.ids {
                guard let note = notes[id], note.finger == finger + 1, note.midi == contact.midi else {
                    throw RecitalCompleteMotionError.contact
                }
            }
        }
    }

    func validateQuality() throws {
        guard review.violationCount == 0, review.remainingRequirements.isEmpty else {
            throw RecitalCompleteMotionError.unreviewed
        }
    }

    func lowerBound(_ time: Double) -> Int {
        var low = 0, high = frames.count
        while low < high {
            let middle = (low + high) / 2
            if frames[middle].pose.time < time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    static func maximumDifference(_ a: simd_double4x4, _ b: simd_double4x4) -> Double {
        (0..<4).flatMap { column in (0..<4).map { abs(a[column][$0] - b[column][$0]) } }.max() ?? 0
    }
}

/// Validates representation once; offline tests may inspect a track that fails production quality gates.
struct RecitalPerformerTrack: Sendable {
    let document: RecitalCompleteMotionDocument
    let jointPaths: [String]
    private let poseValidation: RecitalCompleteMotionDocument.Binding.PoseValidation
    var binding: RecitalCompleteMotionDocument.Binding { document.binding }

    init(document: RecitalCompleteMotionDocument) throws {
        jointPaths = try document.validateShape()
        poseValidation = try document.binding.poseValidation()
        self.document = document
    }

    func pose(at time: Double) throws -> RecitalCompleteMotionDocument.Pose? {
        guard time.isFinite else { return nil }
        try Task.checkCancellation()
        let frames = document.frames
        if time <= frames[0].pose.time { return frames[0].pose }
        if time >= frames[frames.count - 1].pose.time { return frames[frames.count - 1].pose }
        let right = document.lowerBound(time)
        let b = frames[right].pose
        if time == b.time { return b }
        let a = frames[right - 1].pose
        return try RecitalPoseSampling.interpolate(a, b, at: time, using: poseValidation)
    }
}

/// The sole production constructor binds actual documents and refuses incomplete or unreviewed motion.
struct RecitalCompleteMotion: Sendable {
    let track: RecitalPerformerTrack

    init(data: Data, assets: RecitalSpatialAssets, performance: RecitalPerformance,
         performanceHash: String, keyboardHash: String) throws {
        let document = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data)
        track = try RecitalPerformerTrack(document: document)
        try document.validateAssets(assets, performanceHash: performanceHash, keyboardHash: keyboardHash)
        try document.validatePerformance(performance)
        try document.validateQuality()
    }
}
