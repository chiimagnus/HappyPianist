import RealityKit

/// Local studio lighting for the same stage in the library and recital volume.
/// The reflection map is never displayed as a background.
@MainActor
struct RecitalStageLighting {
    private let environment: EnvironmentResource

    init() async throws {
        environment = try await EnvironmentResource(named: "RecitalSoftboxes")
    }

    func install(on stage: Entity) {

        let reflection = Entity()
        reflection.name = "RecitalStudioReflection"
        var imageLight = ImageBasedLightComponent(source: .single(environment), intensityExponent: 0)
        imageLight.inheritsRotation = true
        reflection.components.set(imageLight)

        let receiver = ImageBasedLightReceiverComponent(imageBasedLight: reflection)
        func lightModels(in entity: Entity) {
            if entity.components[ModelComponent.self] != nil {
                entity.components.set(receiver)
            }
            for child in entity.children { lightModels(in: child) }
        }
        lightModels(in: stage)
        stage.addChild(reflection)

        let key = DirectionalLight()
        key.name = "RecitalStudioKey"
        key.light.intensity = 950
        key.shadow = .init(maximumDistance: 4)
        key.look(at: [0, 0.8, -0.35], from: [-2.0, 3.3, 2.6], relativeTo: nil)
        stage.addChild(key)
    }
}
