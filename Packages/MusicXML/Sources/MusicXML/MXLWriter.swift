import Foundation
import ZIPFoundation

public enum MXLWriterError: Error, Equatable, Sendable {
    case sourceIsAlreadyPackaged
    case invalidSource
    case invalidRootfilePath
    case invalidResourcePath(String)
    case missingResource(String)
    case conflictingResources(String)
    case unsupportedResource(String)
    case rejectedBySafetyPolicy(MusicXMLImportSafetyRejection)
    case encodingFailed
}

public struct MXLWriter: Sendable {
    private static let mimeName = "mimetype"
    private static let manifestPath = "META-INF/container.xml"
    private static let mime = Data("application/vnd.recordare.musicxml".utf8)
    private static let archiveDate = Date(timeIntervalSince1970: 315532800)
    private static let maximumEntryPathBytes = Int(UInt16.max) - 28

    private let safetyPolicy: MusicXMLImportSafetyPolicy

    public init(safetyPolicy: MusicXMLImportSafetyPolicy = .init()) {
        self.safetyPolicy = safetyPolicy
    }

    public func encode(_ source: MusicXMLSource, rootfilePath: String = "score.musicxml") throws -> Data {
        let validator = MusicXMLImportSafetyValidator(policy: safetyPolicy)
        do {
            return try encode(source, rootfilePath: rootfilePath, validator: validator)
        } catch is CancellationError {
            throw CancellationError()
        } catch let rejection as MusicXMLImportSafetyRejection {
            throw MXLWriterError.rejectedBySafetyPolicy(rejection)
        } catch let error as MXLWriterError {
            throw error
        } catch {
            throw MXLWriterError.encodingFailed
        }
    }

    private func encode(_ source: MusicXMLSource, rootfilePath: String, validator: MusicXMLImportSafetyValidator) throws -> Data {
        try Task.checkCancellation()
        guard source.container == .xml else { throw MXLWriterError.sourceIsAlreadyPackaged }
        guard source.wasParsedBySDK else { throw MXLWriterError.invalidSource }
        try validator.validateData(source.scoreXMLData)
        let reserved = [Self.mimeName, Self.manifestPath]
        guard Self.isFilePath(rootfilePath),
              MusicXMLLexical.xmlToken(rootfilePath) == rootfilePath,
              (try? validator.normalizedArchivePath(rootfilePath)) == rootfilePath,
              rootfilePath.unicodeScalars.allSatisfy({ $0.value != 0xfffe && $0.value != 0xffff }),
              !Self.shadowsFile(rootfilePath, among: reserved),
              !reserved.contains(rootfilePath) else {
            throw MXLWriterError.invalidRootfilePath
        }

        let references = try referencedImages(in: source)
        let files = try resourceFiles(in: source, references: references, rootfilePath: rootfilePath, validator: validator)
        let entries = [(Self.mimeName, Self.mime), (Self.manifestPath, Self.manifest(rootfile: rootfilePath)),
                       (rootfilePath, source.scoreXMLData)] + files.sorted { $0.key < $1.key }
        guard entries.count <= safetyPolicy.maximumArchiveEntryCount else {
            throw MusicXMLImportSafetyRejection.archiveHasTooManyEntries
        }
        var remaining = safetyPolicy.maximumTotalUncompressedBytes
        for (_, data) in entries {
            let size = Int64(data.count)
            guard size <= safetyPolicy.maximumEntryUncompressedBytes else {
                throw MusicXMLImportSafetyRejection.archiveEntryIsTooLarge
            }
            guard size <= remaining else { throw MusicXMLImportSafetyRejection.archiveTotalIsTooLarge }
            remaining -= size
        }

        var stored = Set([Self.mimeName])
        var archive = try Self.archive(entries, storing: stored)
        for entry in archive {
            try Task.checkCancellation()
            do {
                try validator.validateExtractableEntry(entry)
            } catch MusicXMLImportSafetyRejection.archiveCompressionRatioIsTooHigh {
                stored.insert(entry.path)
            }
        }
        if stored.count > 1 { archive = try Self.archive(entries, storing: stored) }
        try Task.checkCancellation()
        try validator.validateArchive(archive)
        guard let bytes = archive.data else { throw MXLWriterError.encodingFailed }
        try validator.validateData(bytes)
        return bytes
    }

    private func referencedImages(in source: MusicXMLSource) throws -> Set<String> {
        let references = Set(source.imageResources.keys)
        let scan = AssetBoundary(supportedImages: references)
        let parser = XMLParser(data: source.scoreXMLData)
        parser.shouldResolveExternalEntities = false
        parser.delegate = scan
        let valid = parser.parse()
        try Task.checkCancellation()
        if let role = scan.unsupportedRole { throw MXLWriterError.unsupportedResource(role) }
        guard valid else { throw MXLWriterError.invalidSource }
        return references
    }

    private func resourceFiles(in source: MusicXMLSource, references: Set<String>, rootfilePath: String,
                               validator: MusicXMLImportSafetyValidator) throws -> [String: Data] {
        var assets: [String: Data] = [:]
        let reserved = [Self.mimeName, Self.manifestPath, rootfilePath]
        for uri in references.sorted() {
            try Task.checkCancellation()
            guard let components = URLComponents(string: uri),
                  uri.removingPercentEncoding == components.path,
                  let path = try? validator.archivePath(forRelativeReference: components, from: rootfilePath),
                  Self.isFilePath(path), !reserved.contains(path),
                  !Self.shadowsFile(path, among: reserved), !Self.shadowsFile(path, among: assets.keys) else {
                throw MXLWriterError.invalidResourcePath(uri)
            }
            guard case let .available(bytes, .supplied)? = source.imageResources[uri], !bytes.isEmpty else {
                throw MXLWriterError.missingResource(uri)
            }
            if let previous = assets[path], previous != bytes {
                throw MXLWriterError.conflictingResources(path)
            }
            assets[path] = bytes
        }
        return assets
    }

    private static func isFilePath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasSuffix("/") && path.utf8.count <= maximumEntryPathBytes
    }

    private static func shadowsFile(_ path: String, among paths: some Sequence<String>) -> Bool {
        paths.contains { path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }
    }

    private static func manifest(rootfile: String) -> Data {
        let escaped = rootfile.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        return Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <container><rootfiles><rootfile full-path="\(escaped)" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>
            """.utf8)
    }

    private static func archive(_ entries: [(String, Data)], storing stored: Set<String>) throws -> Archive {
        let archive = try Archive(data: Data(), accessMode: .create)
        for (name, bytes) in entries {
            try Task.checkCancellation()
            try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(bytes.count),
                modificationDate: archiveDate, compressionMethod: stored.contains(name) ? .none : .deflate) { position, count in
                try Task.checkCancellation()
                let offset = bytes.startIndex + Int(position)
                return bytes.subdata(in: offset..<(offset + count))
            }
        }
        return archive
    }
}

private final class AssetBoundary: NSObject, XMLParserDelegate {
    private let supportedImages: Set<String>
    private(set) var unsupportedRole: String?

    init(supportedImages: Set<String>) { self.supportedImages = supportedImages }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        guard !Task.isCancelled else { parser.abortParsing(); return }
        let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
        if name == "credit-image" || name == "part-link"
            || (name == "image" && MusicXMLLexical.xmlToken(attributes["source"]).map(supportedImages.contains) != true) {
            unsupportedRole = name
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if Task.isCancelled { parser.abortParsing() }
    }
}
