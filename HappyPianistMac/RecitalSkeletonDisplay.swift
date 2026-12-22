import AppKit
import RealityKit
import simd

@MainActor
final class RecitalSkeletonDisplay {
    private let source: ModelEntity
    private let skeleton = Entity()
    private let parents: [Int?]
    private let traversal: [Int]
    private let links: [(parent: Int, child: Int, entity: ModelEntity)]
    private var transforms: [simd_float4x4]

    init?(performer: Entity, source: ModelEntity, visibleJoints: [String]) {
        guard let stage = performer.parent else { return nil }
        let names = source.jointNames
        let indices = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, $0.offset) })
        let byLeaf = Dictionary(grouping: names.indices) { index in names[index].split(separator: "/").last ?? "" }
        let selected = visibleJoints.compactMap { joint -> Int? in
            if let exact = indices[joint] { return exact }
            guard let candidates = byLeaf[Substring(joint)], candidates.count == 1 else { return nil }
            return candidates.first
        }
        let visible = Set(selected)
        guard visible.count == visibleJoints.count else { return nil }
        let parentIndices = names.map { path in
            path.lastIndex(of: "/").flatMap { indices[String(path[..<$0])] }
        }
        let segments = selected.compactMap { child -> (parent: Int, child: Int)? in
            var cursor = parentIndices[child]
            while let ancestor = cursor {
                if visible.contains(ancestor) { return (ancestor, child) }
                cursor = parentIndices[ancestor]
            }
            return nil
        }
        guard Set(segments.flatMap { [$0.parent, $0.child] }) == visible, !segments.isEmpty else { return nil }
        var ancestors = Set<Int>()
        for index in selected {
            var cursor: Int? = index
            while let ancestor = cursor, ancestors.insert(ancestor).inserted {
                cursor = parentIndices[ancestor]
            }
        }
        self.source = source
        parents = parentIndices
        traversal = ancestors.sorted { names[$0] < names[$1] }
        transforms = Array(repeating: matrix_identity_float4x4, count: names.count)
        let mesh = MeshResource.generateCylinder(height: 1, radius: 1)
        let center = SimpleMaterial(color: .white, isMetallic: false)
        let left = SimpleMaterial(color: .systemTeal, isMetallic: false)
        let right = SimpleMaterial(color: .systemOrange, isMetallic: false)
        links = segments.map { segment in
            let name = names[segment.child]
            let material = name.hasSuffix("_l") ? left : (name.hasSuffix("_r") ? right : center)
            let entity = ModelEntity(mesh: mesh, materials: [material])
            entity.name = name
            return (segment.parent, segment.child, entity)
        }
        skeleton.name = "RecitalSkeleton"
        stage.addChild(skeleton)
        for link in links { skeleton.addChild(link.entity) }
        performer.isEnabled = false
        update()
    }

    func update() {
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
            link.entity.isEnabled = length.isFinite && length > 1e-5
            guard link.entity.isEnabled else { continue }
            let radius = min(0.0038, max(0.00095, length * 0.075))
            link.entity.transform = Transform(
                scale: [radius, length, radius], rotation: simd_quatf(from: [0, 1, 0], to: axis / length),
                translation: (start + end) * 0.5)
        }
    }
}
