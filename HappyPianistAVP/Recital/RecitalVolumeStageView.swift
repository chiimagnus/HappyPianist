import RealityKit
import SwiftUI

/// Presentation settings change only the shared stage root, never its animation or music coordinates.
struct RecitalVolumeSettings: Equatable {
    var lifeSize = false
    var illuminateKeys = false
    var handsFront = false
    var heightAdjustment: Double = 0 // Physical metres, relative to the recommended placement.
}

enum RecitalVolumeLayout {
    static let width: CGFloat = 1.20
    static let height: CGFloat = 0.90
    static let depth: CGFloat = 1.10
    static let previewSize = SIMD3<Float>(Float(width), Float(height), Float(depth))
    // visionOS 27.2 Simulator 实测每轴上限为 2700 points。
    // ponytail: 真机若允许更大尺寸，按实际系统限制重新核验该上限，不能用未获准的 frame 尺寸计算比例。
    static let maximumWindowPoints: CGFloat = 2700
    static let maximumHeightAdjustment: Double = 0.30

    struct Bounds: Equatable {
        let min: SIMD3<Float>
        let max: SIMD3<Float>
        // Measured distance from the lowest visible stage geometry to middle C.
        var keyboardHeight: Float = 0
        var center: SIMD3<Float> { (min + max) / 2 }
        var extents: SIMD3<Float> { max - min }
    }

    // Fixed initial stage orientation. Viewing position belongs to the user.
    static let stageRotation = simd_quatf(angle: -.pi * 0.39, axis: [0, 1, 0])

    struct VerticalMargins: Equatable {
        var bottom: Float = 0
        var top: Float = 0
        var isSnapped = false
    }

    struct Height: Equatable {
        /// Position of the lowest visible geometry relative to the Volume baseplate.
        let baseplateOffset: Float
        let adjustment: Double
        let range: ClosedRange<Double>
        let isSnapped: Bool
    }

    struct Placement: Equatable {
        /// Effective ratio to source metres, including the configured presentation scale.
        let scale: Float
        let position: SIMD3<Float>
        let height: Height?
        private let rootScale: Float

        init(scale: Float, position: SIMD3<Float>, presentationScale: Float = 1, height: Height? = nil) {
            self.scale = scale
            self.position = position
            self.height = height
            rootScale = scale / presentationScale
        }

        func transform(worldScale: Float = 1, rotation: simd_quatf = RecitalVolumeLayout.stageRotation) -> Transform {
            Transform(scale: SIMD3(repeating: rootScale / worldScale),
                      rotation: rotation, translation: position / worldScale)
        }
    }

