import Foundation
import Library

extension SongLibraryEntry {
    var resourceTitle: String { displayName.replacing("_", with: " ") }
}

/// The two hosts share one folder connection and one resolver per process.
@MainActor
struct SongLibraryServices {
    let viewModel: SongLibraryViewModel
    let resolver: any SongLibraryEntryResolving

    static func make(defaults: UserDefaults = .standard) -> Self {
        let model = SongLibraryViewModel(defaults: defaults)
        return Self(viewModel: model, resolver: model)
    }
}
