import Foundation
import RecitalAssets

struct MacRecitalModel: Identifiable, Sendable {
    let configurationURL: URL
    let title: String
    let physicalIdentity: String
    let supportsSkeleton: Bool

    var id: URL { configurationURL }

    @concurrent
    static func bundled() async throws -> [Self] {
        guard let primary = RecitalStageResources.bundledConfigurationURL else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        let folder = primary.deletingLastPathComponent().appending(path: "Alternates", directoryHint: .isDirectory)
        let directories: [URL]
        do {
            directories = try FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        } catch let error as NSError
                where error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileReadNoSuchFile.rawValue {
            directories = []
        }
        let alternateConfigurations = try directories.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { directory in
            let attributes = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard attributes.isDirectory == true, attributes.isSymbolicLink != true else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            return directory.appending(path: "configuration.json", directoryHint: .notDirectory)
        }
        return try ([primary] + alternateConfigurations).map { url in
            try Task.checkCancellation()
            let (configuration, _) = try RecitalStageResources.configuration(at: url, allowResearchMotions: false)
            let performer = configuration.performer
            return .init(configurationURL: url, title: performer.title, physicalIdentity: configuration.physicalIdentity,
                         supportsSkeleton: performer.binding == .verifiedNativeBinding && performer.jointCount > 1)
        }
    }
}
