import RealityKit
import SwiftUI

/// A static, inline stage. Selection never reloads the models or starts a recital session.
struct LibraryStagePreview: View {
    let isVisible: Bool
    @State private var bounds: RecitalVolumeLayout.Bounds?
    @State private var loadError: String?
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
                do {
                    let root = try await RecitalStaticStage.load()
                    RecitalStaticStage.showPaper(root.findEntity(named: "reference_score_paper"), for: nil)
                    try Task.checkCancellation()
                    let container = Entity()
                    container.addChild(root)
                    let measured = try RecitalVolumeLayout.measure(root, in: container)
                    // Let the update closure apply the current visibility after async loading.
                    container.isEnabled = false
                    content.add(container)
                    Self.place(root, bounds: measured, in: content.convert(geometry.frame(in: .local), from: .local, to: container))
                    bounds = measured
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
                Self.place(root, bounds: bounds, in: content.convert(geometry.frame(in: .local), from: .local, to: container))
            } placeholder: {
                ProgressView("正在加载舞台…")
            }
            .id(attempt)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("钢琴与演奏者预览")
            .accessibilityValue(bounds != nil ? "已加载" : loadError != nil ? "加载失败" : "正在加载")
            .accessibilityIdentifier("library.stagePreview")
            .accessibilityHidden(!isVisible)
        }
    }

    /// Fit the upright stage to the panel's actual spatial frame.
    private static func place(_ root: Entity, bounds: RecitalVolumeLayout.Bounds, in frame: BoundingBox) {
        guard let placement = RecitalVolumeLayout.placement(bounds: bounds, available: frame.extents, settings: .init()) else { return }
        var transform = placement.transform()
        transform.translation += frame.center
        if root.transform.matrix != transform.matrix {
            root.transform = transform
        }
    }
}
