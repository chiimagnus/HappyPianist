import Foundation
import Practice
import RealityKit
import simd

/// An anatomical interpretation of the imported skeleton, not a second character mesh.
/// Reparenting in the solver preserves every rest-world matrix and inverse bind.
struct RecitalNativeHandRig: Sendable {
    struct Semantics: Codable, Sendable {
        struct Chain: Codable, Sendable {
            /// Upper arm, forearm, wrist, in anatomical order.
            let arm: [String]
            /// Thumb through little finger; each chain starts at the metacarpal.
            let digits: [[String]]
        }
        let version: Int
        let modelSHA256: String
        let left: Chain
        let right: Chain

        func chain(_ side: RecitalSkinSurface.Hand) -> Chain { side == .left ? left : right }
        func validate(modelSHA256: String) throws {
            guard version == 1, self.modelSHA256 == modelSHA256 else { throw Failure.invalidSemantics }
            var all: [String] = []
            for side in RecitalSkinSurface.Hand.allCases {
                let chain = chain(side)
                guard chain.arm.count == 3, chain.digits.count == 5,
                      chain.digits.allSatisfy({ $0.count >= 3 }) else { throw Failure.invalidSemantics }
                all += chain.arm + chain.digits.flatMap { $0 }
            }
            guard all.allSatisfy({ !$0.isEmpty }), Set(all).count == all.count else {
                throw Failure.invalidSemantics
            }
        }
    }

    enum Failure: Error, Equatable {
        case invalidSemantics
        case missingJoint(String)
        case unsupportedTransform
        case invalidPose
        case invalidFingerPad(RecitalSkinSurface.Hand, Int)
    }

    struct Parameter: Sendable {
        let joint: String
        let axis: SIMD3<Double>
        let range: ClosedRange<Double>
    }

    /// Fixed material regions on the imported seated reference pose.
    /// These retain native triangle identity when the hand moves or the key changes.
    struct FingerPad: Sendable {
        struct Vertex: Hashable, Sendable {
            /// Lookup in the compact deformed hand surface, never an original native index.
            let part: Int
            let partID: String
            let index: Int
            let sourcePart: RecitalNativePartID
            let sourceIndex: Int
        }
        struct Face: Hashable, Sendable {
            let part: RecitalNativePartID
            let triangle: Int
        }

        let hand: RecitalSkinSurface.Hand
        let finger: Int
        let sourceFaces: [Face]
        let vertices: [Vertex]
        let triangles: [SIMD3<Int>]
        let material: [PianoHandKinematics.MaterialPoint]

        func contact(cap: PianoContactGeometry.KeyCap) -> PianoHandContactSolver.Contact {
            .init(vertices: material, triangles: triangles, cap: cap)
        }

        /// Measure the same original region on a newly deformed native Float surface.
        func measure(surfaces: [RecitalSkinSurface.Surface],
                     cap: PianoContactGeometry.KeyCap) throws -> PianoHandContactSolver.ContactSample {
            guard vertices.allSatisfy({ vertex in
                guard surfaces.indices.contains(vertex.part) else { return false }
                let surface = surfaces[vertex.part]
                guard let source = surface.source else { return false }
                return surface.hand == hand && surface.id == vertex.partID
                    && surface.positions.indices.contains(vertex.index)
                    && source.part == vertex.sourcePart
                    && source.vertexIndices.indices.contains(vertex.index)
                    && source.vertexIndices[vertex.index] == vertex.sourceIndex
            }) else {
                throw Failure.invalidFingerPad(hand, finger)
            }
            return try PianoHandContactSolver.measureContact(vertices: vertices.map {
                SIMD3<Double>(surfaces[$0.part].positions[$0.index])
            }, triangles: triangles, cap: cap)
        }
    }

    let semantics: Semantics
    let skin: RecitalSkinSurface
    let rest: RecitalSkinSurface.Pose
    let nativeRestWorlds: [simd_double4x4]
    private let nativeIndex: [String: Int]
    private let nativeToSemantic: [Int]
    private let semanticToNative: [Int]
    private let semanticJoints: [PianoHandKinematics.Joint]

