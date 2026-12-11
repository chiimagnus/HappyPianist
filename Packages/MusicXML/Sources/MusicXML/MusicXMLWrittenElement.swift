import Foundation

/// An ordered written XML element, independent of derived performance events.
public struct MusicXMLWrittenElement: Equatable, Sendable {
    public let name: String
    public let attributes: [String: String]
    public var text: String = ""
    public var children: [MusicXMLWrittenElement] = []
}
