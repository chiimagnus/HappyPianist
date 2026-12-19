import Library
import SwiftUI

struct LibraryWindowRootView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase
    let graph: LiveAppGraph

    var body: some View {
        @Bindable var graph = graph
        RecitalResourceLibraryView(library: graph.songLibraryViewModel, resolver: graph.songLibraryEntryResolver,
            performers: graph.performers, path: $graph.libraryPath) { entry, version, performerID in
                Task { @MainActor in
                    guard await graph.performers.activateForRecital(roleID: performerID) else { return }
                    graph.requestLibrarySong(songID: entry.id, title: entry.resourceTitle,
                                             archiveID: version.id) { id in
                        openWindow(id: WindowID.recital, value: id)
                    }
                }
            }
            .frame(minWidth: 640, idealWidth: 820, minHeight: 560, idealHeight: 690)
            .onChange(of: scenePhase == .active ? graph.pendingLibraryActivationID : nil, initial: true) { _, returnID in
                graph.libraryWindowBecameActive(returnID: returnID) { id in dismissWindow(id: WindowID.recital, value: id) }
            }
    }
}
