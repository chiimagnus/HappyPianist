import Foundation

/// One typed direction-type declaration and its current visit.
public struct MusicXMLWrittenDirection: Equatable, Sendable {
    public let sourceID: MusicXMLDirectionID
    public let sourceElementOrdinal: Int
    public var performedOccurrenceIndex: Int
    public var tick: Int
    public var measureStartTick: Int
    public let scope: MusicXMLScope
    public let voiceToken: String?
    public let content: MusicXMLDirectionContent
    public var editorial: MusicXMLEditorial?
    public let sourceElement: MusicXMLWrittenElement?
    public let sourceReference: MusicXMLSourceReference?
    public let offsetToken: String?
    public let sourceDirectionAttributes: MusicXMLOpaqueAttributes
    public let sourceDirectionTypeAttributes: MusicXMLOpaqueAttributes
    public let sourceOffsetAttributes: MusicXMLOpaqueAttributes
    public var performedID: MusicXMLDirectionOccurrenceID { .init(sourceID: sourceID, occurrenceIndex: performedOccurrenceIndex) }
    public var id: String { "\(performedID):written:\(sourceElementOrdinal)" }
    public var placement: MusicXMLPlacement? { content.placement }
    public var placementToken: String? { sourceDirectionAttributes.values["placement"] ?? placement?.rawValue }
    public var isPrintObjectVisible: Bool { content.isVisible }

    public init(sourceID: MusicXMLDirectionID, sourceElementOrdinal: Int, performedOccurrenceIndex: Int = 0,
                tick: Int, measureStartTick: Int, scope: MusicXMLScope, voiceToken: String? = nil,
                content: MusicXMLDirectionContent, editorial: MusicXMLEditorial? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.sourceID = sourceID; self.sourceElementOrdinal = sourceElementOrdinal
        self.performedOccurrenceIndex = performedOccurrenceIndex; self.tick = tick; self.measureStartTick = measureStartTick
        self.scope = scope; self.voiceToken = voiceToken; self.content = content; self.editorial = editorial
        self.sourceReference = sourceReference; sourceElement = nil; offsetToken = nil
        sourceDirectionAttributes = .init(); sourceDirectionTypeAttributes = .init(); sourceOffsetAttributes = .init()
    }
    init(sourceID: MusicXMLDirectionID, sourceElementOrdinal: Int, performedOccurrenceIndex: Int,
         tick: Int, measureStartTick: Int, scope: MusicXMLScope, voiceToken: String?, offsetToken: String?,
         offsetAttributes: [String:String], directionAttributes: [String:String],
         directionTypeAttributes: [String:String], element: MusicXMLWrittenElement,
         editorial: MusicXMLEditorial? = nil, inheritedStyle: [String:String] = [:],
         sourceReference: MusicXMLSourceReference? = nil) {
        self.sourceID = sourceID; self.sourceElementOrdinal = sourceElementOrdinal
        self.performedOccurrenceIndex = performedOccurrenceIndex; self.tick = tick; self.measureStartTick = measureStartTick
        self.scope = scope; self.voiceToken = voiceToken; self.offsetToken = offsetToken
        sourceOffsetAttributes = .init(offsetAttributes); sourceDirectionAttributes = .init(directionAttributes)
        sourceDirectionTypeAttributes = .init(directionTypeAttributes); sourceElement = element
        content = .init(element: element, directionAttributes: directionAttributes, inheritedStyle: inheritedStyle)
        self.editorial = editorial; self.sourceReference = sourceReference
    }
}
