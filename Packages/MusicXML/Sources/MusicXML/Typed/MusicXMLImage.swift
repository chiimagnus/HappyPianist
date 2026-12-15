import Foundation

/// An image declaration. Resource access is supplied by the owning document;
/// a URI never performs file or network I/O.
public struct MusicXMLImage: Equatable, Sendable {
    public enum Field: String, Hashable, Sendable {
        case source, mediaType, width, height, horizontalAlignment, verticalAlignment
    }
    public enum VerticalAlignment: String, Sendable { case top, middle, bottom }
    public let sourceURI: String?
    public let mediaType: String?
    /// Explicit global MusicXML tenths, independent of local staff size.
    public let width: Double?
    public let height: Double?
    public let horizontalAlignment: MusicXMLHorizontalAlignment?
    public let verticalAlignment: VerticalAlignment?
    public let declaredFields: Set<Field>
    public let unsupportedFields: Set<Field>
    public let sourceAttributes: [String: String]
    public private(set) var resource: MusicXMLImageResource?

    public init(element: MusicXMLWrittenElement) {
        let a = element.attributes
        sourceURI = MusicXMLLexical.xmlToken(a["source"])
        mediaType = MusicXMLLexical.xmlToken(a["type"])
        width = MusicXMLLexical.tenths(a["width"])
        height = MusicXMLLexical.tenths(a["height"])
        horizontalAlignment = MusicXMLLexical.xmlToken(a["halign"]).flatMap(MusicXMLHorizontalAlignment.init(rawValue:))
        verticalAlignment = MusicXMLLexical.xmlToken(a["valign"]).flatMap(VerticalAlignment.init(rawValue:))
        let names: [(String, Field)] = [("source", .source), ("type", .mediaType), ("width", .width),
            ("height", .height), ("halign", .horizontalAlignment), ("valign", .verticalAlignment)]
        declaredFields = Set(names.filter { a[$0.0] != nil }.map(\.1))
        var invalid = Set<Field>()
        if sourceURI?.isEmpty != false { invalid.insert(.source) }
        if mediaType?.isEmpty != false { invalid.insert(.mediaType) }
        if a["width"] != nil && width == nil { invalid.insert(.width) }
        if a["height"] != nil && height == nil { invalid.insert(.height) }
        if a["halign"] != nil && horizontalAlignment == nil { invalid.insert(.horizontalAlignment) }
        if a["valign"] != nil && verticalAlignment == nil { invalid.insert(.verticalAlignment) }
        unsupportedFields = invalid
        sourceAttributes = a
    }

    func resolving(_ resources: [String: MusicXMLImageResource]) -> Self {
        var value = self
        value.resource = sourceURI.flatMap { resources[$0] } ?? .unavailable(.notProvided)
        return value
    }
}

public enum MusicXMLImageResource: Equatable, Sendable {
    public enum Origin: Equatable, Sendable { case supplied, archiveEntry(String) }
    public enum UnavailableReason: String, Equatable, Sendable {
        case notProvided, externalReference, invalidReference, missingArchiveEntry, nonFileEntry
        case rejectedByImportPolicy, unreadableEntry
    }
    case available(Data, origin: Origin)
    case unavailable(UnavailableReason)
}
