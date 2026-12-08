import RealityKit
import SwiftUI

/// Presentation settings change only the shared stage root, never its animation or music coordinates.
struct RecitalVolumeSettings: Equatable {
    enum Viewpoint: String, CaseIterable, Identifiable {
        case audience = "观众"
        case keyboard = "琴键侧"
        case opposite = "另一侧"
        case tail = "琴尾"

        var id: Self { self }

        var rotation: simd_quatf {
            let angle: Float
            switch self {
            case .audience: angle = -.pi * 0.39
            case .keyboard: angle = -.pi * 0.13
            case .opposite: angle = .pi * 0.39
            case .tail: angle = .pi
            }
            return simd_quatf(angle: angle, axis: [0, 1, 0])
        }
    }

    var lifeSize = false
    var viewpoint: Viewpoint = .audience
    var illuminateKeys = false
}

enum RecitalVolumeLayout {
    static let width: CGFloat = 1.20
    static let height: CGFloat = 0.90
    static let depth: CGFloat = 1.10
    static let previewSize = SIMD3<Float>(Float(width), Float(height), Float(depth))
    // visionOS 27.2 Simulator 实测每轴上限为 2700 points。
    // ponytail: 真机若允许更大尺寸，按实际系统限制重新核验该上限，不能用未获准的 frame 尺寸计算比例。
    static let maximumWindowPoints: CGFloat = 2700

    struct Bounds: Equatable {
        let min: SIMD3<Float>
        let max: SIMD3<Float>
        var center: SIMD3<Float> { (min + max) / 2 }
        var extents: SIMD3<Float> { max - min }
    }

    struct Placement: Equatable {
        let viewpoint: RecitalVolumeSettings.Viewpoint
        let scale: Float
        let position: SIMD3<Float>

        func transform(worldScale: Float = 1) -> Transform {
            Transform(scale: SIMD3(repeating: scale / worldScale),
                      rotation: viewpoint.rotation, translation: position / worldScale)
        }
    }

    /// Measure the imported stage once at each supported orientation, in source metres.
    @MainActor
    static func measure(_ root: Entity, in container: Entity) throws -> [RecitalVolumeSettings.Viewpoint: Bounds] {
        let original = root.transform
        defer { root.transform = original }
        var result: [RecitalVolumeSettings.Viewpoint: Bounds] = [:]
        for viewpoint in RecitalVolumeSettings.Viewpoint.allCases {
            root.transform = Transform(rotation: viewpoint.rotation)
            let measured = root.visualBounds(relativeTo: container)
            let bounds = Bounds(min: measured.min, max: measured.max)
            let extent = bounds.extents
            guard extent.x.isFinite, extent.y.isFinite, extent.z.isFinite,
                  extent.x > 0, extent.y > 0, extent.z > 0 else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            result[viewpoint] = bounds
        }
        return result
    }

    /// Every supported angle fits the same physical window without moving or resizing it.
    static func envelope(of bounds: [RecitalVolumeSettings.Viewpoint: Bounds]) -> SIMD3<Float>? {
        guard !bounds.isEmpty else { return nil }
        return bounds.values.reduce(SIMD3<Float>.zero) { extents, bounds in
            SIMD3(max(extents.x, bounds.extents.x),
                  max(extents.y, bounds.extents.y),
                  max(extents.z, bounds.extents.z))
        }
    }

    static func requestedSize(envelope: SIMD3<Float>?, lifeSize: Bool) -> SIMD3<Float> {
        guard lifeSize, let envelope else { return previewSize }
        return envelope + SIMD3<Float>(repeating: 0.06)
    }

    static func windowSize(requested: SIMD3<Float>, maximum: Float) -> SIMD3<Float> {
        SIMD3(min(requested.x, maximum), min(requested.y, maximum), min(requested.z, maximum))
    }

    /// Additional rendering space is usable only after visionOS grants it.
    static func drawableSize(window: SIMD3<Float>, horizontal: Float, depth: Float) -> SIMD3<Float> {
        window + SIMD3(2 * max(0, horizontal), 0, 2 * max(0, depth))
    }

