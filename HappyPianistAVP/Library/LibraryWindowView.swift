import Library
import MusicXML
import SwiftUI
import UniformTypeIdentifiers

struct LibraryWindowRootView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase
    let graph: LiveAppGraph

    var body: some View {
        @Bindable var songLibraryViewModel = graph.songLibraryViewModel
        SongLibraryView(
            graph: graph,
            onStartRecital: {
                guard graph.performers.isReady, songLibraryViewModel.canModifyLibrary,
                      let entry = songLibraryViewModel.entries.first(where: {
                    $0.id == songLibraryViewModel.selectedEntryID
                }) else { return }
                graph.requestLibrarySong(songID: entry.id, title: SongLibraryTrackPresentation(entry: entry).title) { presentationID in
                    openWindow(id: WindowID.recital, value: presentationID)
                }
            }
        )
        .recitalPerformerImporter(graph.performers)
        .task { await graph.performers.restore() }
        .onDisappear { graph.performers.cancelChange() }
        .onChange(of: scenePhase == .active ? graph.pendingLibraryActivationID : nil, initial: true) { _, returnID in
            graph.libraryWindowBecameActive(returnID: returnID) { presentationID in
                dismissWindow(id: WindowID.recital, value: presentationID)
            }
        }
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
    LibraryWindowRootView(graph: graph)
}
