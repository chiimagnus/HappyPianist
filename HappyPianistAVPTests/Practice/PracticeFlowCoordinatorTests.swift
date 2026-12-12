import Foundation
import Practice
import MusicXML
import Diagnostics
@testable import HappyPianistAVP
import Testing

@Test
@MainActor
func enterPracticeStepCallsOpenImmersive() async {
    let appState = AppState()
    let practiceSetupState = PracticeSetupState()
    let viewModel = ARGuideViewModel(appState: appState, practiceSetupState: practiceSetupState)

    practiceSetupState.selectedPianoModeID = PianoModeID.virtualPiano.rawValue
    practiceSetupState.setImportedSteps(from: makeTestPreparedPractice())

    var openedIDs: [String] = []
    await viewModel.enterPracticeStep(
        openImmersiveSpace: { id in
            openedIDs.append(id)
            return .opened
        },
        dismissImmersiveSpace: {}
    )

    #expect(openedIDs == [appState.immersiveSpaceID])
    #expect(viewModel.practicePianoClaim != nil)
    #expect(viewModel.practiceLocalizationState == .waitingForProviders)
    #expect(viewModel.practiceSessionViewModel.keyboardGeometry == nil)
}

@Test
@MainActor
func closeImmersiveForStepCallsDismissWhenNotClosed() async {
    let appState = AppState()
    let practiceSetupState = PracticeSetupState()
    let viewModel = ARGuideViewModel(appState: appState, practiceSetupState: practiceSetupState)
    _ = await viewModel.openImmersiveForStep(mode: .practice, openImmersiveSpace: { _ in .opened })

    var dismissCount = 0
    await viewModel.closeImmersiveForStep(expectedClaim: appState.immersiveSpaceClaim, dismissImmersiveSpace: { dismissCount += 1 })
    #expect(dismissCount == 1)
}

@Test
@MainActor
func closeImmersiveForStepDoesNotDismissAnUnownedSpace() async {
    let appState = AppState()
    let practiceSetupState = PracticeSetupState()
    let viewModel = ARGuideViewModel(appState: appState, practiceSetupState: practiceSetupState)
    appState.immersiveSpaceState = .closed

    var dismissCount = 0
    await viewModel.closeImmersiveForStep(expectedClaim: appState.immersiveSpaceClaim, dismissImmersiveSpace: { dismissCount += 1 })
    #expect(dismissCount == 0)
}

@Test
@MainActor
func practiceReplacesTheInputSourceOnlyWhenTheSelectedPianoChanges() async {
    let app = AppState()
    let setup = app.practiceSetupState
    var created: [String?] = []
    let model = ARGuideViewModel(
        appState: app, practiceSetupState: setup,
        pianoModeRegistry: PianoModeRegistryService(modes: PianoModeCatalogService.makeDefaultModes()),
        makePracticeSessionViewModel: { mode in
            created.append(mode)
            return PracticeSessionViewModel(chordAttemptAccumulator: ChordAttemptAccumulator(), sleeper: TaskSleeper())
        }
    )
    let choices: [PianoModeID] = [.virtualPiano, .bluetoothMIDI, .realAudio, .virtualPiano]
    for mode in choices {
        setup.selectedPianoModeID = mode.rawValue
        _ = await model.clearPreparedPracticeForLaunch()
        let selected = model.practiceSessionViewModel
        _ = await model.clearPreparedPracticeForLaunch()
        #expect(model.practiceSessionViewModel === selected)
        #expect(model.practiceViewModel.practiceSessionViewModel === selected)
    }
    #expect(created == [nil] + choices.map { Optional($0.rawValue) })
}
