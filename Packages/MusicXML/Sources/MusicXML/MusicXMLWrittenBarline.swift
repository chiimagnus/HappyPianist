import Foundation

public struct MusicXMLWrittenBarline: Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let measure: MusicXMLMeasureOccurrenceID
        public let ordinal: Int
    }
    public var measureOccurrenceID: MusicXMLMeasureOccurrenceID
    public let sourceOrdinal: Int
    public var tick: Int
    public var content: MusicXMLBarlineContent
    public let sourceElement: MusicXMLWrittenElement?
    public let sourceReference: MusicXMLSourceReference?
    public var editorial: MusicXMLEditorial?
    public var sourceMeasureID: MusicXMLMeasureID { measureOccurrenceID.sourceMeasureID }
    public var id: ID { .init(measure: measureOccurrenceID, ordinal: sourceOrdinal) }

    public init(measureOccurrenceID: MusicXMLMeasureOccurrenceID, sourceOrdinal: Int,
                tick: Int, content: MusicXMLBarlineContent, editorial: MusicXMLEditorial? = nil,
                sourceElement: MusicXMLWrittenElement? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.measureOccurrenceID = measureOccurrenceID; self.sourceOrdinal = sourceOrdinal; self.tick = tick
        self.content = content; self.editorial = editorial; self.sourceElement = sourceElement
        self.sourceReference = sourceReference
    }
    init(measureOccurrenceID: MusicXMLMeasureOccurrenceID, sourceOrdinal: Int, tick: Int,
         element: MusicXMLWrittenElement, editorial: MusicXMLEditorial? = nil,
         sourceReference: MusicXMLSourceReference? = nil) {
        self.init(measureOccurrenceID: measureOccurrenceID, sourceOrdinal: sourceOrdinal, tick: tick,
            content: .init(element: element), editorial: editorial, sourceElement: element,
            sourceReference: sourceReference)
    }

    public var endingEndpoints: [MusicXMLEndingEndpoint] {
        content.elements.compactMap {
            guard case let .ending(content) = $0.content else { return nil }
            return .init(measureOccurrenceID: measureOccurrenceID, barlineOrdinal: sourceOrdinal,
                elementOrdinal: $0.sourceOrdinal, tick: tick, content: content, editorial: editorial)
        }
    }
    public var lineContinuations: [MusicXMLBarlineLineContinuation] {
        content.elements.compactMap {
            guard case let .wavyLine(content) = $0.content else { return nil }
            return .init(measureOccurrenceID: measureOccurrenceID, barlineOrdinal: sourceOrdinal,
                elementOrdinal: $0.sourceOrdinal, tick: tick, content: content, editorial: editorial,
                location: self.content.location, sourceReference: sourceReference)
        }
    }
}

public struct MusicXMLBarlineLineContinuation: Equatable, Sendable {
    public struct SourceID: Hashable, Sendable {
        public let measure: MusicXMLMeasureID
        public let barlineOrdinal: Int
        public let elementOrdinal: Int
    }
    public struct OccurrenceID: Hashable, Sendable {
        public let sourceID: SourceID
        public let measureOccurrenceID: MusicXMLMeasureOccurrenceID
    }
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID
    public let barlineOrdinal: Int
    public let elementOrdinal: Int
    public let tick: Int
    public let content: MusicXMLBarlineWavyLine
    public let editorial: MusicXMLEditorial?
    public let location: MusicXMLBarlineContent.Location
    public let sourceReference: MusicXMLSourceReference?
    public init(measureOccurrenceID: MusicXMLMeasureOccurrenceID, barlineOrdinal: Int,
                elementOrdinal: Int, tick: Int, content: MusicXMLBarlineWavyLine,
                editorial: MusicXMLEditorial? = nil, location: MusicXMLBarlineContent.Location = .right,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.measureOccurrenceID = measureOccurrenceID; self.barlineOrdinal = barlineOrdinal
        self.elementOrdinal = elementOrdinal; self.tick = tick; self.content = content; self.editorial = editorial
        self.location = location; self.sourceReference = sourceReference
    }
    public var sourceID: SourceID {
        .init(measure: measureOccurrenceID.sourceMeasureID, barlineOrdinal: barlineOrdinal, elementOrdinal: elementOrdinal)
    }
    public var occurrenceID: OccurrenceID { .init(sourceID: sourceID, measureOccurrenceID: measureOccurrenceID) }
    public var number: Int? { content.number }
    public var isValid: Bool { content.isValid }
}
