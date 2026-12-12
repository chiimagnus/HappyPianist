import Diagnostics
import Library
import MusicXML
import SwiftUI
import UniformTypeIdentifiers

struct LibraryWindowRootView: View {
    @Environment(\.openWindow) private var openWindow
    @State var songLibraryViewModel: SongLibraryViewModel
    @State var diagnosticsViewModel: DiagnosticsViewModel
    let recitalSession: RecitalSession

    var body: some View {
        @Bindable var songLibraryViewModel = songLibraryViewModel
        SongLibraryView(
            viewModel: songLibraryViewModel,
            diagnosticsViewModel: diagnosticsViewModel,
            recitalSession: recitalSession,
            onStartRecital: {
                guard let entry = songLibraryViewModel.entries.first(where: {
                    $0.id == songLibraryViewModel.selectedEntryID
                }) else { return }
                recitalSession.requestLibrarySong(songID: entry.id, title: SongLibraryTrackPresentation(entry: entry).title)
                openWindow(id: WindowID.recital)
            }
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
        songLibraryViewModel: graph.songLibraryViewModel,
        diagnosticsViewModel: graph.diagnosticsViewModel,
        recitalSession: graph.recitalSession
    )
}
