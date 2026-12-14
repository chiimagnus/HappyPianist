import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func image(_ value: MusicXMLImage) -> ScoreWrittenImage {
        func field(_ value: MusicXMLImage.Field) -> ScoreWrittenImage.Field {
            switch value {
            case .source: .source; case .mediaType: .mediaType; case .width: .width; case .height: .height
            case .horizontalAlignment: .horizontalAlignment; case .verticalAlignment: .verticalAlignment
            }
        }
        let resource: ScoreWrittenImage.Resource
        switch value.resource {
        case let .available(data, origin):
            let mapped: ScoreWrittenImage.Resource.Origin = switch origin {
            case .supplied: .supplied
            case let .archiveEntry(path): .archiveEntry(path)
            }
            resource = .available(data, origin: mapped)
        case let .unavailable(reason):
            let mapped: ScoreWrittenImage.Resource.UnavailableReason = switch reason {
            case .notProvided: .notProvided; case .externalReference: .externalReference
            case .invalidReference: .invalidReference; case .missingArchiveEntry: .missingArchiveEntry
            case .nonFileEntry: .nonFileEntry; case .rejectedByImportPolicy: .rejectedByImportPolicy
            case .unreadableEntry: .unreadableEntry
            }
            resource = .unavailable(mapped)
        case nil: resource = .unavailable(.notProvided)
        }
        let horizontal: ScoreHorizontalAlignment? = value.horizontalAlignment.map {
            switch $0 { case .left: .left; case .center: .center; case .right: .right }
        }
        let vertical: ScoreWrittenImage.VerticalAlignment? = value.verticalAlignment.map {
            switch $0 { case .top: .top; case .middle: .middle; case .bottom: .bottom }
        }
        return .init(sourceURI: value.sourceURI, mediaType: value.mediaType, widthTenths: value.width,
            heightTenths: value.height, horizontalAlignment: horizontal, verticalAlignment: vertical,
            declaredFields: Set(value.declaredFields.map(field)), unsupportedFields: Set(value.unsupportedFields.map(field)),
            resource: resource)
    }
}
