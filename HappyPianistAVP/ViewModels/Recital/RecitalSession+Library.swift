import Library

extension RecitalSession {
    func loadLibrarySong(_ request: LibraryRequest, resolver: any SongLibraryEntryResolving) async {
        await loadSong(request) {
            try? await resolver.resolve(songID: request.songID).get().scoreURL
        }
    }
}
