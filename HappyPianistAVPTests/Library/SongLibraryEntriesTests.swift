import Foundation
import Library
@testable import HappyPianistAVP
import Testing

@Test
@MainActor
func libraryKeepsTwoUserEntriesWithTheSameDisplayName() {
    let sharedName = "Same Title"
    let first = SongLibraryEntry(
        id: UUID(),
        displayName: sharedName,
        musicXMLFileName: "first.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .distantPast,
        audioFileName: nil
    )
    let imported = SongLibraryEntry(
        id: UUID(),
        displayName: sharedName,
        musicXMLFileName: "imported.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .now,
        audioFileName: nil
    )
    let viewModel = SongLibraryViewModelTestHarness.make(
        index: SongLibraryIndex(entries: [first, imported])
    )

    #expect(viewModel.entries.map(\.id) == [first.id, imported.id])
}

@Test
@MainActor
func libraryDeduplicatesOnlyIdenticalEntryIDs() {
    let id = UUID()
    let first = SongLibraryEntry(
        id: id,
        displayName: "First",
        musicXMLFileName: "first.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .distantPast,
        audioFileName: nil
    )
    let duplicateID = SongLibraryEntry(
        id: id,
        displayName: "Imported",
        musicXMLFileName: "imported.musicxml",
        scoreFileVersionID: UUID(),
        importedAt: .now,
        audioFileName: nil
    )
    let viewModel = SongLibraryViewModelTestHarness.make(
        index: SongLibraryIndex(entries: [first, duplicateID])
    )

    #expect(viewModel.entries == [first])
}
