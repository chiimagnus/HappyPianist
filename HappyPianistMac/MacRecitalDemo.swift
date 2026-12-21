import Foundation

enum MacRecitalDemo {
    static let songID = UUID(uuidString: "2B946CF8-8AE2-4D8C-9087-CBDB49A8125B")!

    static func entry(loader: RecitalArchiveLoader) async throws -> RecitalCatalog.Entry {
        guard let directory = Bundle.main.resourceURL?.appending(path: "RecitalDemo") else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let choices = try await loader.libraryChoices(for: directory.appending(path: "Demo.musicxml"),
            songID: songID, title: "双手 Demo · K.2 Trinity")
        guard let demo = choices.first(where: { $0.source?.performanceFile?.lastPathComponent == "Demo.hpperformance" }) else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        return demo
    }
}
