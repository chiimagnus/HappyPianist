import Practice
import RealityKit
import SwiftUI

/// Presentation settings change only the shared stage root, never its animation or music coordinates.
struct RecitalVolumeSettings: Equatable {
    var lifeSize = false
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

    // Fixed initial stage orientation. Viewing position belongs to the user.
    static let stageRotation = simd_quatf(angle: -.pi * 0.39, axis: [0, 1, 0])

    struct Placement: Equatable {
        /// Effective ratio to source metres, including the configured presentation scale.
        let scale: Float
        let position: SIMD3<Float>
        private let rootScale: Float

        init(scale: Float, position: SIMD3<Float>, presentationScale: Float = 1) {
            self.scale = scale
            self.position = position
            rootScale = scale / presentationScale
        }

        func transform(worldScale: Float = 1) -> Transform {
            Transform(scale: SIMD3(repeating: rootScale / worldScale),
                      rotation: RecitalVolumeLayout.stageRotation, translation: position / worldScale)
        }
    }

    /// Measure the stage once in its fixed initial orientation, in source metres.
    @MainActor
    static func measure(_ root: Entity, in container: Entity, presentationScale: Float = 1) throws -> Bounds {
        guard presentationScale.isFinite, presentationScale > 0, presentationScale <= 1 else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let original = root.transform
        defer { root.transform = original }
        root.transform = Transform(rotation: stageRotation)
        let measured = root.visualBounds(relativeTo: container)
        let bounds = Bounds(min: measured.min / presentationScale, max: measured.max / presentationScale)
        let extent = bounds.extents
        guard extent.x.isFinite, extent.y.isFinite, extent.z.isFinite,
              extent.x > 0, extent.y > 0, extent.z > 0 else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        return bounds
    }

    static func requestedSize(bounds: Bounds?, lifeSize: Bool) -> SIMD3<Float> {
        guard lifeSize, let bounds else { return previewSize }
        return bounds.extents + SIMD3<Float>(repeating: 0.06)
    }

    static func windowSize(requested: SIMD3<Float>, maximum: Float) -> SIMD3<Float> {
        SIMD3(min(requested.x, maximum), min(requested.y, maximum), min(requested.z, maximum))
    }

    /// Additional rendering space is usable only after visionOS grants it.
    static func drawableSize(window: SIMD3<Float>, horizontal: Float, depth: Float) -> SIMD3<Float> {
        window + SIMD3(2 * max(0, horizontal), 0, 2 * max(0, depth))
    }

    static func placement(bounds: Bounds, available: SIMD3<Float>, settings: RecitalVolumeSettings,
                          presentationScale: Float = 1) -> Placement? {
        guard presentationScale.isFinite, presentationScale > 0, presentationScale <= 1,
              available.x.isFinite, available.y.isFinite, available.z.isFinite,
              available.x > 0, available.y > 0, available.z > 0 else { return nil }
        let ratios = available / bounds.extents
        let maximum = min(ratios.x, ratios.y, ratios.z)
        // Do not report 1:1 if the system clamps the volume to a smaller physical size.
        let insetRatios = (available - SIMD3<Float>(repeating: 0.06)) / bounds.extents
        let insetMaximum = min(insetRatios.x, insetRatios.y, insetRatios.z)
        let scale = settings.lifeSize ? min(1, max(0, insetMaximum)) : 0.86 * min(1, maximum) * presentationScale
        guard scale > 0, (scale / presentationScale).isFinite else { return nil }
        return Placement(scale: scale, position: -bounds.center * scale, presentationScale: presentationScale)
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
    @State private var stageBounds: RecitalVolumeLayout.Bounds?
    @State private var stagePresentationScale: Float = 1

    private struct StageIdentity: Equatable {
        let requestID: UUID
        let programID: UUID?
        let attempt: Int
    }

    private struct PaperIdentity: Equatable {
        let stage: ObjectIdentifier?
        let program: UUID
        let score: String?
        let request: UUID
    }

    var body: some View {
        let paperIdentity = PaperIdentity(stage: presentation.map(ObjectIdentifier.init),
                                          program: session.spatialProgramID,
                                          score: session.program?.manifest.score.sha256, request: requestID)
        let identity = StageIdentity(requestID: requestID,
            programID: session.program != nil ? session.spatialProgramID : nil, attempt: attempt)
        let desired = RecitalVolumeLayout.requestedSize(bounds: stageBounds, lifeSize: settings.lifeSize)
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
            let placement = stageBounds.flatMap {
                RecitalVolumeLayout.placement(bounds: $0, available: available, settings: settings,
                                              presentationScale: stagePresentationScale)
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
            guard !Task.isCancelled, session.libraryRequest?.id == requestID,
                  identity.programID == (session.program != nil ? session.spatialProgramID : nil) else { return }
            runtime?.stop()
            runtime = nil
            presentation = nil
            stageBounds = nil
            stagePresentationScale = 1
            renderedScale = nil
            container.children.removeAll()
            session.spatialState = .opening
            session.spatialError = nil
            var pending: RecitalSpatialRuntime?
            do {
                let root: Entity
                let presentationScale: Float
                if let program = session.program {
                    presentationScale = program.stage?.configuration.presentation.scale ?? 1
                    let next = try RecitalSpatialRuntime(program: program, session: session)
                    pending = next
                    try await next.load()
                    root = next.root
                } else {
                    let stage = try await session.loadStage()
                    presentationScale = stage.configuration.presentation.scale
                    root = try await RecitalStaticStage.load(stage: stage)
                }
                try Task.checkCancellation()
                guard session.libraryRequest?.id == requestID,
                      identity.programID == (session.program != nil ? session.spatialProgramID : nil) else {
                    pending?.stop()
                    return
                }
                let nextPresentation = try RecitalVolumePresentation(root: root)
                container.addChild(root)
                let measured = try RecitalVolumeLayout.measure(root, in: container, presentationScale: presentationScale)
                root.isEnabled = false
                stagePresentationScale = presentationScale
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
                stageBounds = nil
                renderedScale = nil
                session.spatialState = .closed
                session.spatialError = error.localizedDescription
                session.suspend(window: requestID)
            }
        }
        .task(id: paperIdentity) {
            guard let root = container.children.first, paperIdentity.stage != nil else { return }
            @MainActor func isCurrent() -> Bool {
                !Task.isCancelled && paperIdentity.stage == presentation.map(ObjectIdentifier.init)
                    && paperIdentity.program == session.spatialProgramID
                    && paperIdentity.score == session.program?.manifest.score.sha256
                    && session.libraryRequest?.id == paperIdentity.request
                    && root.parent === container
            }
            guard isCurrent() else { return }
            root.findEntity(named: RecitalScorePaper.entityName)?.removeFromParent()
            guard let paper = session.program?.scorePaper else { return }
            do {
                guard let desk = root.findEntity(named: paper.layout.node) else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                let entity = try await RecitalScorePaper.make(paper)
                guard isCurrent() else { return }
                desk.addChild(entity)
            } catch is CancellationError {
                return
            } catch {
                guard isCurrent() else { return }
                session.spatialError = error.localizedDescription
            }
        }
        .onDisappear {
            runtime?.stop()
            runtime = nil
            presentation = nil
            container.children.removeAll()
        }
    }

}
