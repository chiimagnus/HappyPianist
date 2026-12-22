import Library
import SwiftUI

struct LibraryWindowRootView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase
    let graph: LiveAppGraph

    var body: some View {
        @Bindable var graph = graph
        RecitalResourceLibraryView(library: graph.songLibraryViewModel, session: graph.recitalSession,
            selection: $graph.librarySelection, onPlay: { version in
                graph.requestLibrarySong(version) { id in
                    openWindow(id: WindowID.recital, value: id)
                }
            })
            .frame(minWidth: 660, idealWidth: 980, minHeight: 560, idealHeight: 690)
            .onChange(of: scenePhase == .active ? graph.pendingLibraryActivationID : nil, initial: true) { _, returnID in
                graph.libraryWindowBecameActive(returnID: returnID) { id in dismissWindow(id: WindowID.recital, value: id) }
            }
    }
}
