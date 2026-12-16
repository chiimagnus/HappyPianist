import Foundation
public enum MusicXMLOctaveShiftKind: String, Sendable {
    case up, down, stop, `continue`
}

public struct MusicXMLTransposeEvent: Equatable, Sendable {
    public let tick: Int
    public let diatonic: Int?
    public let chromatic: Double
    public let octaveChange: Int
    public let doubling: MusicXMLOctaveDirection?
    public let scope: MusicXMLScope
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID?
    public let sourceReference: MusicXMLSourceReference?
    public let sourceElement: MusicXMLWrittenElement?
    public internal(set) var clearsTraversalState = false
    public init(tick: Int, diatonic: Int? = nil, chromatic: Double, octaveChange: Int = 0,
                doubling: MusicXMLOctaveDirection? = nil, scope: MusicXMLScope,
                measureOccurrenceID: MusicXMLMeasureOccurrenceID? = nil, sourceReference: MusicXMLSourceReference? = nil,
                sourceElement: MusicXMLWrittenElement? = nil) {
        self.tick = tick; self.diatonic = diatonic; self.chromatic = chromatic
        self.octaveChange = octaveChange; self.doubling = doubling; self.scope = scope
        self.measureOccurrenceID = measureOccurrenceID; self.sourceReference = sourceReference
        self.sourceElement = sourceElement
    }

    func precedes(_ other: Self) -> Bool {
        if tick != other.tick { return tick < other.tick }
        if let lhs = measureOccurrenceID, let rhs = other.measureOccurrenceID, lhs != rhs {
            if lhs.occurrenceIndex != rhs.occurrenceIndex { return lhs.occurrenceIndex < rhs.occurrenceIndex }
            return lhs.sourceMeasureID.sourceMeasureIndex < rhs.sourceMeasureID.sourceMeasureIndex
        }
        switch (sourceReference, other.sourceReference) {
        case let (lhs?, rhs?):
            let lhsGroup = lhs.partwiseElementPath.dropLast()
            let rhsGroup = rhs.partwiseElementPath.dropLast()
            if lhsGroup != rhsGroup { return lhsGroup.lexicographicallyPrecedes(rhsGroup) }
        case (nil, _?): return true
        case (_?, nil): return false
        case (nil, nil): break
        }
        let specificity = (scope.staff == nil ? 0 : 1) + (scope.voice == nil ? 0 : 1)
        let otherSpecificity = (other.scope.staff == nil ? 0 : 1) + (other.scope.voice == nil ? 0 : 1)
        return specificity < otherSpecificity
    }

    func retimed(to tick: Int, owner: MusicXMLMeasureOccurrenceID?, keepingSource: Bool) -> Self {
        var result = Self(tick: tick, diatonic: diatonic, chromatic: chromatic, octaveChange: octaveChange,
            doubling: doubling, scope: scope, measureOccurrenceID: owner,
            sourceReference: keepingSource ? sourceReference : nil, sourceElement: keepingSource ? sourceElement : nil)
        result.clearsTraversalState = clearsTraversalState
        return result
    }

    init?(element: MusicXMLWrittenElement, tick: Int, owner: MusicXMLMeasureOccurrenceID,
          sourceReference: MusicXMLSourceReference?) {
        let staff = MusicXMLLexical.xmlToken(element.attributes["number"]).flatMap(Int.init)
        guard element.attributes["number"] == nil || (staff ?? 0) > 0 else { return nil }
        var diatonic: Int?
        var chromatic: Double?
        var octaveChange: Int?
        var doubling: MusicXMLOctaveDirection?
        for child in element.children {
            switch child.name {
            case "diatonic":
                guard diatonic == nil, let value = MusicXMLLexical.xmlToken(child.text).flatMap(Int.init) else { return nil }
                diatonic = value
            case "chromatic":
                guard chromatic == nil, let value = MusicXMLLexical.finiteNumber(child.text),
                      value != 0 || !child.text.utf8.contains(where: { (49...57).contains($0) }) else { return nil }
                chromatic = value
            case "octave-change":
                guard octaveChange == nil, let value = MusicXMLLexical.xmlToken(child.text).flatMap(Int.init) else { return nil }
                octaveChange = value
            case "double":
                guard doubling == nil, let above = MusicXMLLexical.yesNo(child.attributes["above"] ?? "no") else { return nil }
                doubling = above ? .up : .down
            default: continue
            }
        }
        guard let chromatic else { return nil }
        self.init(tick: tick, diatonic: diatonic, chromatic: chromatic, octaveChange: octaveChange ?? 0,
            doubling: doubling, scope: .init(partID: owner.sourceMeasureID.partID, staff: staff),
            measureOccurrenceID: owner, sourceReference: sourceReference, sourceElement: element)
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
