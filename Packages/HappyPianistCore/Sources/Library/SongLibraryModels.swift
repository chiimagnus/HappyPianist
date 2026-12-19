import Foundation

public struct SongLibraryEntry: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let displayName: String

    public init(id: UUID, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}
