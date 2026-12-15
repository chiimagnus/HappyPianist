import Foundation

public enum MusicXMLWedgeKind: Equatable, Sendable {
    case crescendoStart, diminuendoStart, stop, `continue`
    case unsupported(String?)
}
public struct MusicXMLWedgeAppearance: Equatable, Sendable {
    public let line: MusicXMLLineStyle
    public let spread: Double?
    public let niente: Bool?
    public let sourceElementID: String?
    public init(line: MusicXMLLineStyle = .init(), spread: Double? = nil, niente: Bool? = nil,
                sourceElementID: String? = nil) {
        self.line = line; self.spread = spread; self.niente = niente; self.sourceElementID = sourceElementID
    }
    init(placementToken: String?, spreadToken: String? = nil, nienteToken: String? = nil,
         lineTypeToken: String? = nil, dashLengthToken: String? = nil, spaceLengthToken: String? = nil,
         defaultXToken: String? = nil, defaultYToken: String? = nil, relativeXToken: String? = nil,
         relativeYToken: String? = nil, colorToken: String? = nil, sourceElementID: String? = nil) {
        let source = Dictionary(uniqueKeysWithValues: [
            ("placement", placementToken), ("spread", spreadToken), ("niente", nienteToken),
            ("line-type", lineTypeToken), ("dash-length", dashLengthToken), ("space-length", spaceLengthToken),
            ("default-x", defaultXToken), ("default-y", defaultYToken), ("relative-x", relativeXToken),
            ("relative-y", relativeYToken), ("color", colorToken), ("id", sourceElementID)
        ].compactMap { key, value in value.map { (key, $0) } })
        line = .init(attributes: source); spread = MusicXMLLexical.tenths(spreadToken)
        niente = MusicXMLLexical.yesNo(nienteToken); self.sourceElementID = sourceElementID
    }
    public var placement: MusicXMLPlacement? { line.style.placement }
}
public struct MusicXMLWedgeEndpointID: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let direction: MusicXMLDirectionOccurrenceID
    public let elementOrdinal: Int
    public init(direction: MusicXMLDirectionOccurrenceID, elementOrdinal: Int) {
        self.direction = direction; self.elementOrdinal = elementOrdinal
    }
    public var description: String { "\(direction):wedge:\(elementOrdinal)" }
}
public struct MusicXMLWedgeEvent: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int
    public let sourceElementOrdinal: Int
    public let performedSpanGroup: Int?
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { .init(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }
    public var endpointID: MusicXMLWedgeEndpointID? {
        performedID.map { .init(direction: $0, elementOrdinal: sourceElementOrdinal) }
    }
    public let tick: Int
    public let writtenTick: Int
    public let kind: MusicXMLWedgeKind
    public let numberToken: String?
    public let scope: MusicXMLScope
    public let voiceToken: String?
    public let appearance: MusicXMLWedgeAppearance
    public let editorial: MusicXMLEditorial?
    public let sourceReference: MusicXMLSourceReference?
    public init(sourceID: MusicXMLDirectionID? = nil, performedOccurrenceIndex: Int = 0,
                sourceElementOrdinal: Int = 0, performedSpanGroup: Int? = nil,
                tick: Int, writtenTick: Int? = nil, kind: MusicXMLWedgeKind, numberToken: String?,
                scope: MusicXMLScope, voiceToken: String? = nil,
                appearance: MusicXMLWedgeAppearance = .init(), editorial: MusicXMLEditorial? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.sourceID = sourceID; self.performedOccurrenceIndex = performedOccurrenceIndex
        self.sourceElementOrdinal = sourceElementOrdinal; self.performedSpanGroup = performedSpanGroup
        self.tick = tick; self.writtenTick = writtenTick ?? tick; self.kind = kind
        self.numberToken = numberToken; self.scope = scope; self.voiceToken = voiceToken
        self.appearance = appearance; self.editorial = editorial; self.sourceReference = sourceReference
    }
    public var normalizedNumberToken: String {
        guard let numberToken else { return "1" }
        let token = MusicXMLLexical.xmlToken(numberToken) ?? ""
        return Int(token).map(String.init) ?? token
    }
    public var numberLevel: MusicXMLNumberLevel { .init(numberToken) }
    var pairKey: MusicXMLWedgePairKey {
        .init(partID: scope.partID, staff: scope.staff, voice: scope.voice.map(String.init) ?? voiceToken,
              numberToken: normalizedNumberToken, isEditorialReference: editorial?.isReference == true)
    }
}
struct MusicXMLWedgePairKey: Equatable, Hashable, Sendable {
    let partID: String
    let staff: Int?
    let voice: String?
    let numberToken: String
    let isEditorialReference: Bool
}
