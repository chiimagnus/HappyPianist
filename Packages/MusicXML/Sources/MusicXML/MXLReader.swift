import Foundation

import ZIPFoundation

public enum MXLReaderError: Error, Equatable {
    case invalidArchive
    case rejectedBySafetyPolicy(MusicXMLImportSafetyRejection)
    case missingContainerXML
    case missingRootfileFullPath
    case missingScoreXML(path: String)
    case invalidContainerXML
}

extension MXLReaderError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidArchive:
            "无效的 .mxl 压缩包（可能已损坏或无法读取）"
        case .rejectedBySafetyPolicy:
            "这份 .mxl 文件不符合安全导入限制。"
        case .missingContainerXML:
            "无效的 .mxl：缺少 META-INF/container.xml"
        case .missingRootfileFullPath:
            "无效的 .mxl：container.xml 缺少 rootfile full-path"
        case let .missingScoreXML(path):
            "无效的 .mxl：未找到谱面文件（\(path)）"
        case .invalidContainerXML:
            "无效的 .mxl：container.xml 不是有效的 XML"
        }
    }
}

public struct MXLReader {
    private let safetyValidator: MusicXMLImportSafetyValidator

    public init(safetyPolicy: MusicXMLImportSafetyPolicy = .init()) {
        safetyValidator = MusicXMLImportSafetyValidator(policy: safetyPolicy)
    }

    public struct Content: Equatable, Sendable {
        public let containerData: Data
        public let scoreXMLData: Data
        public let rootfilePath: String
    }

    public func readScoreXMLData(from mxlFileURL: URL) throws -> Data {
        try read(from: mxlFileURL).scoreXMLData
    }

    /// Container identity and score bytes come from one bounded file read.
    public func read(from mxlFileURL: URL) throws -> Content {
        let containerData: Data
        do {
            containerData = try safetyValidator.readRegularFile(at: mxlFileURL)
        } catch let rejection as MusicXMLImportSafetyRejection {
            throw MXLReaderError.rejectedBySafetyPolicy(rejection)
        }
        let archive = try validatedArchive(containerData)

        let containerPath = "META-INF/container.xml"
        guard let containerEntry = archive[containerPath] else {
            throw MXLReaderError.missingContainerXML
        }

        let manifestData = try extractSafely(entry: containerEntry, from: archive)
        let rootfileFullPath = try parseRootfileFullPath(fromContainerXML: manifestData)

        let normalizedRootfilePath: String
        do {
            normalizedRootfilePath = try safetyValidator.normalizedArchivePath(rootfileFullPath)
        } catch let rejection as MusicXMLImportSafetyRejection {
            throw MXLReaderError.rejectedBySafetyPolicy(rejection)
        }
        guard let scoreEntry = archive[normalizedRootfilePath] else {
            throw MXLReaderError.missingScoreXML(path: rootfileFullPath)
        }

        return Content(containerData: containerData,
            scoreXMLData: try extractSafely(entry: scoreEntry, from: archive),
            rootfilePath: normalizedRootfilePath)
    }