    /// Measure the stage once in its fixed initial orientation, in source metres.
    @MainActor
    static func measure(_ root: Entity, in container: Entity, presentationScale: Float = 1,
                        rotation: simd_quatf = stageRotation) throws -> Bounds {
        guard presentationScale.isFinite, presentationScale > 0, presentationScale <= 1 else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let original = root.transform
        defer { root.transform = original }
        root.transform = Transform(rotation: rotation)
        let measured = root.visualBounds(relativeTo: container)
        // The actual white key surface provides the reachable reference height.
        // Use the imported geometry, not an assumed wearer height or a fixed piano dimension.
        guard let middleC = root.findEntity(named: "key_60") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let keyTop = middleC.visualBounds(relativeTo: container).max.y
        let bounds = Bounds(min: measured.min / presentationScale, max: measured.max / presentationScale,
                            keyboardHeight: (keyTop - measured.min.y) / presentationScale)
        let extent = bounds.extents
        guard extent.x.isFinite, extent.y.isFinite, extent.z.isFinite,
              extent.x > 0, extent.y > 0, extent.z > 0,
              bounds.keyboardHeight.isFinite, (0...extent.y).contains(bounds.keyboardHeight) else {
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

    static func verticalRequest(bounds: Bounds?, lifeSize: Bool, isSnapped: Bool) -> VerticalMargins {
        guard lifeSize, let bounds else { return .init(isSnapped: isSnapped) }
        let adjustment = Float(maximumHeightAdjustment)
        return .init(bottom: isSnapped ? 0 : bounds.keyboardHeight + adjustment,
                     top: adjustment, isSnapped: isSnapped)
    }

    static func placement(bounds: Bounds, available: SIMD3<Float>, settings: RecitalVolumeSettings,
                          presentationScale: Float = 1, vertical: VerticalMargins = .init()) -> Placement? {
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
        var position = -bounds.center * scale
        guard settings.lifeSize else {
            return Placement(scale: scale, position: position, presentationScale: presentationScale)
        }
        // The system owns the window's world position. In free placement, use
        // granted visual margins to lower the whole stage until its keyboard
        // approaches the native bar. When snapped, never extend below the surface.
        let lower = vertical.isSnapped ? 0 : -max(0, vertical.bottom)
        let upper = max(0, available.y + max(0, vertical.top) - bounds.extents.y * scale)
        let preferred = vertical.isSnapped ? 0 : -bounds.keyboardHeight * scale
        let baseline = min(upper, max(lower, preferred))
        let minimumAdjustment = max(-maximumHeightAdjustment, Double(lower - baseline))
        let maximumAdjustment = min(maximumHeightAdjustment, Double(upper - baseline))
        let range = minimumAdjustment...maximumAdjustment
        let adjustment = min(range.upperBound, max(range.lowerBound, settings.heightAdjustment))
        let offset = baseline + Float(adjustment)
        position.y = -available.y / 2 + offset - bounds.min.y * scale
        return Placement(scale: scale, position: position, presentationScale: presentationScale,
                         height: Height(baseplateOffset: offset, adjustment: adjustment, range: range,
                                        isSnapped: vertical.isSnapped))
    }
}

struct RecitalVolumeStageView: View {
    let graph: LiveAppGraph

    private var session: RecitalSession { graph.recitalSession }
    let requestID: UUID
    let attempt: Int
    let settings: RecitalVolumeSettings
    @Binding var renderedPlacement: RecitalVolumeLayout.Placement?
    @State private var container = Entity()
    @State private var runtime: RecitalSpatialRuntime?
    @State private var owner = UUID()
    @State private var stageBounds: RecitalVolumeLayout.Bounds?
    @State private var frontBounds: RecitalVolumeLayout.Bounds?
    @State private var stagePresentationScale: Float = 1

    private struct StageIdentity: Equatable {
        let requestID: UUID
        let attempt: Int
    }

    private struct ProgramIdentity: Equatable {
        let stage: ObjectIdentifier?
        let program: UUID
        let loaded: Bool
    }

    private struct PaperIdentity: Equatable {
        let stage: ObjectIdentifier?
        let score: String?
        let request: UUID
    }

    var body: some View {
        let programIdentity = ProgramIdentity(stage: runtime.map(ObjectIdentifier.init),
            program: session.spatialProgramID, loaded: session.program != nil)
        let paperIdentity = PaperIdentity(stage: runtime.map(ObjectIdentifier.init),
            score: session.program?.scoreHash, request: requestID)
        let identity = StageIdentity(requestID: requestID, attempt: attempt)
        PianoVolumeStage(container: container, stageBounds: settings.handsFront ? frontBounds : stageBounds,
                         stagePresentationScale: stagePresentationScale, settings: settings,
                         rotation: settings.handsFront ? runtime?.handsFrontRotation ?? RecitalVolumeLayout.stageRotation
                             : RecitalVolumeLayout.stageRotation,
                         renderedPlacement: $renderedPlacement, ownsStage: { session.ownsStage(owner) }) {
            runtime?.setHandsFront(settings.handsFront)
            let activeKeys = settings.illuminateKeys
                ? session.program?.activeKeys(at: session.positionSeconds) ?? []
                : []
            runtime?.keyHighlights?.apply(activeKeys: activeKeys)
        }
        .task(id: identity) {
            guard !Task.isCancelled, graph.libraryRequest?.id == requestID else { return }
            session.spatialState = .opening
            session.spatialError = nil
            do {
                let stage = try await session.acquireStage(owner: owner)
                try Task.checkCancellation()
                guard graph.libraryRequest?.id == requestID, session.ownsStage(owner) else { return }
                if stage.root.parent !== container {
                    stage.root.isEnabled = false
                    stage.root.removeFromParent()
                    container.addChild(stage.root)
                }
                stagePresentationScale = stage.presentationScale
                stageBounds = try RecitalVolumeLayout.measure(stage.root, in: container,
                    presentationScale: stage.presentationScale)
                frontBounds = try RecitalVolumeLayout.measure(stage.root, in: container,
                    presentationScale: stage.presentationScale, rotation: stage.handsFrontRotation)
                runtime = stage
                bindProgram(to: stage)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, graph.libraryRequest?.id == requestID, session.ownsStage(owner) else { return }
                session.spatialState = .closed
                session.spatialError = error.localizedDescription
                session.suspend(presentation: requestID)
            }
        }
        .onChange(of: programIdentity) {
            guard let runtime, session.ownsStage(owner), graph.libraryRequest?.id == requestID else { return }
            bindProgram(to: runtime)
        }
        .task(id: paperIdentity) {
            guard let root = container.children.first, paperIdentity.stage != nil else { return }
            @MainActor func isCurrent() -> Bool {
                !Task.isCancelled && session.ownsStage(owner)
                    && paperIdentity.stage == runtime.map(ObjectIdentifier.init)
                    && paperIdentity.score == session.program?.scoreHash
                    && graph.libraryRequest?.id == paperIdentity.request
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
            session.releaseStage(owner: owner, transferring: true)
            runtime = nil
            container.children.removeAll()
        }
    }

    private func bindProgram(to stage: RecitalSpatialRuntime) {
        do {
            try stage.bind(session.program, id: session.spatialProgramID, at: session.positionSeconds)
            session.spatialState = .open
            session.spatialError = nil
        } catch {
            session.spatialState = .closed
            session.spatialError = error.localizedDescription
            session.suspend(presentation: requestID)
        }
    }
}

/// Shared physical layout: placement follows actual system grants, never a presumed window pose.
struct PianoVolumeStage: View {
    let container: Entity
    let stageBounds: RecitalVolumeLayout.Bounds?
    let stagePresentationScale: Float
    let settings: RecitalVolumeSettings
    let rotation: simd_quatf
    @Binding var renderedPlacement: RecitalVolumeLayout.Placement?
    let ownsStage: @MainActor () -> Bool
    let updateInstrument: @MainActor () -> Void
    @Environment(\.surfaceSnappingInfo) private var snappingInfo
    @Environment(\.physicalMetrics) private var physicalMetrics
    @Environment(\.windowClippingMargins) private var clippingMargins

    var body: some View {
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
        let verticalRequest = RecitalVolumeLayout.verticalRequest(bounds: stageBounds, lifeSize: settings.lifeSize,
                                                                 isSnapped: snappingInfo.isSnapped)
        let verticalGrant = RecitalVolumeLayout.VerticalMargins(
            bottom: min(verticalRequest.bottom, Float(worldMetrics.convert(clippingMargins.bottom, to: .meters))),
            top: min(verticalRequest.top, Float(worldMetrics.convert(clippingMargins.top, to: .meters))),
            isSnapped: snappingInfo.isSnapped)
        GeometryReader3D { geometry in
            let meters = worldMetrics.convert(geometry.size, to: .meters)
            let window = RecitalVolumeLayout.windowSize(requested: SIMD3(Float(meters.width), Float(meters.height), Float(meters.depth)), maximum: maximum)
            let available = RecitalVolumeLayout.drawableSize(window: window, horizontal: horizontalGrant, depth: depthGrant)
            let placement = stageBounds.flatMap {
                RecitalVolumeLayout.placement(bounds: $0, available: available, settings: settings,
                                              presentationScale: stagePresentationScale, vertical: verticalGrant)
            }
            RealityView { content in
                content.add(container)
            } update: { content in
                guard ownsStage(), let placement, let root = container.children.first else { return }
                // The entities are children of the RealityView, not of the scene's
                // floor origin. Convert the actual local frame into that root space.
                let viewBounds = content.convert(geometry.frame(in: .local), from: .local, to: container)
                var transform = placement.transform(worldScale: worldScale, rotation: rotation)
                transform.translation += viewBounds.center
                if root.transform.matrix != transform.matrix {
                    root.transform = transform
                }
                if !root.isEnabled { root.isEnabled = true }
                updateInstrument()
            }
            .onChange(of: placement, initial: true) { _, placement in
                renderedPlacement = placement
            }
        }
        .frame(width: min(RecitalVolumeLayout.maximumWindowPoints, worldMetrics.convert(CGFloat(requested.x), from: .meters)),
               height: min(RecitalVolumeLayout.maximumWindowPoints, worldMetrics.convert(CGFloat(requested.y), from: .meters)))
        .frame(depth: min(RecitalVolumeLayout.maximumWindowPoints, worldMetrics.convert(CGFloat(requested.z), from: .meters)))
        .preferredWindowClippingMargins(.horizontal, worldMetrics.convert(CGFloat(horizontalRequest), from: .meters))
        .preferredWindowClippingMargins(.depth, worldMetrics.convert(CGFloat(depthRequest), from: .meters))
        .preferredWindowClippingMargins(.bottom, worldMetrics.convert(CGFloat(verticalRequest.bottom), from: .meters))
        .preferredWindowClippingMargins(.top, worldMetrics.convert(CGFloat(verticalRequest.top), from: .meters))
    }
}
