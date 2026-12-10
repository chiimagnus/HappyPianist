import Foundation
import MusicCore

public struct MusicXMLTransposeEvent: Equatable, Sendable {
    public let tick: Int
    public let diatonic: Int?
    public let chromatic: Int
    public let octaveChange: Int
    public let isDouble: Bool
    public let scope: ScoreEventScope
}

public struct MusicXMLOctaveShiftEvent: Equatable, Sendable {
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let kind: ScoreOctaveShiftKind
    public let size: Int
    public let numberToken: String?
    public let scope: ScoreEventScope
}
