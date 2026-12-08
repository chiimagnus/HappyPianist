import Foundation
import Practice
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
        let maximumPlaybackRate: Double
        let interpolation: String
    }
    struct Hashes: Decodable, Sendable {
        let performer, rig, piano, performance, geometry: String
        let performanceDocument, geometryDocument: String
        var values: [String] { [performer, rig, piano, performance, geometry, performanceDocument, geometryDocument] }
    }
    struct JointTransform: Decodable, Sendable {
        let position: [Double]
        let rotation: [Double]
        let scale: [Double]

        var isValid: Bool {
            Self.vector(position, count: 3) && Self.vector(rotation, count: 4)
                && Self.vector(scale, count: 3) && scale.allSatisfy { Float($0) > 0 }
                && abs(rotation.reduce(0) { $0 + $1 * $1 } - 1) < 0.001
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
    struct Binding: Decodable, Sendable {
        struct Joint: Decodable, Sendable {
            let name: String
            let parent: String?
            let rest: JointTransform
        }
        struct Morph: Decodable, Sendable {
            let mesh: String
            let source: RecitalSourcePrimitive
            let names: [String]
        }
        let joints: [Joint]
        let morphs: [Morph]

        func jointPaths() throws -> [String] {
            guard !joints.isEmpty, joints.count <= 256,
                  Set(joints.map(\.name)).count == joints.count,
                  joints.filter({ $0.parent == nil }).count == 1,
                  joints.allSatisfy({ !$0.name.isEmpty && !$0.name.contains("/") && $0.rest.isValid })
            else { throw RecitalCompleteMotionError.binding }
            let indexes = Dictionary(uniqueKeysWithValues: joints.enumerated().map { ($0.element.name, $0.offset) })
            var paths = [String?](repeating: nil, count: joints.count)
            var visiting = Set<Int>()
            func visit(_ index: Int) throws -> String {
                if let path = paths[index] { return path }
                guard visiting.insert(index).inserted else { throw RecitalCompleteMotionError.binding }
                let joint = joints[index]
                let path: String
                if let parent = joint.parent {
                    guard let parentIndex = indexes[parent] else { throw RecitalCompleteMotionError.binding }
                    path = try visit(parentIndex) + "/" + joint.name
                } else {
                    path = joint.name
                }
                visiting.remove(index)
                paths[index] = path
                return path
            }
            return try joints.indices.map(visit)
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
            var nativeRest: [JointTransform] = []
            for joint in joints {
                guard let source = declaredJoints[joint.name], source.parent == joint.parent else {
                    throw RecitalCompleteMotionError.binding
                }
                nativeRest.append(.init(position: source.translation.map(Double.init),
                                        rotation: source.rotation.map(Double.init), scale: source.scale.map(Double.init)))
            }
            let sourceWorlds = worldMatrices(joints.map(\.rest))
            let nativeWorlds = worldMatrices(nativeRest)
            for (source, native) in zip(sourceWorlds, nativeWorlds) {
                guard RecitalCompleteMotionDocument.maximumDifference(source, native) <= 0.0001 else {
                    throw RecitalCompleteMotionError.binding
                }
            }
            let meshes = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.source, $0) })
            guard Set(morphs.map(\.source)) == Set(assets.meshes.filter { !$0.morphChannels.isEmpty }.map(\.source)),
                  morphs.allSatisfy({ meshes[$0.source]?.morphChannels.map(\.name) == $0.names }) else {
                throw RecitalCompleteMotionError.binding
            }
        }

        func validate(_ pose: Pose) throws {
            guard pose.time.isFinite, pose.time >= 0, pose.joints.count == joints.count,
                  pose.morphs.count == morphs.count else { throw RecitalCompleteMotionError.shape }
            for (index, value) in pose.joints.enumerated() {
                let joint = joints[index]
                guard value.isValid, value.scale == joint.rest.scale,
                      joint.parent == nil || joint.name == "pelvis" || value.position == joint.rest.position
                else { throw RecitalCompleteMotionError.binding }
            }
            for (index, values) in pose.morphs.enumerated() {
                guard JointTransform.vector(values, count: morphs[index].names.count) else {
                    throw RecitalCompleteMotionError.shape
                }
            }
        }

        /// Kept at authored precision for source/native hierarchy checks, never used to repair a pose.
        func worldMatrices(_ transforms: [JointTransform]) -> [simd_double4x4] {
            let indexes = Dictionary(uniqueKeysWithValues: joints.enumerated().map { ($0.element.name, $0.offset) })
            var worlds = [simd_double4x4?](repeating: nil, count: joints.count)
            func world(_ index: Int) -> simd_double4x4 {
                if let matrix = worlds[index] { return matrix }
                let local = transforms[index].matrix
                let value = joints[index].parent.map { world(indexes[$0]!) * local } ?? local
                worlds[index] = value
                return value
            }
            return joints.indices.map(world)
        }
    }
    struct Pose: Decodable, Sendable {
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
        guard version == 5, motionContract.kind == "complete-local-trs/v1",
              motionContract.maximumPlaybackRate == 1.25,
              motionContract.interpolation == "linear-position-and-non-cmc-morph/slerp-local-rotation/pose-driven-cmc",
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
        for frame in frames {
            try binding.validate(frame.pose)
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

    /// Every primitive of an authored hand mesh instance uses the same thumb driver.
    /// Source node/mesh identity is explicit; display names and morph row order are not bindings.
    func cmcRowDrivers() throws -> [Int: Int] {
        guard hands.map(\.side) == ["left", "right"] else { throw RecitalCompleteMotionError.binding }
        let instances = try hands.map { hand -> RecitalSourcePrimitive in
            guard let first = hand.digits.first?.surface.source,
                  hand.digits.allSatisfy({ $0.surface.source.nodeIndex == first.nodeIndex
                      && $0.surface.source.meshIndex == first.meshIndex }) else {
                throw RecitalCompleteMotionError.binding
            }
            return first
        }
        guard instances[0].nodeIndex != instances[1].nodeIndex
                || instances[0].meshIndex != instances[1].meshIndex else {
            throw RecitalCompleteMotionError.binding
        }
        var rows: [Int: Int] = [:]
        for (row, morph) in binding.morphs.enumerated() {
            let matches = instances.indices.filter { index in
                instances[index].nodeIndex == morph.source.nodeIndex
                    && instances[index].meshIndex == morph.source.meshIndex
            }
            if let driver = matches.first {
                guard matches.count == 1 else { throw RecitalCompleteMotionError.binding }
                rows[row] = driver
            }
        }
        return rows
    }

    func validateBinding(_ assets: RecitalSpatialAssets) throws {
        try binding.validateAssets(assets)
        let meshes = Dictionary(uniqueKeysWithValues: assets.meshes.map { ($0.source, $0) })
        for (row, driver) in try cmcRowDrivers() {
            guard let mesh = meshes[binding.morphs[row].source],
                  mesh.nativeID.hasPrefix(driver == 0 ? "Performer_Hand_l_P" : "Performer_Hand_r_P") else {
                throw RecitalCompleteMotionError.binding
            }
        }
        for (handIndex, hand) in hands.enumerated() {
            for (digitIndex, digit) in hand.digits.enumerated() {
                guard let mesh = meshes[digit.surface.source], digit.surface.index < mesh.vertices,
                      mesh.nativeID.hasPrefix(handIndex == 0 ? "Performer_Hand_l_P" : "Performer_Hand_r_P") else {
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

/// One authored CMC field for numerical candidates and the sampled motion pose.
/// Native joint indices and native channel names remain the skin binding's responsibility.
struct RecitalCMCCorrectives: Sendable {
    static let sourceNames = (0...2).flatMap { x in
        (0...2).flatMap { y in (0...2).map { "CMC_SourceDetail_\(x)\(y)\($0)" } }
    }
    let drivers: [PianoCMCCorrectiveField.Driver]
    private let binding: RecitalCompleteMotionDocument.Binding
    private let rows: [(index: Int, driver: Int, channels: [Int])]

    init(binding: RecitalCompleteMotionDocument.Binding, rowDrivers: [Int: Int]) throws {
        _ = try binding.jointPaths()
        guard Set(rowDrivers.values) == [0, 1],
              rowDrivers.keys.allSatisfy({ binding.morphs.indices.contains($0) }) else {
            throw RecitalCompleteMotionError.binding
        }
        for (index, morph) in binding.morphs.enumerated() {
            if morph.names.contains(where: { $0.hasPrefix("CMC_SourceDetail_") }),
               rowDrivers[index] == nil { throw RecitalCompleteMotionError.binding }
        }
        var drivers: [PianoCMCCorrectiveField.Driver] = []
        for (side, suffix) in [(PianoCMCCorrectiveField.Side.left, "l"), (.right, "r")] {
            guard let joint = binding.joints.firstIndex(where: { $0.name == "thumb_1_\(suffix)" }) else {
                throw RecitalCompleteMotionError.binding
            }
            drivers.append(.init(joint: joint,
                restLocalRotation: simd_quatd(vector: SIMD4(binding.joints[joint].rest.rotation)), side: side))
        }
        self.drivers = drivers
        self.binding = binding
        rows = try rowDrivers.keys.sorted().map { row in
            let names = binding.morphs[row].names
            guard names.count == Self.sourceNames.count, Set(names) == Set(Self.sourceNames) else {
                throw RecitalCompleteMotionError.binding
            }
            let channels = try Self.sourceNames.map { name -> Int in
                guard let index = names.firstIndex(of: name) else { throw RecitalCompleteMotionError.binding }
                return index
            }
            return (row, rowDrivers[row]!, channels)
        }
    }

    func applying(to pose: RecitalCompleteMotionDocument.Pose) throws -> RecitalCompleteMotionDocument.Pose {
        try binding.validate(pose)
        let weights = try drivers.map { driver in
            try PianoCMCCorrectiveField.evaluate(driver: driver,
                currentLocalRotation: simd_quatd(vector: SIMD4(pose.joints[driver.joint].rotation))).weights
        }
        var morphs = pose.morphs
        for row in rows {
            for (channel, source) in row.channels.enumerated() {
                morphs[row.index][source] = weights[row.driver][channel]
            }
        }
        return .init(time: pose.time, joints: pose.joints, morphs: morphs)
    }

    func validate(_ pose: RecitalCompleteMotionDocument.Pose) throws {
        let expected = try applying(to: pose)
        for row in rows {
            guard pose.morphs[row.index].map(Float.init) == expected.morphs[row.index].map(Float.init) else {
                throw RecitalCompleteMotionError.binding
            }
        }
    }
}

/// Validates representation once; offline tests may inspect a track that fails production quality gates.
struct RecitalPerformerTrack: Sendable {
    let document: RecitalCompleteMotionDocument
    let jointPaths: [String]
    private let cmc: RecitalCMCCorrectives
    var binding: RecitalCompleteMotionDocument.Binding { document.binding }

    init(document: RecitalCompleteMotionDocument) throws {
        jointPaths = try document.validateShape()
        cmc = try .init(binding: document.binding, rowDrivers: document.cmcRowDrivers())
        for frame in document.frames { try cmc.validate(frame.pose) }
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
        let u = (time - a.time) / (b.time - a.time)
        let joints = zip(a.joints, b.joints).map { left, right in
            let q = simd_slerp(simd_quatd(vector: SIMD4(left.rotation)), simd_quatd(vector: SIMD4(right.rotation)), u).vector
            return RecitalCompleteMotionDocument.JointTransform(
                position: zip(left.position, right.position).map { $0 == $1 ? $0 : (1 - u) * $0 + u * $1 },
                rotation: [q.x, q.y, q.z, q.w], scale: left.scale)
        }
        let morphs = zip(a.morphs, b.morphs).map { left, right in
            zip(left, right).map { (1 - u) * $0 + u * $1 }
        }
        return try cmc.applying(to: .init(time: time, joints: joints, morphs: morphs))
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
