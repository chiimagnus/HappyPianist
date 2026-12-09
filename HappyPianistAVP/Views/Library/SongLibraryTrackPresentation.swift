import Foundation
import Library

struct SongLibraryTrackPresentation {
    let title: String
    let subtitle: String

    init(entry: SongLibraryEntry) {
        title = entry.displayName.replacing("_", with: " ")

        let normalizedTitle = entry.displayName.lowercased()
        switch normalizedTitle {
        case let value where value.localizedStandardContains("bohemian rhapsody"):
            subtitle = "Queen · arr. Phillip Keveren"
        case let value where value.localizedStandardContains("despacito"):
            subtitle = "Peter Bence"
        case let value where value.localizedStandardContains("awesome piano"):
            subtitle = "Peter Bence"
        case let value where value.localizedStandardContains("under pressure"):
            subtitle = "David Bowie & Queen"
        default:
            if entry.isBundled == true {
                subtitle = "内置曲目"
            } else {
                subtitle = "导入于 \(entry.importedAt.formatted(date: .abbreviated, time: .omitted))"
            }
        }
    }
}
