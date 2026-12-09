import Foundation

public struct ScoreNoteOccurrenceID: Codable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let sourceID: ScoreSourceNoteID
    public let occurrenceIndex: Int

    public init(sourceID: ScoreSourceNoteID, occurrenceIndex: Int) {
        self.sourceID = sourceID
        self.occurrenceIndex = occurrenceIndex
    }

    public var description: String {
        "\(sourceID.description)@\(occurrenceIndex)"
    }
}

public struct ScoreDirectionOccurrenceID: Codable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let sourceID: ScoreDirectionSourceID
    public let occurrenceIndex: Int

    public init(sourceID: ScoreDirectionSourceID, occurrenceIndex: Int) {
        self.sourceID = sourceID
        self.occurrenceIndex = occurrenceIndex
    }

    public var description: String {
        "\(sourceID.description)@\(occurrenceIndex)"
    }
}