    /// Resolves only explicitly supplied bytes or entries in the already-read MXL.
    /// Dictionary keys are the source URI after XML whitespace collapse.
    func imageResources(for references: Set<String>, containerData: Data?, rootfilePath: String?,
                        supplied: [String: Data]) throws -> [String: MusicXMLImageResource] {
        let needsArchive = references.contains { supplied[$0] == nil }
        let archive = needsArchive ? try containerData.map(validatedArchive) : nil
        var result: [String: MusicXMLImageResource] = [:]
        var entries: [String: MusicXMLImageResource] = [:]
        var consumed: Int64 = 0
        for reference in references.sorted() {
            try Task.checkCancellation()
            if let data = supplied[reference] {
                let size = Int64(data.count)
                guard size <= safetyValidator.policy.maximumEntryUncompressedBytes,
                      size <= safetyValidator.policy.maximumTotalUncompressedBytes - consumed else {
                    result[reference] = .unavailable(.rejectedByImportPolicy)
                    continue
                }
                consumed += size
                result[reference] = .available(data, origin: .supplied)
                continue
            }
            guard let components = URLComponents(string: reference) else {
                result[reference] = .unavailable(.invalidReference); continue
            }
            guard components.scheme == nil, components.host == nil else {
                result[reference] = .unavailable(.externalReference); continue
            }
            guard let archive, let rootfilePath else {
                result[reference] = .unavailable(.notProvided); continue
            }
            guard components.query == nil, components.fragment == nil,
                  !components.path.hasPrefix("/"), !components.path.isEmpty else {
                result[reference] = .unavailable(.invalidReference); continue
            }
            var path = rootfilePath.split(separator: "/").dropLast().map(String.init)
            var safe = true
            for part in components.path.replacing("\\", with: "/").split(separator: "/", omittingEmptySubsequences: false) {
                if part == "." { continue }
                if part == ".." {
                    if path.isEmpty { safe = false; break }
                    path.removeLast()
                } else if part.isEmpty {
                    safe = false; break
                } else { path.append(String(part)) }
            }
            guard safe, let normalized = try? safetyValidator.normalizedArchivePath(path.joined(separator: "/")) else {
                result[reference] = .unavailable(.invalidReference); continue
            }
            if let cached = entries[normalized] {
                result[reference] = cached; continue
            }
            let resource: MusicXMLImageResource
            if let entry = archive[normalized] {
                if entry.type != .file {
                    resource = .unavailable(.nonFileEntry)
                } else {
                    do {
                        let data = try extractSafely(entry: entry, from: archive)
                        if Int64(data.count) <= safetyValidator.policy.maximumTotalUncompressedBytes - consumed {
                            consumed += Int64(data.count)
                            resource = .available(data, origin: .archiveEntry(normalized))
                        } else { resource = .unavailable(.rejectedByImportPolicy) }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch let error as MXLReaderError {
                        if case .rejectedBySafetyPolicy = error { resource = .unavailable(.rejectedByImportPolicy) }
                        else { resource = .unavailable(.unreadableEntry) }
                    } catch { resource = .unavailable(.unreadableEntry) }
                }
            } else { resource = .unavailable(.missingArchiveEntry) }
            entries[normalized] = resource
            result[reference] = resource
        }
        return result
    }

    private func validatedArchive(_ data: Data) throws -> Archive {
        let archive: Archive
        do { archive = try Archive(data: data, accessMode: .read) }
        catch { throw MXLReaderError.invalidArchive }
        do { try safetyValidator.validateArchive(archive) }
        catch let rejection as MusicXMLImportSafetyRejection {
            throw MXLReaderError.rejectedBySafetyPolicy(rejection)
        }
        return archive
    }

    private func extractSafely(entry: Entry, from archive: Archive) throws -> Data {
        do {
            try safetyValidator.validateExtractableEntry(entry)
        } catch let rejection as MusicXMLImportSafetyRejection {
            throw MXLReaderError.rejectedBySafetyPolicy(rejection)
        }
        var data = Data()
        do {
            _ = try archive.extract(entry) { chunk in
                try Task.checkCancellation()
                guard Int64(chunk.count) <= safetyValidator.policy.maximumEntryUncompressedBytes - Int64(data.count) else {
                    throw MusicXMLImportSafetyRejection.archiveEntryIsTooLarge
                }
                data.append(chunk)
            }
        } catch let rejection as MusicXMLImportSafetyRejection {
            throw MXLReaderError.rejectedBySafetyPolicy(rejection)
        }
        return data
    }

    private func parseRootfileFullPath(fromContainerXML data: Data) throws -> String {
        let delegate = MXLContainerXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = true
        guard parser.parse() else {
            throw MXLReaderError.invalidContainerXML
        }
        guard let rootfileFullPath = delegate.rootfileFullPath, !rootfileFullPath.isEmpty else {
            throw MXLReaderError.missingRootfileFullPath
        }
        return rootfileFullPath
    }
}

private final class MXLContainerXMLParserDelegate: NSObject, XMLParserDelegate {
    private(set) var rootfileFullPath: String?

    public func parser(
        _: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        guard rootfileFullPath == nil else { return }

        if elementName == "rootfile" || qName?.hasSuffix(":rootfile") == true {
            if let fullPath = attributeDict["full-path"] {
                rootfileFullPath = fullPath
            }
        }
    }
}
