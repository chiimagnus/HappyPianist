import Foundation
import MusicCore

/// A direction-type declaration, not a synthesized playback event.
/// Nested children retain source ordering, spelling and formatting.
public struct MusicXMLWrittenDirection: Equatable, Sendable {
    public struct Element: Equatable, Sendable {
        public let name: String
        public let attributes: [String: String]
        public var text: String = ""
        public var children: [Element] = []
    }

    public let sourceID: ScoreDirectionSourceID
    public let sourceElementOrdinal: Int
    public var performedOccurrenceIndex: Int
    public var tick: Int
    public var measureStartTick: Int
    public let scope: ScoreEventScope
    public let voiceToken: String?
    public let offsetToken: String?
    public let offsetAttributes: [String: String]
    public let directionAttributes: [String: String]
    public let directionTypeAttributes: [String: String]
    public let element: Element

    public var performedID: ScoreDirectionOccurrenceID {
        .init(sourceID: sourceID, occurrenceIndex: performedOccurrenceIndex)
    }

    public var id: String {
        "\(performedID.description):written:\(sourceElementOrdinal)"
    }

    public var placementToken: String? {
        // Dynamics use their enclosing direction's placement, not the
        // placement attribute used by note-attached dynamics.
        directionAttributes["placement"]
    }

    public var isPrintObjectVisible: Bool {
        element.attributes["print-object"] != "no"
    }
}
