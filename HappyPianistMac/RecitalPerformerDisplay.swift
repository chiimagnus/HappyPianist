import AppKit
import Foundation
import RealityKit
import RecitalAssets
import simd

@MainActor
final class RecitalPerformerDisplay {
    enum Choice: String, CaseIterable {
        case linQiu = "林秋"
        case hands = "双手"
        case skeleton = "骨架"
    }

    private let performer: Entity
    private let source: ModelEntity
    private let hands: Entity
    private let handModel: ModelEntity
    private let handJoints: [Int]
    private let skeleton = Entity()
    private let parents: [Int?]
    private var world: [simd_float4x4]
    private var links: [(start: Int, end: Int, entity: ModelEntity)] = []
    private(set) var choice: Choice = .linQiu

    static func load(performer: Entity, source: ModelEntity) async throws -> RecitalPerformerDisplay {
        guard let url = Bundle.main.url(forResource: "LinQiuHands", withExtension: "usdz") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let hands = try await Entity(contentsOf: url)
        try Task.checkCancellation()
        return try RecitalPerformerDisplay(performer: performer, source: source, hands: hands)
    }

    private init(performer: Entity, source: ModelEntity, hands: Entity) throws {
        guard let content = performer.parent, let model = hands.findEntity(named: source.name) as? ModelEntity else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let names = source.jointNames
        let indices = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, $0.offset) })
        let handJoints = model.jointNames.compactMap { indices[$0] }
        guard !handJoints.isEmpty, handJoints.count == model.jointNames.count else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        self.performer = performer
        self.source = source
        self.hands = hands
        handModel = model
        self.handJoints = handJoints
        parents = names.map { path in
            path.lastIndex(of: "/").flatMap { indices[String(path[..<$0])] }
        }
        world = Array(repeating: matrix_identity_float4x4, count: names.count)
        hands.name = "LinQiuHands"
        skeleton.name = "RecitalSkeleton"
        hands.isEnabled = false
        skeleton.isEnabled = false
        content.addChild(hands)
        content.addChild(skeleton)
        makeLinks(names: names)
    }

    func select(_ choice: Choice) {
        self.choice = choice
        performer.isEnabled = choice == .linQiu
        hands.isEnabled = choice == .hands
        skeleton.isEnabled = choice == .skeleton
        update()
    }

    func update() {
        switch choice {
        case .linQiu:
            break
        case .hands:
            let pose = source.jointTransforms
            handModel.jointTransforms = handJoints.map { pose[$0] }
        case .skeleton:
            let pose = source.jointTransforms
            let origin = source.transformMatrix(relativeTo: skeleton)
            for index in world.indices {
                let parent = parents[index].map { world[$0] } ?? origin
                world[index] = parent * pose[index].matrix
            }
            for link in links {
                let start = SIMD3(world[link.start].columns.3.x, world[link.start].columns.3.y, world[link.start].columns.3.z)
                let end = SIMD3(world[link.end].columns.3.x, world[link.end].columns.3.y, world[link.end].columns.3.z)
                let axis = end - start
                let length = simd_length(axis)
                link.entity.position = (start + end) * 0.5
                link.entity.orientation = simd_quatf(from: [0, 1, 0], to: axis / length)
                link.entity.scale.y = length
            }
        }
    }

    private func makeLinks(names: [String]) {
        let short = Dictionary(uniqueKeysWithValues: names.enumerated().map {
            (String($0.element.split(separator: "/").last!), $0.offset)
        })
        let main = MeshResource.generateCylinder(height: 1, radius: 0.009)
        let finger = MeshResource.generateCylinder(height: 1, radius: 0.003)
        let body = SimpleMaterial(color: .white, isMetallic: false)
        func add(_ chain: [String], mesh: MeshResource, material: SimpleMaterial) {
            for (start, end) in zip(chain, chain.dropFirst()) {
                guard let from = short[start], let to = short[end] else { continue }
                let link = ModelEntity(mesh: mesh, materials: [material])
                link.name = end
                skeleton.addChild(link)
                links.append((from, to, link))
            }
        }
        add(["pelvis", "spine_01", "spine_02", "spine_03", "spine_04", "spine_05", "neck_01", "neck_02", "head"],
            mesh: main, material: body)
        add(["thigh_l", "thigh_r"], mesh: main, material: body)
        for side in ["l", "r"] {
            let tint = SimpleMaterial(color: side == "l" ? .systemTeal : .systemOrange, isMetallic: false)
            add(["spine_05", "clavicle_" + side, "upperarm_" + side, "lowerarm_" + side, "hand_" + side],
                mesh: main, material: tint)
            add(["pelvis", "thigh_" + side, "calf_" + side, "foot_" + side, "ball_" + side],
                mesh: main, material: tint)
            for digit in ["thumb", "index", "middle", "ring", "pinky"] {
                let segments = (digit == "thumb" ? [] : [digit + "_metacarpal_" + side])
                    + ["01", "02", "03"].map { digit + "_" + $0 + "_" + side }
                add(["hand_" + side] + segments, mesh: finger, material: tint)
            }
        }
    }
}