    static func placement(bounds: Bounds, envelope: SIMD3<Float>, available: SIMD3<Float>, settings: RecitalVolumeSettings) -> Placement? {
        guard available.x.isFinite, available.y.isFinite, available.z.isFinite,
              available.x > 0, available.y > 0, available.z > 0 else { return nil }
        let ratios = available / envelope
        let maximum = min(ratios.x, ratios.y, ratios.z)
        // Do not report 1:1 if the system clamps the volume to a smaller physical size.
        let insetRatios = (available - SIMD3<Float>(repeating: 0.06)) / envelope
        let insetMaximum = min(insetRatios.x, insetRatios.y, insetRatios.z)
        let scale = settings.lifeSize ? min(1, max(0, insetMaximum)) : 0.86 * min(1, maximum)
        guard scale > 0 else { return nil }
        return Placement(viewpoint: settings.viewpoint, scale: scale, position: -bounds.center * scale)
    }
}

struct RecitalVolumeStageView: View {
    let session: RecitalSession
    let requestID: UUID
    let attempt: Int
    let settings: RecitalVolumeSettings
    @Binding var renderedScale: Float?
    @Environment(\.physicalMetrics) private var physicalMetrics
    @Environment(\.windowClippingMargins) private var clippingMargins
    @State private var container = Entity()
    @State private var runtime: RecitalSpatialRuntime?
    @State private var presentation: RecitalVolumePresentation?
    @State private var stageBounds: [RecitalVolumeSettings.Viewpoint: RecitalVolumeLayout.Bounds] = [:]

    private struct StageIdentity: Equatable {
        let requestID: UUID
        let programID: UUID?
        let attempt: Int
    }

