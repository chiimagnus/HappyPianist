import Foundation

/// A source-owned graphical image. The host supplies bytes; a renderer does not
/// interpret the source locator as permission to read files or use a network.
public struct ScoreWrittenImage: Equatable, Sendable {
    public enum Field: Hashable, Sendable {
        case source, mediaType, width, height, horizontalAlignment, verticalAlignment
    }
    public enum VerticalAlignment: Equatable, Sendable { case top, middle, bottom }
    public enum Resource: Equatable, Sendable {
        public enum Origin: Equatable, Sendable { case supplied, archiveEntry(String) }
        public enum UnavailableReason: Equatable, Sendable {
            case notProvided, externalReference, invalidReference, missingArchiveEntry, nonFileEntry
            case rejectedByImportPolicy, unreadableEntry
        }
        case available(Data, origin: Origin)
        case unavailable(UnavailableReason)
    }
    public let sourceURI: String?
    public let mediaType: String?
    public let widthTenths: Double?
    public let heightTenths: Double?
    public let horizontalAlignment: ScoreHorizontalAlignment?
    public let verticalAlignment: VerticalAlignment?
    public let declaredFields: Set<Field>
    public let unsupportedFields: Set<Field>
    public let resource: Resource

    public init(sourceURI: String?, mediaType: String?, widthTenths: Double?, heightTenths: Double?,
                horizontalAlignment: ScoreHorizontalAlignment?, verticalAlignment: VerticalAlignment?,
                declaredFields: Set<Field>, unsupportedFields: Set<Field>, resource: Resource) {
        self.sourceURI = sourceURI; self.mediaType = mediaType
        self.widthTenths = widthTenths; self.heightTenths = heightTenths
        self.horizontalAlignment = horizontalAlignment; self.verticalAlignment = verticalAlignment
        self.declaredFields = declaredFields; self.unsupportedFields = unsupportedFields; self.resource = resource
    }
}
