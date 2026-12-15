import Foundation

/// The stable address of a note declaration. Values are not renumbered by selection or traversal.
public struct MusicXMLNoteID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let partID: String
    public let sourceMeasureIndex: Int
    public let sourceMeasureNumberToken: String?
    public let staff: Int?
    public let voice: Int?
    public let sourceOrdinal: Int
    public init(partID: String, sourceMeasureIndex: Int, sourceMeasureNumberToken: String?,
                staff: Int?, voice: Int?, sourceOrdinal: Int) {
        self.partID = partID; self.sourceMeasureIndex = sourceMeasureIndex
        self.sourceMeasureNumberToken = sourceMeasureNumberToken
        self.staff = staff; self.voice = voice; self.sourceOrdinal = sourceOrdinal
    }
    public var measureID: MusicXMLMeasureID {
        .init(partID: partID, sourceMeasureIndex: sourceMeasureIndex, sourceNumberToken: sourceMeasureNumberToken)
    }
    public var description: String {
        [partID, String(sourceMeasureIndex), sourceMeasureNumberToken ?? "null",
         staff.map(String.init) ?? "null", voice.map(String.init) ?? "null",
         String(sourceOrdinal)].joined(separator: ":")
    }
}

public struct MusicXMLMeasureID: Equatable, Hashable, Sendable {
    public let partID: String
    public let sourceMeasureIndex: Int
    public let sourceNumberToken: String?
    public init(partID: String, sourceMeasureIndex: Int, sourceNumberToken: String? = nil) {
        self.partID = partID; self.sourceMeasureIndex = max(0, sourceMeasureIndex)
        self.sourceNumberToken = sourceNumberToken
    }
}

public struct MusicXMLDirectionID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let partID: String
    public let sourceMeasureIndex: Int
    public let sourceMeasureNumberToken: String?
    public let sourceOrdinal: Int
    public init(partID: String, sourceMeasureIndex: Int, sourceMeasureNumberToken: String?,
                sourceOrdinal: Int) {
        self.partID = partID; self.sourceMeasureIndex = sourceMeasureIndex
        self.sourceMeasureNumberToken = sourceMeasureNumberToken; self.sourceOrdinal = sourceOrdinal
    }
    public var measureID: MusicXMLMeasureID {
        .init(partID: partID, sourceMeasureIndex: sourceMeasureIndex, sourceNumberToken: sourceMeasureNumberToken)
    }
    public var description: String {
        [partID, String(sourceMeasureIndex), sourceMeasureNumberToken ?? "null",
         String(sourceOrdinal)].joined(separator: ":")
    }
}

public struct MusicXMLNotationID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let sourceNoteID: MusicXMLNoteID
    public let sourceOrdinal: Int
    public init(sourceNoteID: MusicXMLNoteID, sourceOrdinal: Int) {
        self.sourceNoteID = sourceNoteID; self.sourceOrdinal = sourceOrdinal
    }
    public var description: String { "\(sourceNoteID):notation:\(max(0, sourceOrdinal))" }
}

public struct MusicXMLFingeringID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let sourceNoteID: MusicXMLNoteID
    public let sourceOrdinal: Int
    public init(sourceNoteID: MusicXMLNoteID, sourceOrdinal: Int) {
        self.sourceNoteID = sourceNoteID; self.sourceOrdinal = sourceOrdinal
    }
    public var description: String { "\(sourceNoteID):fingering:\(max(0, sourceOrdinal))" }
}

public struct MusicXMLNoteOccurrenceID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let sourceID: MusicXMLNoteID
    public let occurrenceIndex: Int
    public init(sourceID: MusicXMLNoteID, occurrenceIndex: Int) {
        self.sourceID = sourceID; self.occurrenceIndex = occurrenceIndex
    }
    public var description: String { "\(sourceID)@\(occurrenceIndex)" }
}

public struct MusicXMLDirectionOccurrenceID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let sourceID: MusicXMLDirectionID
    public let occurrenceIndex: Int
    public init(sourceID: MusicXMLDirectionID, occurrenceIndex: Int) {
        self.sourceID = sourceID; self.occurrenceIndex = occurrenceIndex
    }
    public var description: String { "\(sourceID)@\(occurrenceIndex)" }
}

public struct MusicXMLMeasureOccurrenceID: Equatable, Hashable, Sendable {
    public let sourceMeasureID: MusicXMLMeasureID
    public let occurrenceIndex: Int
    public init(sourceMeasureID: MusicXMLMeasureID, occurrenceIndex: Int) {
        self.sourceMeasureID = sourceMeasureID; self.occurrenceIndex = max(0, occurrenceIndex)
    }
}

public struct MusicXMLScope: Equatable, Hashable, Sendable {
    public let partID: String
    public let staff: Int?
    public let voice: Int?
    public init(partID: String, staff: Int? = nil, voice: Int? = nil) {
        self.partID = partID; self.staff = staff; self.voice = voice
    }
}

/// One current visit to a written measure. The source address and visit index are independent.
public struct MusicXMLMeasure: Equatable, Sendable {
    public let partID: String
    public let measureNumber: Int
    public let sourceMeasureIndex: Int
    public let sourceMeasureNumberToken: String?
    public let occurrenceIndex: Int
    public let repeatPass: Int?
    public let startTick: Int
    public let endTick: Int
    public let sourceReference: MusicXMLSourceReference?
    public var sourceMeasureID: MusicXMLMeasureID {
        .init(partID: partID, sourceMeasureIndex: sourceMeasureIndex,
              sourceNumberToken: sourceMeasureNumberToken)
    }
    public var occurrenceID: MusicXMLMeasureOccurrenceID {
        .init(sourceMeasureID: sourceMeasureID, occurrenceIndex: occurrenceIndex)
    }
    public init(partID: String, measureNumber: Int, sourceMeasureIndex: Int,
                sourceMeasureNumberToken: String?, occurrenceIndex: Int,
                startTick: Int, endTick: Int, repeatPass: Int? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.partID = partID; self.measureNumber = measureNumber
        self.sourceMeasureIndex = sourceMeasureIndex; self.sourceMeasureNumberToken = sourceMeasureNumberToken
        self.occurrenceIndex = occurrenceIndex; self.startTick = startTick; self.endTick = endTick
        self.repeatPass = repeatPass; self.sourceReference = sourceReference
    }
}
