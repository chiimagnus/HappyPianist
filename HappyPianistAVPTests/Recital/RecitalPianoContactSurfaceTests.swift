import Foundation
import PianoPerformance
import RealityKit
import simd
import Testing
import UIKit
@testable import HappyPianistAVP

struct RecitalPianoContactSurfaceTests {
    private struct ContactReferences: Decodable {
        struct Key: Decodable { let midi: Int; let contactRest: [Double]; let contactPressed: [Double] }
        let keys: [Key]
    }

    @MainActor @Test func actualNativePlateausRemainFiniteAndRigidForAll88Keys() async throws {
        let stage = try await RecitalStageResources.bundled()
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let keyboard = try await RecitalPianoContactSurface(piano: piano, geometry: stage.geometry)
        let references = try JSONDecoder().decode(ContactReferences.self, from: Data(contentsOf: stage.geometryURL))
        #expect(keyboard.keys.map(\.midi) == Array(21...108))
        var maximumNativeError = 0.0
        var maximumReferenceGap = 0.0
        var minimumReferenceMargin = Double.infinity
        var counts: [Int] = []
        for key in keyboard.keys {
            let spec = stage.geometry.keys[key.midi - 21]
            let reference = references.keys[key.midi - 21]
            #expect(reference.midi == key.midi)
            let entity = try #require(piano.findEntity(named: spec.node))
            let restContact = SIMD3<Double>(reference.contactRest)
            let restMatrix = entity.transformMatrix(relativeTo: piano)
            let localContact = simd_inverse(restMatrix) * SIMD4<Float>(SIMD3<Float>(restContact), 1)
            let originalOrientation = entity.orientation
            var queue = [entity]
            var originalCount = 0
            while let child = queue.popLast() {
                queue += child.children
                if let model = child.components[ModelComponent.self] {
                    let contents = model.mesh.contents
                    for instance in contents.instances {
                        let geometry = try #require(contents.models.first { $0.id == instance.model })
                        originalCount += geometry.parts.reduce(0) { $0 + ($1.triangleIndices?.count ?? 0) / 3 }
                    }
                }
            }
            #expect(key.triangles.count == originalCount)
            #expect(!key.capTriangleIndices.isEmpty && key.capTriangleIndices.count < originalCount)
            #expect(Set(key.capTriangleIndices).count == key.capTriangleIndices.count)
            counts.append(key.capTriangleIndices.count)
            let atRest = try RecitalPianoContactSurface.reviewKey(key, depth: 0)
            for depth: Float in [0, 0.5, 1] {
                let posed = try keyboard.posedKey(midi: key.midi, depth: depth)
                entity.orientation = simd_quatf(angle: spec.maxAngle * depth, axis: [1, 0, 0])
                let nativeMatrix = entity.transformMatrix(relativeTo: piano)
                #expect(posed.triangles.count == originalCount)
                #expect(posed.capTriangles == key.capTriangleIndices.map { posed.triangles[$0] })
                for (source, result) in zip(key.triangles, posed.triangles) {
                    for (local, actual) in zip([source.a, source.b, source.c], [result.a, result.b, result.c]) {
                        let expected = nativeMatrix * SIMD4<Float>(SIMD3<Float>(local), 1)
                        let error = simd_distance(actual, SIMD3<Double>(Double(expected.x), Double(expected.y), Double(expected.z)))
                        maximumNativeError = max(maximumNativeError, error)
                    }
                }
                let nativeContact = nativeMatrix * localContact
                let contact = SIMD3<Double>(Double(nativeContact.x), Double(nativeContact.y), Double(nativeContact.z))
                let onCap = try #require(try posed.cap.verticalContact(at: contact))
                let shared = try RecitalPianoContactSurface.reviewKey(atRest, depth: depth)
                let rebuilt = try RecitalPianoContactSurface.reviewKey(key, depth: depth)
                #expect(shared.body.surfaceIndex == key.midi - 21)
                #expect(shared.body.contactToKey == rebuilt.body.contactToKey)
                #expect(shared.highest == posed.cap.maximum.y)
                let actual = try #require(try shared.cap.verticalContact(at: contact))
                #expect(actual.point == onCap.point && actual.geometricNormal == onCap.geometricNormal)
                maximumReferenceGap = max(maximumReferenceGap, abs(onCap.signedVerticalGapMeters))
                let margin = try posed.cap.projectedMargin(at: contact)
                #expect(margin.projectionInside)
                minimumReferenceMargin = min(minimumReferenceMargin, margin.signedMarginMeters)
                #expect(try posed.surface.signedDistance(to: onCap.point - onCap.geometricNormal * 0.0001).isInside)
                #expect(try !posed.surface.signedDistance(to: onCap.point + onCap.geometricNormal * 0.0001).isInside)
                let outside = SIMD3(posed.cap.maximum.x + 0.1, contact.y, contact.z)
                #expect(try posed.cap.verticalContact(at: outside) == nil)
                #expect(try posed.cap.projectedMargin(at: outside).signedMarginMeters < -0.09)
                #expect(try posed.cap.closestContact(to: outside).distanceMeters > 0.09)
                if depth == 1 {
                    #expect(simd_distance(contact, SIMD3<Double>(reference.contactPressed)) < 0.000001)
                }
            }
            entity.orientation = originalOrientation
        }
        #expect(maximumNativeError < 0.000001)
        #expect(maximumReferenceGap < 0.000001)
        #expect(minimumReferenceMargin > 0.001)
        print("PIANO_NATIVE_KEY_PLATEAUS", "keys", keyboard.keys.count, "depths", [0, 0.5, 1],
              "nativeErrorM", maximumNativeError, "referenceGapM", maximumReferenceGap,
              "referenceMarginM", minimumReferenceMargin, "faceCounts", counts)
        for depth: Float in [-0.001, 1.001, .nan, .infinity] {
            #expect(throws: RecitalPianoContactSurface.Failure.invalidDepth) {
                try keyboard.posedKey(midi: 60, depth: depth)
            }
        }
        for midi in [20, 109] {
            #expect(throws: RecitalPianoContactSurface.Failure.unknownKey(midi)) {
                try keyboard.posedKey(midi: midi, depth: 0)
            }
        }
    }

    @MainActor @Test(arguments: ["openBody", "noPlateau", "ambiguousPlateau", "missingMesh"])
    func actualCaptureRejectsMissingOrAmbiguousCapTopology(_ kind: String) async throws {
        let stage = try await RecitalStageResources.bundled()
        let piano = Entity()
        let box = MeshResource.generateBox(size: [0.02, 0.02, 0.15])
        let material = SimpleMaterial(color: .white, isMetallic: false)
        for spec in stage.geometry.keys {
            let key = Entity()
            key.name = spec.node
            key.position = SIMD3(spec.pivot)
            if spec.midi != 21 || kind == "ambiguousPlateau" {
                let body = ModelEntity(mesh: box, materials: [material])
                body.position = [kind == "ambiguousPlateau" && spec.midi == 21 ? -0.03 : 0, 0.01, 0.38]
                key.addChild(body)
                if spec.midi == 21 {
                    let second = ModelEntity(mesh: box, materials: [material])
                    second.position = [0.03, 0.01, 0.38]
                    key.addChild(second)
                }
            } else if kind != "missingMesh" {
                var descriptor = MeshDescriptor(name: kind)
                if kind == "openBody" {
                    descriptor.positions = .init([[-0.01,0.02,0.3],[-0.01,0.02,0.45],
                                                  [0.01,0.02,0.45],[0.01,0.02,0.3]])
                    descriptor.primitives = .triangles([0,1,2,0,2,3])
                } else {
                    descriptor.positions = .init([[0,0.02,0.37],[-0.01,0,0.3],
                                                  [0.01,0,0.3],[0,0,0.45]])
                    descriptor.primitives = .triangles([0,2,1,0,3,2,0,1,3,1,2,3])
                }
                let mesh = try MeshResource.generate(from: [descriptor])
                key.addChild(ModelEntity(mesh: mesh, materials: [material]))
            }
            piano.addChild(key)
        }
        do {
            _ = try await RecitalPianoContactSurface(piano: piano, geometry: stage.geometry)
            Issue.record("Accepted invalid native key topology: \(kind)")
        } catch {
            switch kind {
            case "openBody": #expect(error as? PianoContactGeometry.GeometryError == .inconsistentTopology)
            case "missingMesh": #expect(error as? RecitalPianoContactSurface.Failure == .unreadableMesh(21))
            default: #expect(error as? RecitalPianoContactSurface.Failure == .invalidCapTopology(21))
            }
        }
    }
}
