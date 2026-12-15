import Foundation

/// A complete source declaration at a boundary in the ordered part-list.
/// Stop children remain available as source facts, but have no display meaning.
public struct MusicXMLPartGroupDeclaration: Equatable, Sendable {
    public enum Role: String, Sendable { case start, stop }
    public enum Barline: String, Sendable { case yes, no; case mensurstrich = "Mensurstrich" }
    public let sourceOrdinal: Int
    public let partListIndex: Int
    public let element: MusicXMLWrittenElement
    public let sourceReference: MusicXMLSourceReference?
    public var role: Role? { MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(Role.init(rawValue:)) }
    public var number: String { MusicXMLLexical.xmlToken(element.attributes["number"]) ?? "1" }
    public var symbol: MusicXMLPartSymbol? {
        guard role == .start else { return nil }
        guard let value = element.children.last(where: { $0.name == "group-symbol" }) else { return .init(kind: .none) }
        guard let kind = MusicXMLPartSymbol.Kind(rawValue: value.text) else { return nil }
        return .init(kind: kind, style: .init(attributes: value.attributes))
    }
    public var barline: Barline? {
        guard role == .start else { return nil }
        guard let value = element.children.last(where: { $0.name == "group-barline" }) else { return .yes }
        return Barline(rawValue: value.text)
    }
    public var barlineStyle: MusicXMLStyle {
        .init(attributes: element.children.last(where: { $0.name == "group-barline" })?.attributes ?? [:])
    }
    public var name: MusicXMLNameDisplay? {
        role == .start ? MusicXMLNameDisplay.header("group-name", in: element.children) : nil
    }
    public var abbreviation: MusicXMLNameDisplay? {
        role == .start ? MusicXMLNameDisplay.header("group-abbreviation", in: element.children) : nil
    }
    public var hasGroupTime: Bool {
        guard role == .start, let value = element.children.first(where: { $0.name == "group-time" }) else { return false }
        return value.attributes.isEmpty && value.children.isEmpty && value.text.isEmpty
    }

    public init(sourceOrdinal: Int, partListIndex: Int, element: MusicXMLWrittenElement,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.sourceOrdinal = sourceOrdinal
        self.partListIndex = partListIndex
        self.element = element
        self.sourceReference = sourceReference
    }
}

/// Paired declarations retain original source members, including after selection
/// or repeat expansion. Consumers intersect these IDs with their displayed parts.
public struct MusicXMLPartGroup: Equatable, Sendable {
    public let start: MusicXMLPartGroupDeclaration
    public let stop: MusicXMLPartGroupDeclaration
    public let memberPartIDs: [String]

    public static func resolve(_ declarations: [MusicXMLPartGroupDeclaration], partIDs: [String]) -> [Self] {
        var open: [String: [MusicXMLPartGroupDeclaration]] = [:]
        var result: [Self] = []
        for value in declarations.sorted(by: { $0.sourceOrdinal < $1.sourceOrdinal }) {
            switch value.role {
            case .start:
                open[value.number, default: []].append(value)
            case .stop:
                // Reusing a number while it remains open is ambiguous. Preserve
                // those declarations without inventing a nested group identity.
                guard let starts = open.removeValue(forKey: value.number), starts.count == 1,
                      let start = starts.first, start.partListIndex < value.partListIndex,
                      start.partListIndex >= 0, value.partListIndex <= partIDs.count else { continue }
                result.append(.init(start: start, stop: value,
                    memberPartIDs: Array(partIDs[start.partListIndex..<value.partListIndex])))
            case nil: break
            }
        }
        return result.sorted { $0.start.sourceOrdinal < $1.start.sourceOrdinal }
    }
}
