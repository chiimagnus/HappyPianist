import Foundation
import MusicCore

/// Source barline, including its position and all ordered child declarations.
/// A performed visit changes only the occurrence and tick, never the source.
public struct MusicXMLWrittenBarline: Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let measure: ScoreMeasureOccurrenceID
        public let ordinal: Int
    }

    public var measureOccurrenceID: ScoreMeasureOccurrenceID
    public let sourceOrdinal: Int
    public var tick: Int
    public let element: MusicXMLWrittenElement
    public var editorial: ScoreEditorial? = nil

    public var sourceMeasureID: ScoreSourceMeasureID {
        measureOccurrenceID.sourceMeasureID
    }

    public var id: ID {
        .init(measure: measureOccurrenceID, ordinal: sourceOrdinal)
    }

    public var locationToken: String {
        element.attributes["location"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "right"
    }
}
