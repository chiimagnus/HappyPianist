import Diagnostics
import Library
import MusicXML
import SwiftUI
import UniformTypeIdentifiers

struct LibraryWindowRootView: View {
    @Environment(PianoSetupCoordinator.self) private var pianoSetupCoordinator
    @Environment(\.pushWindow) private var pushWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase

    @Bindable var appState: AppState
    @State private var songLibraryViewModel: SongLibraryViewModel
    @State private var practiceLaunchViewModel: PracticeLaunchViewModel
    @State private var diagnosticsViewModel: DiagnosticsViewModel
    let recitalSession: RecitalSession

    init(
        appState: AppState,
        songLibraryViewModel: SongLibraryViewModel,
        practiceLaunchViewModel: PracticeLaunchViewModel,
        diagnosticsViewModel: DiagnosticsViewModel,
        recitalSession: RecitalSession
    ) {
        _appState = Bindable(wrappedValue: appState)
        _songLibraryViewModel = State(initialValue: songLibraryViewModel)
        _practiceLaunchViewModel = State(initialValue: practiceLaunchViewModel)
        _diagnosticsViewModel = State(initialValue: diagnosticsViewModel)
        self.recitalSession = recitalSession
    }

    var body: some View {
        LibraryContentView(
            songLibraryViewModel: songLibraryViewModel,
            diagnosticsViewModel: diagnosticsViewModel,
            isPracticeSetupReady: pianoSetupCoordinator.isSetupReady,
            recitalSession: recitalSession,
            onChoosePiano: {
                closeRecital()
                pianoSetupCoordinator.reset()
                pushWindow(id: WindowID.preparation)
            },
            onStartPractice: { songID in
                guard pianoSetupCoordinator.isSetupReady else { return }
                closeRecital()
                practiceLaunchViewModel.request(songID: songID)
                pushWindow(id: WindowID.practice)
            },
            onStartRecital: {
                let entries = songLibraryViewModel.entries
                guard let entry = entries.first(where: { $0.id == songLibraryViewModel.selectedEntryID }) else { return }
                recitalSession.requestLibrarySong(songID: entry.id, title: SongLibraryTrackPresentation(entry: entry).title)
                openWindow(id: WindowID.recital)
            }
        )
        .onChange(of: scenePhase) {
            guard scenePhase == .active else { return }
            songLibraryViewModel.refreshSelectedPracticeSnapshot()
        }
        .onAppear {
            songLibraryViewModel.refreshSelectedPracticeSnapshot()
        }
    }

    private func closeRecital() {
        guard let request = recitalSession.libraryRequest,
              recitalSession.closeLibraryWindow(request.id) != nil else { return }
        dismissWindow(id: WindowID.recital)
    }
}

struct LibraryContentView: View {
    @Bindable var songLibraryViewModel: SongLibraryViewModel
    @Bindable var diagnosticsViewModel: DiagnosticsViewModel
    let isPracticeSetupReady: Bool
    let recitalSession: RecitalSession
    let onChoosePiano: @MainActor () -> Void
    let onStartPractice: @MainActor (UUID) -> Void
    let onStartRecital: @MainActor () -> Void

    var body: some View {
        SongLibraryView(
            viewModel: songLibraryViewModel,
            diagnosticsViewModel: diagnosticsViewModel,
            isPracticeSetupReady: isPracticeSetupReady,
            recitalSession: recitalSession,
            onChoosePiano: onChoosePiano,
            onStartPractice: onStartPractice,
            onStartRecital: onStartRecital
        )
        .fileImporter(
            isPresented: $songLibraryViewModel.isMusicXMLImporterPresented,
            allowedContentTypes: [.xml, .musicXML, .compressedMusicXML],
            allowsMultipleSelection: true
        ) { result in
            do {
                let selectedURLs = try result.get()
                Task { @MainActor in
                    await songLibraryViewModel.importMusicXML(from: selectedURLs)
                }
            } catch {
                songLibraryViewModel.errorMessage = "导入失败：\(error.localizedDescription)"
            }
        }
    }
}

#Preview("曲库窗口") {
    let graph = LiveAppGraph.make()

    LibraryWindowRootView(
        appState: graph.appState,
        songLibraryViewModel: graph.songLibraryViewModel,
        practiceLaunchViewModel: graph.practiceLaunchViewModel,
        diagnosticsViewModel: graph.diagnosticsViewModel,
        recitalSession: graph.recitalSession
    )
    .environment(graph.pianoSetupCoordinator)
}
