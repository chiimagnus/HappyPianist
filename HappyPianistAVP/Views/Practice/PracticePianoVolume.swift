import Practice
import RealityKit
import SwiftUI

/// Reuse the recital window and its physical layout. Only the hand provider and
/// guidance overlays live in the mixed space, not a second copy of the piano.
struct PracticePianoVolume: View {
    let viewModel: ARGuideViewModel
    let claim: AppState.ImmersiveSpaceClaim
    @State private var container = Entity()
    @State private var bounds: RecitalVolumeLayout.Bounds?
    @State private var placement: RecitalVolumeLayout.Placement?
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    private static let playerFacing = simd_quatf(angle: 0, axis: [0, 1, 0])

    var body: some View {
        let attempt = viewModel.practicePianoRetry
        PianoVolumeStage(
            container: container, stageBounds: bounds, stagePresentationScale: 1,
            settings: RecitalVolumeSettings(lifeSize: true), rotation: Self.playerFacing,
            renderedPlacement: $placement, ownsStage: { viewModel.practicePianoClaim == claim },
            updateInstrument: {}
        )
        .task(id: attempt) {
            guard viewModel.practicePianoClaim == claim else { return }
            guard container.children.isEmpty || placement == nil else { return }
            container.children.removeAll()
            bounds = nil
            do {
                let source = try await RecitalStageResources.bundledPiano()
                let model = try await Entity(contentsOf: source.modelURL)
                try Task.checkCancellation()
                let instrument = try GrandPiano(entity: model, geometry: source.geometry)
                let lighting = try await RecitalStageLighting()
                try Task.checkCancellation()
                guard viewModel.practicePianoClaim == claim, viewModel.practicePianoRetry == attempt else { return }
                let stage = Entity()
                stage.addChild(model)
                lighting.install(on: stage)
                let bridge = try PracticePianoBridge(instrument: instrument, viewModel: viewModel, claim: claim)
                stage.components.set(PracticePianoComponent(bridge: bridge))
                container.addChild(stage)
                bounds = try RecitalVolumeLayout.measure(stage, in: container, rotation: Self.playerFacing)
                stage.isEnabled = false // The first volume layout enables it at the actual presentation pose.
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, viewModel.practicePianoClaim == claim,
                      viewModel.practicePianoRetry == attempt else { return }
                container.children.removeAll()
                viewModel.disconnectPracticePiano()
                viewModel.practiceLocalizationViewModel.setPracticeLocalizationState(.failed(reason:
                    .virtualPianoUnavailable("三角钢琴加载失败：\(error.localizedDescription)")))
            }
        }
        .onChange(of: phase == .active && (placement != nil || bounds == nil), initial: true) {
            guard viewModel.practicePianoClaim == claim else { return }
            container.isEnabled = phase == .active && (placement != nil || bounds == nil)
            if !container.isEnabled { viewModel.disconnectPracticePiano() }
        }
        .onChange(of: bounds != nil && placement == nil) {
            guard bounds != nil, placement == nil, viewModel.practicePianoClaim == claim else { return }
            viewModel.practiceLocalizationViewModel.setPracticeLocalizationState(.failed(reason:
                .virtualPianoUnavailable("钢琴暂时无法放入窗口，请调整位置或重新打开。")))
        }
        .onDisappear {
            container.children.removeAll()
            bounds = nil
            guard viewModel.practicePianoClaim == claim else { return }
            viewModel.disconnectPracticePiano()
            viewModel.practiceLocalizationViewModel.setPracticeLocalizationState(.failed(reason:
                .virtualPianoUnavailable("钢琴窗口已关闭。")))
            let dismiss = makePracticeImmersiveDismissHandler(dismissImmersiveSpace)
            Task {
                await viewModel.closeImmersiveForStep(expectedClaim: claim, dismissImmersiveSpace: dismiss)
            }
        }
    }
}

/// RealityKit owns the update cadence. The score transport is sampled here, never advanced.
@MainActor
final class PracticePianoBridge {
    private let instrument: GrandPiano
    private weak var viewModel: ARGuideViewModel?
    private let claim: AppState.ImmersiveSpaceClaim
    private var mapping: PracticePianoMapping
    private var previousNotes = Set<Int>()
    private var previousSustain = false

    init(instrument: GrandPiano, viewModel: ARGuideViewModel, claim: AppState.ImmersiveSpaceClaim) throws {
        self.instrument = instrument
        self.viewModel = viewModel
        self.claim = claim
        mapping = try PracticePianoMapping(geometry: instrument.geometry)
    }

    func update() {
        guard let viewModel, viewModel.practicePianoClaim == claim else { return }
        let pose = instrument.entity.transformMatrix(relativeTo: .immersiveSpace)
        viewModel.updatePracticePiano(mapping.located(in: pose), claim: claim)
        let output = viewModel.practiceSessionViewModel.pianoOutput
            .merging(viewModel.aiPerformanceViewModel.duetPianoOutput)
        let notes = output.notes
        let sustain = output.sustain
        guard notes != previousNotes || sustain != previousSustain else { return }
        previousNotes = notes
        previousSustain = sustain
        let depths: [Float] = instrument.geometry.keys.map { notes.contains($0.midi) ? 1 : 0 }
        instrument.applyMechanics(depths: depths, sustain: sustain ? 1 : 0)
    }
}

struct PracticePianoComponent: Component {
    let bridge: PracticePianoBridge
}

@MainActor
struct PracticePianoSystem: System {
    private static let query = EntityQuery(where: .has(PracticePianoComponent.self))
    init(scene: RealityKit.Scene) {}
    func update(context: SceneUpdateContext) {
        for stage in context.entities(matching: Self.query, updatingSystemWhen: .rendering) where stage.isEnabledInHierarchy {
            stage.components[PracticePianoComponent.self]?.bridge.update()
        }
    }
}