    var body: some View {
        let identity = StageIdentity(requestID: requestID,
            programID: session.program?.spatial != nil ? session.spatialProgramID : nil, attempt: attempt)
        let bounds = stageBounds[settings.viewpoint]
        let envelope = RecitalVolumeLayout.envelope(of: stageBounds)
        let desired = RecitalVolumeLayout.requestedSize(envelope: envelope, lifeSize: settings.lifeSize)
        // Keep physical metres invariant as the system scales the window.
        let worldMetrics = physicalMetrics.worldScalingCompensation(.unscaled)
        let sceneMetrics = physicalMetrics.worldScalingCompensation(.scaled)
        let worldScale = Float(worldMetrics.convert(CGFloat(100), to: .meters) /
                               sceneMetrics.convert(CGFloat(100), to: .meters))
        let maximum = Float(worldMetrics.convert(RecitalVolumeLayout.maximumWindowPoints, to: .meters))
        let requested = RecitalVolumeLayout.windowSize(requested: desired, maximum: maximum)
        let horizontalRequest = max(0, (desired.x - requested.x) / 2)
        let depthRequest = max(0, (desired.z - requested.z) / 2)
        let horizontalGrant = min(horizontalRequest, Float(worldMetrics.convert(min(clippingMargins.leading, clippingMargins.trailing), to: .meters)))
        let depthGrant = min(depthRequest, Float(worldMetrics.convert(min(clippingMargins.front, clippingMargins.back), to: .meters)))
        GeometryReader3D { geometry in
            let meters = worldMetrics.convert(geometry.size, to: .meters)
            let window = RecitalVolumeLayout.windowSize(requested: SIMD3(Float(meters.width), Float(meters.height), Float(meters.depth)), maximum: maximum)
            let available = RecitalVolumeLayout.drawableSize(window: window, horizontal: horizontalGrant, depth: depthGrant)
            let placement = bounds.flatMap { bounds in
                envelope.flatMap {
                    RecitalVolumeLayout.placement(bounds: bounds, envelope: $0, available: available, settings: settings)
                }
            }
            RealityView { content in
                content.add(container)
            } update: { content in
                guard let placement, let root = container.children.first else { return }
                // The entities are children of the RealityView, not of the scene's
                // floor origin. Convert the actual local frame into that root space.
                let viewBounds = content.convert(geometry.frame(in: .local), from: .local, to: container)
                var transform = placement.transform(worldScale: worldScale)
                transform.translation += viewBounds.center
                if root.transform.matrix != transform.matrix {
                    root.transform = transform
                }
                if !root.isEnabled { root.isEnabled = true }
                let activeKeys = settings.illuminateKeys
                    ? session.program?.activeKeys(at: session.positionSeconds) ?? []
                    : []
                presentation?.apply(activeKeys: activeKeys)
            }
            .onChange(of: placement, initial: true) { _, placement in
                renderedScale = placement?.scale
            }
        }
        .frame(width: min(RecitalVolumeLayout.maximumWindowPoints, worldMetrics.convert(CGFloat(requested.x), from: .meters)),
               height: min(RecitalVolumeLayout.maximumWindowPoints, worldMetrics.convert(CGFloat(requested.y), from: .meters)))
        .frame(depth: min(RecitalVolumeLayout.maximumWindowPoints, worldMetrics.convert(CGFloat(requested.z), from: .meters)))
        .preferredWindowClippingMargins(.horizontal, worldMetrics.convert(CGFloat(horizontalRequest), from: .meters))
        .preferredWindowClippingMargins(.depth, worldMetrics.convert(CGFloat(depthRequest), from: .meters))
        .task(id: identity) {
            runtime?.stop()
            runtime = nil
            presentation = nil
            stageBounds = [:]
            renderedScale = nil
            container.children.removeAll()
            guard session.libraryRequest?.id == requestID else { return }
            session.spatialState = .opening
            session.spatialError = nil
            var pending: RecitalSpatialRuntime?
            do {
                let root: Entity
                if let program = session.program, program.spatial != nil {
                    let next = try RecitalSpatialRuntime(program: program, session: session)
                    pending = next
                    try await next.load(includeEnvironment: false)
                    root = next.root
                } else {
                    root = try await Self.loadStaticStage()
                }
                try Task.checkCancellation()
                guard session.libraryRequest?.id == requestID,
                      identity.programID == (session.program?.spatial != nil ? session.spatialProgramID : nil) else {
                    pending?.stop()
                    return
                }
                let nextPresentation = try RecitalVolumePresentation(root: root)
                container.addChild(root)
                let measured = try RecitalVolumeLayout.measure(root, in: container)
                root.isEnabled = false
                stageBounds = measured
                runtime = pending
                presentation = nextPresentation
                session.spatialState = .open
            } catch is CancellationError {
                pending?.stop()
            } catch {
                pending?.stop()
                guard !Task.isCancelled, session.libraryRequest?.id == requestID else { return }
                container.children.removeAll()
                stageBounds = [:]
                renderedScale = nil
                session.spatialState = .closed
                session.spatialError = error.localizedDescription
                session.suspend(window: requestID)
            }
        }
        .onDisappear {
            runtime?.stop()
            runtime = nil
            presentation = nil
            container.children.removeAll()
        }
    }

    /// Authored static display assets, not a substitute for a validated motion track.
    private static func loadStaticStage() async throws -> Entity {
        guard let bundle = Bundle.main.url(forResource: "R1StageAssets", withExtension: "bundle") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let piano = try await Entity(contentsOf: bundle.appending(path: "piano.usdz"))
        try Task.checkCancellation()
        let performer = try await Entity(contentsOf: bundle.appending(path: "performer.usdz"))
        try Task.checkCancellation()
        performer.stopAllAnimations(recursive: true)
        let root = Entity()
        root.name = "RecitalStaticStage"
        root.addChild(piano)
        root.addChild(performer)
        let light = DirectionalLight()
        light.light.intensity = 1_200
        light.look(at: [0, 0.8, -0.5], from: [-2, 4, 3], relativeTo: nil)
        root.addChild(light)
        return root
    }
}
