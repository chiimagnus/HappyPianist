import Foundation

public enum MusicXMLTimewiseConverterError: Error, Equatable, Sendable {
    case invalidXML
    case unsupportedRootElement
}

/// One XMLParser pass. Only timewise's reordered fragments are retained;
/// partwise input is delivered directly to the same typed parser.
enum MusicXMLDocumentReader {
    static func parse(_ data: Data, into semantic: MusicXMLParserDelegate) throws -> MusicXMLSource.Root {
        let reader = Reader(semantic: semantic)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let parsed = parser.parse()
        if semantic.wasCancelled { throw CancellationError() }
        if reader.unsupportedRoot { throw MusicXMLTimewiseConverterError.unsupportedRootElement }
        guard let root = reader.root else { throw MusicXMLTimewiseConverterError.invalidXML }
        guard parsed else {
            if root == .timewise { throw MusicXMLTimewiseConverterError.invalidXML }
            throw MusicXMLParserError.parseFailed(
                line: parser.lineNumber > 0 ? parser.lineNumber : nil,
                column: parser.columnNumber > 0 ? parser.columnNumber : nil,
                reason: parser.parserError.map(MusicXMLImportErrorDetails.safeParserErrorSummary)
                    ?? "XMLParser returned no error details.")
        }
        if root == .timewise { try reader.deliverTimewise(using: parser) }
        if semantic.wasCancelled { throw CancellationError() }
        return root
    }

    private enum Token {
        case start(String, [String:String], [Int])
        case text(String)
        case end(String, [Int])
    }
    private struct Measure {
        let attributes: [String:String]
        let sourcePath: [Int]
        var parts: [String:[Token]] = [:]
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let semantic: MusicXMLParserDelegate
        var root: MusicXMLSource.Root?
        var unsupportedRoot = false
        var originalPath: [Int] = []
        var originalChildCounts: [Int] = []
        var partwisePath: [Int] = []
        var partwiseChildCounts: [Int] = []
        var scoreVersion: String?
        var headers: [Token] = []
        var measures: [Measure] = []
        var orderedPartIDs: [String] = []
        var knownPartIDs: Set<String> = []
        var insideMeasure = false
        var currentMeasureNumber: String?
        var currentPartID: String?
        var headerDepth: Int?
        var header: [Token] = []
        var partDepth: Int?
        var part: [Token] = []

