import AppKit
import RealityKit
import simd

@MainActor
final class RecitalSkeletonDisplay {
    private let performer: Entity
    private let source: ModelEntity
    private let skeleton = Entity()
    private let parents: [Int?]
    private let traversal: [Int]
    private let links: [(parent: Int, child: Int, entity: ModelEntity)]
    private var transforms: [simd_float4x4]

    init?(performer: Entity, source: ModelEntity) {
        guard let stage = performer.parent else { return nil }
        let names = source.jointNames
        let indices = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, $0.offset) })
        let parentIndices = names.map { path in
            path.lastIndex(of: "/").flatMap { indices[String(path[..<$0])] }
        }
        guard parentIndices.contains(where: { $0 != nil }) else { return nil }
        self.performer = performer
        self.source = source
        parents = parentIndices
        traversal = names.indices.sorted { names[$0] < names[$1] }
        transforms = Array(repeating: matrix_identity_float4x4, count: names.count)
        let mesh = MeshResource.generateCylinder(height: 1, radius: 0.004)
        let center = SimpleMaterial(color: .white, isMetallic: false)
        let left = SimpleMaterial(color: .systemTeal, isMetallic: false)
        let right = SimpleMaterial(color: .systemOrange, isMetallic: false)
        links = parentIndices.enumerated().compactMap { child, parent in
            guard let parent else { return nil }
            let name = names[child]
            let material = name.hasSuffix("_l") ? left : (name.hasSuffix("_r") ? right : center)
            let entity = ModelEntity(mesh: mesh, materials: [material])
            entity.name = name
            return (parent, child, entity)
        }
        skeleton.name = "RecitalSkeleton"
        skeleton.isEnabled = false
        stage.addChild(skeleton)
        for link in links { skeleton.addChild(link.entity) }
    }

    func setVisible(_ visible: Bool) {
        performer.isEnabled = !visible
        skeleton.isEnabled = visible
        update()
    }

    func update() {
        guard skeleton.isEnabled else { return }
        let pose = source.jointTransforms
        let origin = source.transformMatrix(relativeTo: skeleton)
        for index in traversal {
            let parent = parents[index].map { transforms[$0] } ?? origin
            transforms[index] = parent * pose[index].matrix
        }
        for link in links {
            let from = transforms[link.parent].columns.3
            let to = transforms[link.child].columns.3
            let start = SIMD3(from.x, from.y, from.z)
            let end = SIMD3(to.x, to.y, to.z)
            let axis = end - start
            let length = simd_length(axis)
            link.entity.isEnabled = length > 0
            guard link.entity.isEnabled else { continue }
            link.entity.transform = Transform(
                scale: [1, length, 1], rotation: simd_quatf(from: [0, 1, 0], to: axis / length),
                translation: (start + end) * 0.5)
        }
    }
}
