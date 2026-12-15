import Foundation
public enum MusicXMLOctaveShiftKind: String, Sendable {
    case up, down, stop, `continue`
}

public struct MusicXMLTransposeEvent: Equatable, Sendable {
    public let tick: Int
    public let diatonic: Int?
    public let chromatic: Int
    public let octaveChange: Int
    public let isDouble: Bool
    public let scope: MusicXMLScope
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID?
    public let sourceReference: MusicXMLSourceReference?
    public init(tick: Int, diatonic: Int? = nil, chromatic: Int, octaveChange: Int = 0,
                isDouble: Bool = false, scope: MusicXMLScope,
                measureOccurrenceID: MusicXMLMeasureOccurrenceID? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.tick = tick; self.diatonic = diatonic; self.chromatic = chromatic
        self.octaveChange = octaveChange; self.isDouble = isDouble; self.scope = scope
        self.measureOccurrenceID = measureOccurrenceID; self.sourceReference = sourceReference
    }
}

public struct MusicXMLOctaveShiftEvent: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let kind: MusicXMLOctaveShiftKind
    public let size: Int
    public let numberToken: String?
    public let scope: MusicXMLScope
    public init(sourceID: MusicXMLDirectionID? = nil, performedOccurrenceIndex: Int = 0,
                tick: Int, kind: MusicXMLOctaveShiftKind, size: Int,
                numberToken: String? = nil, scope: MusicXMLScope) {
        self.sourceID = sourceID; self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick; self.kind = kind; self.size = size; self.numberToken = numberToken; self.scope = scope
    }
}
