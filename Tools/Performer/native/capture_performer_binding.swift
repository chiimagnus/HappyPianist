import CryptoKit
import Foundation
import RealityKit
import simd

// Independent authoring evidence. Runtime validation uses RecitalSkinSurface.capture;
// this executable reads the same public native buffers before any pose is installed.
private enum CaptureFailure: Error { case invalid(String) }
private func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw CaptureFailure.invalid(message) }
}
private func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
private func vector(_ value: SIMD3<Float>) -> [Float] { [value.x, value.y, value.z] }
private func words(_ value: SIMD3<Float>) -> [UInt32] { [value.x.bitPattern, value.y.bitPattern, value.z.bitPattern] }
private func matrix(_ value: simd_float4x4) -> [Float] {
    (0..<4).flatMap { column in (0..<4).map { value[column][$0] } }
}
private func vectorHash(_ values: [SIMD3<Float>]) -> String {
    let words = values.flatMap { [$0.x.bitPattern.littleEndian, $0.y.bitPattern.littleEndian, $0.z.bitPattern.littleEndian] }
    return words.withUnsafeBytes { digest(Data($0)) }
}
private func indexHash(_ values: [UInt32]) -> String {
    values.map(\.littleEndian).withUnsafeBytes { digest(Data($0)) }
}
private func skinHash(_ values: [MeshJointInfluence]) -> String {
    var bytes = Data()
    bytes.reserveCapacity(values.count * 12)
    for value in values {
        var index = Int64(value.jointIndex).littleEndian
        var weight = value.weight.bitPattern.littleEndian
        withUnsafeBytes(of: &index) { bytes.append(contentsOf: $0) }
        withUnsafeBytes(of: &weight) { bytes.append(contentsOf: $0) }
    }
    return digest(bytes)
}

@main private struct CapturePerformerBinding {
    @MainActor static func main() async throws {
        try require(CommandLine.arguments.count == 3, "usage: capture_performer_binding performer.usdz capture.json")
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let destination = URL(fileURLWithPath: CommandLine.arguments[2])
        try require(!FileManager.default.fileExists(atPath: destination.path), "capture output already exists")
        let identity = digest(try Data(contentsOf: source))
        let root = try await Entity(contentsOf: source)
        var queue = [root]
        var models: [[String: Any]] = []
        while let entity = queue.popLast() {
            queue += entity.children
            guard let model = entity as? ModelEntity, let component = model.model else { continue }
            let contents = component.mesh.contents
            try require(contents.skeletons.count == 1, "expected one native skeleton")
            let skeleton = contents.skeletons.first!
            let joints = Array(skeleton.joints)
            try require(Set(model.jointNames) == Set(joints.map(\.name)) && model.jointNames.count == joints.count,
                        "native pose/skeleton coverage differs")
            var skeletonBytes = Data()
            var sourceJoints: [[String: Any]] = []
            for joint in joints {
                let name = Array(joint.name.utf8)
                var length = UInt32(name.count).littleEndian
                withUnsafeBytes(of: &length) { skeletonBytes.append(contentsOf: $0) }
                skeletonBytes.append(contentsOf: name)
                var parent = Int64(joint.parentIndex ?? -1).littleEndian
                withUnsafeBytes(of: &parent) { skeletonBytes.append(contentsOf: $0) }
                for value in matrix(joint.inverseBindPoseMatrix) {
                    var word = value.bitPattern.littleEndian
                    withUnsafeBytes(of: &word) { skeletonBytes.append(contentsOf: $0) }
                }
                sourceJoints.append(["path": joint.name, "parent": joint.parentIndex.map { $0 as Any } ?? NSNull(),
                                     "inverseBindWords": matrix(joint.inverseBindPoseMatrix).map(\.bitPattern)])
            }
            let pose: [[String: Any]] = zip(model.jointNames, model.jointTransforms).map { name, value in
                let q = value.rotation.vector
                return ["path": name, "translation": vector(value.translation),
                        "rotation": [q.x, q.y, q.z, q.w], "scale": vector(value.scale)]
            }
            let weights = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: component.mesh))
            try require(weights.weightSet.isEmpty, "Capture requires reviewed morph handling if shapes are added")
            var parts: [[String: Any]] = []
            for item in contents.models {
                for part in item.parts {
                    guard let normals = part.normals, let indices = part.triangleIndices,
                          let skin = part.jointInfluences, let skeletonID = part.skeletonID else {
                        throw CaptureFailure.invalid("missing native part buffers")
                    }
                    let positions = part.positions.elements
                    let normalValues = normals.elements
                    let triangles = indices.elements
                    let influences = skin.influences.elements
                    try require(!positions.isEmpty && positions.count == normalValues.count
                                && influences.count.isMultiple(of: positions.count)
                                && triangles.count.isMultiple(of: 3) && part.blendShapeNames.isEmpty,
                                "invalid or unreviewed performer part")
                    let width = influences.count / positions.count
                    let influenceValues: [[Any]] = influences.map { [$0.jointIndex, $0.weight.bitPattern] }
                    parts.append([
                        "modelID": item.id, "partID": part.id, "vertices": positions.count,
                        "triangles": triangles.count / 3, "materialIndex": part.materialIndex, "skeletonID": skeletonID,
                        "blendShapeNames": [String](), "blendShapeOffsetCounts": [String: Int](),
                        "positionBufferSHA256": vectorHash(positions), "normalBufferSHA256": vectorHash(normalValues),
                        "triangleIndexBufferSHA256": indexHash(triangles), "blendShapePositionBufferSHA256": [String: String](),
                        "skinInfluencesPerVertex": width, "skinInfluenceBufferSHA256": skinHash(influences),
                        "buffers": ["positionWords": positions.map(words), "normalWords": normalValues.map(words),
                                    "indices": triangles, "influenceWords": influenceValues]
                    ])
                }
            }
            let instances: [[String: Any]] = contents.instances.map {
                ["model": $0.model, "transform": matrix($0.transform)]
            }
            models.append([
                "entityName": model.name, "materialCount": component.materials.count,
                "expectedMaterialCount": component.mesh.expectedMaterialCount,
                "parts": parts.sorted { ($0["modelID"] as! String, $0["partID"] as! String)
                    < ($1["modelID"] as! String, $1["partID"] as! String) },
                "groups": [[String: Any]](), "jointPaths": model.jointNames,
                "skeletonBufferSHA256": digest(skeletonBytes), "skeleton": sourceJoints, "pose": pose,
                "instances": instances, "modelToAsset": matrix(model.transformMatrix(relativeTo: root))
            ])
        }
        try require(!models.isEmpty, "no native model")
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        let evidence: [String: Any] = ["version": 2, "performerSHA256": identity,
                                      "captureBinarySHA256": digest(try Data(contentsOf: executable)), "models": models]
        let data = try JSONSerialization.data(withJSONObject: evidence, options: [.sortedKeys])
        try data.write(to: destination, options: .atomic)
        print("native models=\(models.count) bytes=\(data.count) sha256=\(digest(data))")
    }
}