    /// The caller supplies a pose from the actual imported rest model, before installing IK.
    init(semantics: Semantics, skin: RecitalSkinSurface, rest: RecitalSkinSurface.Pose) throws {
        try semantics.validate(modelSHA256: semantics.modelSHA256)
        guard rest.jointNames.count == skin.joints.count, rest.jointTransforms.count == skin.joints.count,
              Set(rest.jointNames).count == rest.jointNames.count,
              Set(rest.jointNames) == Set(skin.joints.map(\.name)) else { throw Failure.invalidPose }
        self.semantics = semantics
        self.skin = skin
        self.rest = rest
        let indexes = Dictionary(uniqueKeysWithValues: skin.joints.enumerated().map { ($0.element.name, $0.offset) })
        nativeIndex = indexes
        let poseIndexes = Dictionary(uniqueKeysWithValues: rest.jointNames.enumerated().map { ($0.element, $0.offset) })
        var worlds: [simd_double4x4] = []
        for joint in skin.joints {
            let local = Self.doubleMatrix(rest.jointTransforms[poseIndexes[joint.name]!])
            _ = try Self.trs(local)
            worlds.append((joint.parent.map { worlds[$0] } ?? matrix_identity_double4x4) * local)
        }
        nativeRestWorlds = worlds
        var parents = skin.joints.map(\.parent)
        func index(_ name: String) throws -> Int {
            guard let index = indexes[name] else { throw Failure.missingJoint(name) }
            return index
        }
        for side in RecitalSkinSurface.Hand.allCases {
            let chain = semantics.chain(side)
            for names in [chain.arm] + chain.digits.map({ [chain.arm[2]] + $0 }) {
                for (parent, child) in zip(names, names.dropFirst()) {
                    parents[try index(child)] = try index(parent)
                }
            }
        }

        // Stable topological order; authoring bones not in the anatomical map
        // keep their imported parents. Cycles or disconnected roots are invalid.
        var order: [Int] = [], mapped = Array(repeating: -1, count: parents.count)
        while order.count < parents.count {
            let count = order.count
            for i in parents.indices where mapped[i] == -1 {
                if let parent = parents[i], mapped[parent] == -1 { continue }
                mapped[i] = order.count
                order.append(i)
            }
            guard order.count > count else { throw Failure.invalidSemantics }
        }
        nativeToSemantic = mapped
        semanticToNative = order
        semanticJoints = try order.map { i in
            let parent = parents[i]
            let local = parent.map { simd_inverse(worlds[$0]) * worlds[i] } ?? worlds[i]
            let (translation, rotation, scale) = try Self.trs(local)
            return .init(parent: parent.map { mapped[$0] }, translation: translation,
                         rotation: rotation, scale: scale)
        }
    }

    /// Uses the same shared numerical solver for every calibrated character.
    func kinematics(parameters: [Parameter]) throws -> PianoHandKinematics {
        try .init(joints: semanticJoints, rotations: parameters.map { parameter in
            guard let index = nativeIndex[parameter.joint] else { throw Failure.missingJoint(parameter.joint) }
            return .init(joint: nativeToSemantic[index], axis: parameter.axis, range: parameter.range)
        })
    }

    func materialPoints() throws -> [[PianoHandKinematics.MaterialPoint]] {
        try skin.materialPoints(morphWeights: rest.morphWeights).map { part in
            part.map { point in
                .init(influences: point.influences.map {
                    .init(joint: nativeToSemantic[$0.joint], localPosition: $0.localPosition, weight: $0.weight)
                })
            }
        }
    }