        init(semantic: MusicXMLParserDelegate) { self.semantic = semantic }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String:String]) {
            // Known partwise events are checked by the semantic delegate.
            if root != .partwise, semantic.abortIfCancelled(parser) { return }
            if let last = originalChildCounts.indices.last {
                originalPath.append(originalChildCounts[last])
                originalChildCounts[last] += 1
            }
            originalChildCounts.append(0)
            if originalChildCounts.count == 1 {
                root = MusicXMLSource.Root(rawValue: Self.localName(name))
                guard root != nil else { unsupportedRoot = true; parser.abortParsing(); return }
            }
            if root == .partwise {
                semantic.state.currentSourceReference = .init(originalElementPath: originalPath,
                                                               partwiseElementPath: originalPath)
                semantic.parser(parser, didStartElement: name, namespaceURI: namespaceURI,
                                qualifiedName: qualifiedName, attributes: attributes)
                return
            }
            let local = Self.localName(name)
            if scoreVersion == nil, local == "score-timewise" { scoreVersion = attributes["version"] }
            let token = Token.start(local, attributes, originalPath)
            if headerDepth != nil {
                headerDepth! += 1
                if local == "score-part", let id = attributes["id"], !id.isEmpty { appendPartID(id) }
                header.append(token)
                return
            }
            if originalChildCounts.count == 2, local != "measure" {
                headerDepth = 1
                header.append(token)
                return
            }
            if local == "measure" {
                insideMeasure = true
                currentMeasureNumber = attributes["number"] ?? "\(measures.count + 1)"
                var attributes = attributes
                attributes["number"] = currentMeasureNumber ?? "\(measures.count)"
                measures.append(.init(attributes: attributes, sourcePath: originalPath))
                return
            }
            if insideMeasure, currentMeasureNumber != nil, local == "part" {
                currentPartID = attributes["id"] ?? ""
                if let id = currentPartID, !id.isEmpty { appendPartID(id) }
                partDepth = 0
                part = []
                return
            }
            if partDepth != nil { partDepth! += 1; part.append(token) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if root == .partwise { semantic.parser(parser, foundCharacters: string); return }
            guard !semantic.abortIfCancelled(parser) else { return }
            if headerDepth != nil { header.append(.text(string)) }
            else if partDepth != nil { part.append(.text(string)) }
        }

        func parser(_ parser: XMLParser, foundCDATA data: Data) {
            if let text = String(data: data, encoding: .utf8) { self.parser(parser, foundCharacters: text) }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                    qualifiedName: String?) {
            if root != .partwise, semantic.abortIfCancelled(parser) { return }
            defer {
                originalChildCounts.removeLast()
                if !originalPath.isEmpty { originalPath.removeLast() }
            }
            if root == .partwise {
                semantic.state.currentSourceReference = .init(originalElementPath: originalPath,
                                                               partwiseElementPath: originalPath)
                semantic.parser(parser, didEndElement: name, namespaceURI: namespaceURI, qualifiedName: qualifiedName)
                return
            }
            let local = Self.localName(name)
            if local == "measure" { insideMeasure = false; currentMeasureNumber = nil }
            if headerDepth != nil {
                header.append(.end(local, originalPath))
                headerDepth! -= 1
                if headerDepth == 0 { headers.append(contentsOf: header); header = []; headerDepth = nil }
                return
            }
            if let depth = partDepth {
                if depth > 0 { part.append(.end(local, originalPath)); partDepth = depth - 1; return }
                if let id = currentPartID, let last = measures.indices.last { measures[last].parts[id] = part }
                part = []; currentPartID = nil; partDepth = nil
            }
        }

        func parserDidEndDocument(_ parser: XMLParser) {
            if root == .partwise { semantic.parserDidEndDocument(parser) }
        }

        func appendPartID(_ id: String) {
            if knownPartIDs.insert(id).inserted { orderedPartIDs.append(id) }
        }

        func deliverTimewise(using parser: XMLParser) throws {
            try start("score-partwise", attributes: scoreVersion.map { ["version": $0] } ?? [:],
                      original: [], parser: parser)
            try deliver(headers, using: parser)
            for id in orderedPartIDs {
                try start("part", attributes: ["id": id], original: nil, parser: parser)
                for measure in measures {
                    guard let tokens = measure.parts[id] else { continue }
                    try start("measure", attributes: measure.attributes, original: measure.sourcePath, parser: parser)
                    try deliver(tokens, using: parser)
                    try end("measure", original: measure.sourcePath, parser: parser)
                }
                try end("part", original: nil, parser: parser)
            }
            try end("score-partwise", original: [], parser: parser)
            semantic.parserDidEndDocument(parser)
        }

        func deliver(_ tokens: [Token], using parser: XMLParser) throws {
            var names: [String] = []
            for token in tokens {
                switch token {
                case let .start(name, attributes, original):
                    names.append(name)
                    try start(name, attributes: attributes, original: original, parser: parser)
                case let .text(text):
                    try checkCancellation(parser)
                    semantic.parser(parser, foundCharacters: text)
                case let .end(name, original):
                    guard names.popLast() == name else { throw malformedFragment() }
                    try end(name, original: original, parser: parser)
                }
            }
            guard names.isEmpty else { throw malformedFragment() }
        }

        func start(_ name: String, attributes: [String:String], original: [Int]?, parser: XMLParser) throws {
            try checkCancellation(parser)
            if let last = partwiseChildCounts.indices.last {
                partwisePath.append(partwiseChildCounts[last])
                partwiseChildCounts[last] += 1
            }
            partwiseChildCounts.append(0)
            semantic.state.currentSourceReference = .init(originalElementPath: original, partwiseElementPath: partwisePath)
            // The former timewise serializer emitted literal attribute whitespace.
            let attributes = attributes.mapValues {
                $0.replacing("\r\n", with: " ").replacing("\r", with: " ")
                    .replacing("\n", with: " ").replacing("\t", with: " ")
            }
            semantic.parser(parser, didStartElement: name, namespaceURI: nil, qualifiedName: nil, attributes: attributes)
        }

        func end(_ name: String, original: [Int]?, parser: XMLParser) throws {
            try checkCancellation(parser)
            semantic.state.currentSourceReference = .init(originalElementPath: original, partwiseElementPath: partwisePath)
            semantic.parser(parser, didEndElement: name, namespaceURI: nil, qualifiedName: nil)
            partwiseChildCounts.removeLast()
            if !partwisePath.isEmpty { partwisePath.removeLast() }
        }

        func checkCancellation(_ parser: XMLParser) throws {
            if semantic.abortIfCancelled(parser) { throw CancellationError() }
        }
        func malformedFragment() -> MusicXMLParserError {
            .parseFailed(line: nil, column: nil, reason: "XMLParser reported a parse error.")
        }
        static func localName(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }
    }
}
