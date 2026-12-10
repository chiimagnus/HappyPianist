import RealityKit
import Testing
@testable import HappyPianistAVP

@MainActor
struct RecitalStageLightingTests {
    @Test func bundledRigLightsStageMeshesWithoutAddingBackgroundGeometry() async throws {
        let stage = Entity()
        let assembly = Entity()
        let surface = ModelEntity(mesh: .generateBox(size: 0.2), materials: [SimpleMaterial()])
        stage.addChild(assembly)
        assembly.addChild(surface)
        let unrelated = ModelEntity(mesh: .generateBox(size: 0.1), materials: [SimpleMaterial()])
        let before = stage.visualBounds(relativeTo: stage)
        let lighting = try await RecitalStageLighting()
        lighting.install(on: stage)

        let receiver = try #require(surface.components[ImageBasedLightReceiverComponent.self])
        #expect(receiver.imageBasedLight.parent === stage)
        #expect(receiver.imageBasedLight.components[ImageBasedLightComponent.self]?.inheritsRotation == true)
        #expect(stage.components[ImageBasedLightReceiverComponent.self] == nil)
        #expect(assembly.components[ImageBasedLightReceiverComponent.self] == nil)
        #expect(unrelated.components[ImageBasedLightReceiverComponent.self] == nil)
        #expect(stage.children.compactMap { $0 as? DirectionalLight }.count == 1)
        #expect(stage.children.compactMap { $0 as? DirectionalLight }.first?.shadow != nil)
        #expect(stage.visualBounds(relativeTo: stage) == before)
    }
}
