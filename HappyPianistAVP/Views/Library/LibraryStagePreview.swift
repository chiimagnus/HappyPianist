import Practice
import RealityKit
import SwiftUI

/// A static, inline stage. Selection never reloads the models or starts a recital session.
struct LibraryStagePreview: View {
    let isVisible: Bool
    let session: RecitalSession
    @State private var bounds: RecitalVolumeLayout.Bounds?
    @State private var loadError: String?
    @State private var performerTitle: String?
    @State private var stagePresentationScale: Float = 1
    @State private var attempt = 0

    var body: some View {
        GeometryReader { geometry in
            stage
                .frame(depth: min(geometry.size.width, geometry.size.height) * 0.6)
                .frame(depth: 0, alignment: .back)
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
                bounds = nil
                loadError = nil
                performerTitle = nil
                do {
                    let selected = try await session.loadStage()
                    try Task.checkCancellation()
                    let root = try await RecitalStaticStage.load(stage: selected)
                    try Task.checkCancellation()
                    let container = Entity()
                    container.addChild(root)
                    let scale = selected.configuration.presentation.scale
                    let measured = try RecitalVolumeLayout.measure(root, in: container, presentationScale: scale)
                    // Let the update closure apply the current visibility after async loading.
                    container.isEnabled = false
                    content.add(container)
                    Self.place(root, bounds: measured, presentationScale: scale,
                               in: content.convert(geometry.frame(in: .local), from: .local, to: container))
                    stagePresentationScale = scale
                    bounds = measured
                    performerTitle = selected.configuration.performer.title
                } catch is CancellationError {
                    // SwiftUI owns the cancelled RealityView.
                } catch {
                    guard !Task.isCancelled else { return }
                    loadError = error.localizedDescription
                }
            } update: { content in
                guard let container = content.entities.first else { return }
                // A protruding 3D entity can occlude a native modal even when its window is dimmed.
                container.isEnabled = isVisible
                guard let bounds, let root = container.children.first else { return }
                Self.place(root, bounds: bounds, presentationScale: stagePresentationScale,
                           in: content.convert(geometry.frame(in: .local), from: .local, to: container))
            } placeholder: {
                ProgressView("正在加载舞台…")
            }
            .id(attempt)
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
