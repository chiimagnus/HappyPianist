import RealityKit
import SwiftUI

/// A static, inline stage. Selection never reloads the models or starts a recital session.
struct LibraryStagePreview: View {
    let isVisible: Bool
    let graph: LiveAppGraph

    private var session: RecitalSession { graph.recitalSession }
    @Environment(\.scenePhase) private var scenePhase
    @State private var bounds: RecitalVolumeLayout.Bounds?
    @State private var loadError: String?
    @State private var performerTitle: String?
    @State private var performerLicense: String?
    @State private var stagePresentationScale: Float = 1
    @State private var attempt = 0
    @State private var owner = UUID()
    @State private var container = Entity()

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                stage
                    .frame(depth: min(geometry.size.width, geometry.size.height) * 0.6)
                    .frame(depth: 0, alignment: .back)
            }
            if bounds != nil, let performerLicense {
                Text(verbatim: performerLicense)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .overlay {
            if let loadError {
                ContentUnavailableView {
                    Label("无法加载舞台", systemImage: "pianokeys")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("重试") { attempt += 1 }
                }
            }
        }
        .opacity(isVisible ? 1 : 0)
    }

    private var stage: some View {
        GeometryReader3D { geometry in
            RealityView { content in
                content.add(container)
            } update: { content in
                guard session.ownsStage(owner) else { return }
                // A protruding 3D entity can occlude a native modal even when its window is dimmed.
                container.isEnabled = isVisible
                guard let bounds, let root = container.children.first else { return }
                Self.place(root, bounds: bounds, presentationScale: stagePresentationScale,
                           in: content.convert(geometry.frame(in: .local), from: .local, to: container))
                if !root.isEnabled { root.isEnabled = true }
            } placeholder: {
                ProgressView("正在加载舞台…")
            }
            .overlay {
                if bounds == nil, loadError == nil { ProgressView("正在加载舞台…") }
            }
            // Returning to an active Library reacquires the existing shared stage.
            .task(id: graph.libraryRequest == nil && scenePhase == .active ? attempt : nil) {
                guard !Task.isCancelled, graph.libraryRequest == nil, scenePhase == .active else { return }
                bounds = nil
                loadError = nil
                do {
                    let stage = try await session.acquireStage(owner: owner)
                    try Task.checkCancellation()
                    guard graph.libraryRequest == nil, scenePhase == .active,
                          session.ownsStage(owner) else { return }
                    if stage.root.parent !== container {
                        stage.root.isEnabled = false
                        stage.root.removeFromParent()
                        container.addChild(stage.root)
                    }
                    stagePresentationScale = stage.presentationScale
                    bounds = try RecitalVolumeLayout.measure(stage.root, in: container,
                        presentationScale: stage.presentationScale)
                    performerTitle = stage.performerTitle
                    performerLicense = stage.performerLicense
                    container.isEnabled = isVisible
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, graph.libraryRequest == nil, scenePhase == .active,
                          session.ownsStage(owner) else { return }
                    loadError = error.localizedDescription
                }
            }
            .onDisappear {
                session.releaseStage(owner: owner, transferring: graph.libraryRequest != nil)
                container.children.removeAll()
                bounds = nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("钢琴与演奏者预览")
            .accessibilityValue(bounds != nil ? "已加载 · \(performerTitle ?? "演奏者")" : loadError != nil ? "加载失败" : "正在加载")
            .accessibilityIdentifier("library.stagePreview")
            .accessibilityHidden(!isVisible)
        }
    }

    /// Fit the upright stage to the panel's actual spatial frame.
    private static func place(_ root: Entity, bounds: RecitalVolumeLayout.Bounds,
                              presentationScale: Float, in frame: BoundingBox) {
        guard let placement = RecitalVolumeLayout.placement(bounds: bounds, available: frame.extents,
            settings: .init(), presentationScale: presentationScale) else { return }
        var transform = placement.transform()
        transform.translation += frame.center
        if root.transform.matrix != transform.matrix {
            root.transform = transform
        }
    }
}
