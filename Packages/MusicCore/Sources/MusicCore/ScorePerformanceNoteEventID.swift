import Foundation

public struct ScorePerformanceNoteEventID: Codable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let performedNoteID: ScoreNoteOccurrenceID
    public let generatedOrdinal: Int?

    public var description: String {
        generatedOrdinal.map { "\(performedNoteID.description)#\($0)" } ?? performedNoteID.description
    }
    public init(performedNoteID: ScoreNoteOccurrenceID, generatedOrdinal: Int?) {
        self.performedNoteID = performedNoteID
        self.generatedOrdinal = generatedOrdinal
    }
}