    /// Preliminary palmar calibration of a seated reference hand. Do not select a new
    /// triangle during contact optimization. Distal weights establish finger ownership;
    /// the reference pose faces the real keyboard, so the downward faces are candidates.
    /// Final anatomical pad/normal and natural-domain validation remain separate.
    func fingerPads() throws -> [FingerPad] {
        let surfaces = try skin.deform(rest)
        let material = try materialPoints()
        var occupied: Set<FingerPad.Face> = []
        var result: [FingerPad] = []
        // The current seated assets expose the palmar side toward the keyboard.
        // A reference pose without an identifiable region requires new calibration.
        let minimumDistalWeight: Float = 0.2
        let minimumDownwardNormal: Float = 0.3
        for side in RecitalSkinSurface.Hand.allCases {
            for (offset, digit) in semantics.chain(side).digits.enumerated() {
                let finger = offset + 1
                guard let name = digit.last, let distal = nativeIndex[name] else {
                    throw Failure.invalidFingerPad(side, finger)
                }
                var faces: [FingerPad.Face] = [], vertices: [FingerPad.Vertex] = []
                var indices: [FingerPad.Vertex: Int] = [:]
                var triangles: [SIMD3<Int>] = []
                for (p, part) in skin.parts.enumerated() where part.hand == side {
                    try Task.checkCancellation()
                    guard let source = part.source else { throw Failure.invalidFingerPad(side, finger) }
                    let weights = part.positions.indices.map { vertex in
                        let start = vertex * part.influencesPerVertex
                        return part.influences[start..<(start + part.influencesPerVertex)]
                            .reduce(Float(0)) { $0 + ($1.joint == distal ? $1.weight : 0) }
                    }
                    let points = surfaces[p].positions
                    for t in stride(from: 0, to: part.triangles.count, by: 3) {
                        let a = Int(part.triangles[t]), b = Int(part.triangles[t + 1]), c = Int(part.triangles[t + 2])
                        guard min(weights[a], weights[b], weights[c]) >= minimumDistalWeight else { continue }
                        let normal = simd_cross(points[b] - points[a], points[c] - points[a])
                        let length = simd_length(normal)
                        guard length.isFinite, length > 0, normal.y / length <= -minimumDownwardNormal else { continue }
                        let face = FingerPad.Face(part: source.part, triangle: source.triangleIndices[t / 3])
                        guard occupied.insert(face).inserted else { throw Failure.invalidFingerPad(side, finger) }
                        faces.append(face)
                        let compact = [a, b, c].map { index -> Int in
                            let ref = FingerPad.Vertex(part: p, partID: part.id, index: index,
                                sourcePart: source.part, sourceIndex: source.vertexIndices[index])
                            if let existing = indices[ref] { return existing }
                            let id = vertices.count
                            indices[ref] = id
                            vertices.append(ref)
                            return id
                        }
                        triangles.append(SIMD3(compact[0], compact[1], compact[2]))
                    }
                }
                guard !faces.isEmpty else { throw Failure.invalidFingerPad(side, finger) }
                result.append(.init(hand: side, finger: finger, sourceFaces: faces, vertices: vertices,
                    triangles: triangles, material: vertices.map { material[$0.part][$0.index] }))
            }
        }
        return result
    }

    /// Conservative search coordinates relative to the captured pose, not a clinically
    /// or visually accepted range of motion. All axes are expressed in actual joint frames.
    func researchParameters(for side: RecitalSkinSurface.Hand) throws -> [Parameter] {
        let chain = semantics.chain(side)
        let upper = try position(joint: chain.arm[0])
        let elbow = try position(joint: chain.arm[1])
        let wrist = try position(joint: chain.arm[2])
        let down = simd_inverse(modelToContact) * SIMD4<Double>(0, -1, 0, 0)
        let palmar = SIMD3(down.x, down.y, down.z)
        var result: [Parameter] = []
        func append(_ name: String, _ axis: SIMD3<Double>, _ range: ClosedRange<Double>) throws {
            let length = simd_length(axis)
            guard length.isFinite, length > 1e-8 else { throw Failure.unsupportedTransform }
            result.append(.init(joint: name, axis: try localAxis(joint: name, modelAxis: axis / length), range: range))
        }
        for axis in [SIMD3<Double>(1, 0, 0), SIMD3<Double>(0, 1, 0), SIMD3<Double>(0, 0, 1)] {
            try append(chain.arm[0], axis, -0.6...0.6)
        }
        try append(chain.arm[1], simd_cross(elbow - upper, wrist - elbow), -0.5...0.5)
        try append(chain.arm[1], wrist - elbow, -0.5...0.5)
        let handDirection = try position(joint: chain.digits[2][1]) - wrist
        try append(chain.arm[2], simd_cross(handDirection, palmar), -0.4...0.4)
        try append(chain.arm[2], palmar, -0.3...0.3)
        for (finger, digit) in chain.digits.enumerated() {
            // The non-thumb metacarpals stay attached to the palm. Thumb CMC is movable.
            let first = finger == 0 ? 0 : 1
            for i in first..<digit.count {
                let current = try position(joint: digit[i])
                let direction: SIMD3<Double>
                if i + 1 < digit.count {
                    direction = try position(joint: digit[i + 1]) - current
                } else {
                    direction = current - (try position(joint: digit[i - 1]))
                }
                try append(digit[i], simd_cross(direction, palmar), -0.2...0.6)
                if i == first {
                    try append(digit[i], palmar, -0.2...0.2)
                }
            }
        }
        return result
    }

