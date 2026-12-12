import Diagnostics
import MusicXML
import Practice
import RealityKit
import SwiftUI

@main
struct HappyPianistMacApp: App {
    private let loader: RecitalArchiveLoader
    private let session: RecitalSession

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
        let diagnostics = AppDiagnosticsReporter(exportStore: FileDiagnosticsStore())
        let preparation = PracticePreparationService(
            diagnosticsReporter: diagnostics, parser: MusicXMLParser(), stepBuilder: PracticeStepBuilder()
        )
        loader = RecitalArchiveLoader(
            rootURL: Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"),
            preparation: preparation, stageConfigurationURL: RecitalStageResources.bundledConfigurationURL
        )
        session = RecitalSession(loader: loader, diagnostics: diagnostics)
    }

    var body: some SwiftUI.Scene {
        Window("Happy Pianist", id: "recital") {
            MacRecitalView(loader: loader, session: session)
                .frame(minWidth: 720, minHeight: 480)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1160, height: 760)
    }
}
