import Foundation
import RealityKit
import SwiftUI

#if DEBUG
    enum AppUICaptureRoute: Equatable {
        case library
        case practice(songID: UUID)

        init?(arguments: [String]) {
            guard let destination = Self.value(after: "--ui-capture", in: arguments) else {
                return nil
            }
            switch destination {
            case "library":
                self = .library
            case "practice":
                guard let rawSongID = Self.value(after: "--song-id", in: arguments),
                      let songID = UUID(uuidString: rawSongID)
                else { return nil }
                self = .practice(songID: songID)
            default:
                return nil
            }
        }

        private static func value(after flag: String, in arguments: [String]) -> String? {
            guard let index = arguments.firstIndex(of: flag),
                  arguments.indices.contains(index + 1)
            else { return nil }
            return arguments[index + 1]
        }
    }
#endif

@main
struct HappyPianistAVPApp: App {
    @State private var appState: AppState
    private let graph: LiveAppGraph
    #if DEBUG
        private let uiCaptureRoute: AppUICaptureRoute?
    #endif

    init() {
        RecitalFrameComponent.registerComponent()
        RecitalFrameSystem.registerSystem()
        PracticePianoComponent.registerComponent()
        PracticePianoSystem.registerSystem()
        let graph = LiveAppGraph.make()
        self.graph = graph
        _appState = State(initialValue: graph.appState)
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            let uiCaptureRoute = AppUICaptureRoute(arguments: arguments)
            precondition(
                arguments.contains("--ui-capture") == false || uiCaptureRoute != nil,
                "Invalid --ui-capture arguments"
            )
            self.uiCaptureRoute = uiCaptureRoute
            if case let .practice(songID)? = uiCaptureRoute {
                graph.practiceLaunchViewModel.request(songID: songID)
            }
        #endif
    }

    var body: some SwiftUI.Scene {
        Window("Library", id: WindowID.library) {
            mainWindowRoot
                .environment(graph.pianoSetupCoordinator)
        }
        .windowResizability(.contentSize)

        Window("三角钢琴", id: WindowID.recital) {
            if let claim = graph.arGuideViewModel.practicePianoClaim {
                PracticePianoVolume(viewModel: graph.arGuideViewModel, claim: claim)
                    .id(claim.generation)
            } else {
                RecitalWindowView(session: graph.recitalSession, resolver: graph.songLibraryEntryResolver)
            }
        }
        .windowStyle(.volumetric)
        .defaultWindowPlacement { _, context in
            if let practice = context.windows.first(where: { $0.id == WindowID.practice }) {
                WindowPlacement(.trailing(practice))
            } else {
                WindowPlacement()
            }
        }
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .volumeWorldAlignment(.gravityAligned)
        .defaultWorldScaling(.dynamic)
        .windowResizability(.contentSize)
        .defaultSize(width: RecitalVolumeLayout.width, height: RecitalVolumeLayout.height,
                     depth: RecitalVolumeLayout.depth, in: .meters)

        Window("Preparation", id: WindowID.preparation) {
            PreparationWindowRootView(arGuideViewModel: graph.arGuideViewModel)
                .environment(graph.pianoSetupCoordinator)
        }
        .windowResizability(.contentSize)

        Window("Practice", id: WindowID.practice) {
            PracticeWindowRootView(
                arGuideViewModel: graph.arGuideViewModel,
                launchViewModel: graph.practiceLaunchViewModel
            )
        }
        .windowResizability(.contentSize)

        ImmersiveSpace(id: appState.immersiveSpaceID) {
            ImmersiveView(viewModel: graph.arGuideViewModel)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }

    @ViewBuilder
    private var mainWindowRoot: some View {
        #if DEBUG
            if let uiCaptureRoute {
                uiCaptureRoot(for: uiCaptureRoute)
            } else {
                libraryWindowRoot
            }
        #else
            libraryWindowRoot
        #endif
    }

    private var libraryWindowRoot: some View {
        LibraryWindowRootView(
            appState: appState,
            songLibraryViewModel: graph.songLibraryViewModel,
            practiceLaunchViewModel: graph.practiceLaunchViewModel,
            diagnosticsViewModel: graph.diagnosticsViewModel,
            recitalSession: graph.recitalSession
        )
    }

    #if DEBUG
        @ViewBuilder
        private func uiCaptureRoot(for route: AppUICaptureRoute) -> some View {
            switch route {
            case .library:
                LibraryWindowRootView(
                    appState: appState,
                    songLibraryViewModel: graph.songLibraryViewModel,
                    practiceLaunchViewModel: graph.practiceLaunchViewModel,
                    diagnosticsViewModel: graph.diagnosticsViewModel,
                    recitalSession: graph.recitalSession
                )
            case .practice:
                PracticeWindowRootView(
                    arGuideViewModel: graph.arGuideViewModel,
                    launchViewModel: graph.practiceLaunchViewModel
                )
            }
        }
    #endif
}
