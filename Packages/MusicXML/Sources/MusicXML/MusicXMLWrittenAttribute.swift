public struct MusicXMLStaffDetails: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case kind(MusicXMLStaffDefinition.Kind)
        case lineCount(Int)
        case line(number: Int, appearance: MusicXMLStaffLine)
        case size(percent: Double, notationPercent: Double?)
    }
    public let staffNumber: Int?
    public let hasStaffNumber: Bool
    public let isVisible: Bool?
    public let reservesSpace: Bool?
    public let changes: [Change]
    public init(staffNumber: Int? = nil, hasStaffNumber: Bool = false, isVisible: Bool? = nil,
                reservesSpace: Bool? = nil, changes: [Change] = []) {
        self.staffNumber = staffNumber; self.hasStaffNumber = hasStaffNumber || staffNumber != nil
        self.isVisible = isVisible; self.reservesSpace = reservesSpace; self.changes = changes
    }
    init(element: MusicXMLWrittenElement) {
        self.init(staffNumber: element.attributes["number"].flatMap(Int.init),
            hasStaffNumber: element.attributes["number"] != nil,
            isVisible: MusicXMLLexical.yesNo(element.attributes["print-object"]),
            reservesSpace: MusicXMLLexical.yesNo(element.attributes["print-spacing"]),
            changes: element.children.compactMap { child in
                switch child.name {
                case "staff-type":
                    return MusicXMLStaffDefinition.Kind(rawValue: child.text).map(Change.kind)
                case "staff-lines":
                    return Int(child.text).flatMap { $0 >= 0 ? .lineCount($0) : nil }
                case "line-detail":
                    guard let number = child.attributes["line"].flatMap(Int.init) else { return nil }
                    var appearance = MusicXMLLineStyle(attributes: child.attributes)
                    appearance.lineType = child.attributes["line-type"].flatMap(MusicXMLLineType.init(rawValue:))
                    return .line(number: number, appearance: .init(
                        appearance: appearance,
                        isVisible: child.attributes["print-object"] != "no",
                        width: MusicXMLLexical.tenths(child.attributes["width"]),
                        hasWidth: child.attributes["width"] != nil))
                case "staff-size":
                    guard let percent = Double(child.text), percent.isFinite, percent >= 0 else { return nil }
                    return .size(percent: percent, notationPercent: MusicXMLLexical.finiteNumber(child.attributes["scaling"])
                        .flatMap { $0 >= 0 ? $0 : nil })
                default: return nil
                }
            })
    }
}

public struct MusicXMLWrittenAttribute: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case staves(Int?), instruments(Int?)
        case staffDetails(MusicXMLStaffDetails)
        case partSymbol(MusicXMLPartSymbol?)
        case measureStyle(MusicXMLMeasureStyle)
        case print(MusicXMLPrintInstruction)
        case unsupported(String)
    }
    public let sourceMeasureID: MusicXMLMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let declaredStaffCount: Int?
    public var content: Content
    public let sourceElement: MusicXMLWrittenElement?
    public let sourceReference: MusicXMLSourceReference?

    public init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int, offsetTicks: Int,
                declaredStaffCount: Int? = nil, content: Content,
                sourceElement: MusicXMLWrittenElement? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.sourceMeasureID = sourceMeasureID; self.sourceOrdinal = sourceOrdinal
        self.offsetTicks = offsetTicks; self.declaredStaffCount = declaredStaffCount; self.content = content
        self.sourceElement = sourceElement; self.sourceReference = sourceReference
    }
    init(sourceMeasureID: MusicXMLMeasureID, sourceOrdinal: Int, offsetTicks: Int,
         declaredStaffCount: Int?, element: MusicXMLWrittenElement, sourceReference: MusicXMLSourceReference? = nil) {
        let content: Content
        switch element.name {
        case "staves": content = .staves(Int(element.text).flatMap { $0 >= 0 ? $0 : nil })
        case "instruments": content = .instruments(Int(element.text))
        case "staff-details": content = .staffDetails(.init(element: element))
        case "part-symbol": content = .partSymbol(.init(element: element))
        case "measure-style": content = .measureStyle(.init(element: element))
        case "print": content = .print(.init(sourceMeasureID: sourceMeasureID, sourceOrdinal: sourceOrdinal, element: element))
        default: content = .unsupported(element.name)
        }
        self.init(sourceMeasureID: sourceMeasureID, sourceOrdinal: sourceOrdinal, offsetTicks: offsetTicks,
            declaredStaffCount: declaredStaffCount, content: content, sourceElement: element, sourceReference: sourceReference)
    }
}