    var modelToContact: simd_double4x4 { Self.doubleMatrix(rest.modelToOutput) }

    /// Convert the solver's anatomical world matrices back to the imported local hierarchy.
    /// The same native skeleton and weights render the candidate. No shear is silently discarded.
    func nativePose(worlds: [simd_double4x4]) throws -> RecitalSkinSurface.Pose {
        guard worlds.count == semanticToNative.count else { throw Failure.invalidPose }
        let nativeWorlds = nativeToSemantic.map { worlds[$0] }
        let matrices = try skin.joints.enumerated().map { i, joint -> simd_float4x4 in
            let local = joint.parent.map { simd_inverse(nativeWorlds[$0]) * nativeWorlds[i] } ?? nativeWorlds[i]
            let (t, r, s) = try Self.trs(local)
            return Transform(scale: SIMD3<Float>(s), rotation: simd_quatf(vector: SIMD4<Float>(r.vector)),
                             translation: SIMD3<Float>(t)).matrix
        }
        return .init(jointNames: rest.jointNames,
                     jointTransforms: rest.jointNames.map { matrices[nativeIndex[$0]!] },
                     morphWeights: rest.morphWeights, modelToOutput: rest.modelToOutput)
    }

    /// Rest-world axes are converted into the named bone's local rotational frame.
    func localAxis(joint name: String, modelAxis: SIMD3<Double>) throws -> SIMD3<Double> {
        guard let index = nativeIndex[name] else { throw Failure.missingJoint(name) }
        let value = simd_inverse(nativeRestWorlds[index]) * SIMD4(modelAxis, 0)
        let direction = SIMD3(value.x, value.y, value.z)
        guard simd_length(direction) > 0 else { throw Failure.unsupportedTransform }
        return simd_normalize(direction)
    }

    func position(joint name: String) throws -> SIMD3<Double> {
        guard let index = nativeIndex[name] else { throw Failure.missingJoint(name) }
        let point = nativeRestWorlds[index].columns.3
        return SIMD3(point.x, point.y, point.z)
    }

    @MainActor
    static func capture(model: ModelEntity, relativeTo reference: Entity, semantics: Semantics,
                        modelSHA256: String) throws -> RecitalNativeHandRig {
        try semantics.validate(modelSHA256: modelSHA256)
        let roots = Dictionary(uniqueKeysWithValues: RecitalSkinSurface.Hand.allCases.map { side in
            (side, semantics.chain(side).arm[2])
        })
        let native = try RecitalSkinSurface.capture(model: model, handRoots: roots)
        return try .init(semantics: semantics, skin: RecitalSkinSurface(joints: native.joints, parts: native.parts),
                         rest: RecitalSkinSurface.Pose(model: model, relativeTo: reference))
    }

    private static func doubleMatrix(_ m: simd_float4x4) -> simd_double4x4 {
        .init(SIMD4<Double>(m[0]), SIMD4<Double>(m[1]), SIMD4<Double>(m[2]), SIMD4<Double>(m[3]))
    }

    private static func trs(_ m: simd_double4x4) throws -> (SIMD3<Double>, simd_quatd, SIMD3<Double>) {
        guard (0..<4).allSatisfy({ c in (0..<4).allSatisfy({ m[c][$0].isFinite }) }),
              abs(m[0].w) < 1e-8, abs(m[1].w) < 1e-8, abs(m[2].w) < 1e-8, abs(m[3].w - 1) < 1e-6 else {
            throw Failure.unsupportedTransform
        }
        let a = SIMD3(m[0].x, m[0].y, m[0].z), b = SIMD3(m[1].x, m[1].y, m[1].z), c = SIMD3(m[2].x, m[2].y, m[2].z)
        let scale = SIMD3(simd_length(a), simd_length(b), simd_length(c))
        guard simd_reduce_min(scale) > 0 else { throw Failure.unsupportedTransform }
        let rotation = simd_double3x3(a / scale.x, b / scale.y, c / scale.z)
        let gram = rotation.transpose * rotation
        guard simd_determinant(rotation) > 0,
              (0..<3).allSatisfy({ i in simd_reduce_max(simd_abs(gram[i] - matrix_identity_double3x3[i])) < 1e-5 }) else {
            throw Failure.unsupportedTransform
        }
        return (SIMD3(m[3].x, m[3].y, m[3].z), simd_normalize(simd_quatd(rotation)), scale)
    }
}
