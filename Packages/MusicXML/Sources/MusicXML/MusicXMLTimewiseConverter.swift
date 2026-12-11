import Foundation


public enum MusicXMLTimewiseConverterError: Error, Equatable {
    case invalidXML
    case unsupportedRootElement
}

public struct MusicXMLTimewiseConverter {
    public func convertToPartwiseIfNeeded(data: Data) throws -> Data {
        let root = detectRootElementName(in: data)
        switch root {
        case "score-partwise":
            return data
        case "score-timewise":
            return try convertTimewiseToPartwise(data: data)
        case nil:
            throw MusicXMLTimewiseConverterError.invalidXML
        default:
            throw MusicXMLTimewiseConverterError.unsupportedRootElement
        }
    }

    private func detectRootElementName(in data: Data) -> String? {
        let delegate = MusicXMLRootParsingDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        _ = parser.parse()
        return delegate.name
    }

    private func convertTimewiseToPartwise(data: Data) throws -> Data {
        let delegate = MusicXMLTimewiseParsingDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw MusicXMLTimewiseConverterError.invalidXML
        }

        let scoreVersionAttribute = delegate.scoreVersion.map { " version=\"\($0)\"" } ?? ""
        var output = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise\(scoreVersionAttribute)>
        """

        output += delegate.headerXML

        for partID in delegate.orderedPartIDs {
            output += "<part id=\"\(escapeAttribute(partID))\">"
            for measure in delegate.measures {
                guard let measureXML = measure.partIDToInnerXML[partID] else { continue }
                let attributes = measure.attributes.sorted { $0.key < $1.key }.map {
                    " \($0.key)=\"\(escapeAttribute($0.value))\""
                }.joined()
                output += "<measure\(attributes)>\(measureXML)</measure>"
            }
            output += "</part>"
        }

        output += "</score-partwise>"
        return Data(output.utf8)
    }

    private func escapeAttribute(_ value: String) -> String {
        value
            .replacing("&", with: "&amp;")
            .replacing("\"", with: "&quot;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
    }
}

private final class MusicXMLRootParsingDelegate: NSObject, XMLParserDelegate {
    var name: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes _: [String: String]
    ) {
        name = elementName
        parser.abortParsing()
    }
}

private struct TimewiseMeasure {
    let attributes: [String: String]
    var partIDToInnerXML: [String: String]
}

private final class MusicXMLTimewiseParsingDelegate: NSObject, XMLParserDelegate {
    private(set) var scoreVersion: String?
    private(set) var headerXML = ""
    private(set) var measures: [TimewiseMeasure] = []
    private(set) var orderedPartIDs: [String] = []

    private var depth = 0
    private var isInsideMeasure = false
    private var currentMeasureNumberToken: String?
    private var currentPartID: String?

    private var capturingHeaderDepth: Int?
    private var headerBuilder = XMLStringBuilder()

    private var capturingPartInnerXMLDepth: Int?
    private var partInnerBuilder = XMLStringBuilder()

    private func matches(_ elementName: String, qName: String?, localName: String) -> Bool {
        if elementName == localName { return true }
        if elementName.hasSuffix(":\(localName)") { return true }
        return qName?.hasSuffix(":\(localName)") == true
    }

    private func localName(from elementName: String) -> String {
        if let last = elementName.split(separator: ":").last {
            return String(last)
        }
        return elementName
    }

    public func parser(
        _: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        depth += 1
        if scoreVersion == nil, matches(elementName, qName: qName, localName: "score-timewise") {
            scoreVersion = attributeDict["version"]
        }

        if capturingHeaderDepth != nil {
            capturingHeaderDepth! += 1
            let name = localName(from: elementName)
            if name == "score-part",
               let partID = attributeDict["id"],
               partID.isEmpty == false,
               orderedPartIDs.contains(partID) == false
            {
                orderedPartIDs.append(partID)
            }
            headerBuilder.startElement(name, attributes: attributeDict)
            return
        }

        if depth == 2, localName(from: elementName) != "measure" {
            capturingHeaderDepth = 1
            headerBuilder.startElement(localName(from: elementName), attributes: attributeDict)
            return
        }

        if matches(elementName, qName: qName, localName: "measure") {
            isInsideMeasure = true
            currentMeasureNumberToken = attributeDict["number"] ?? "\(measures.count + 1)"
            var attributes = attributeDict
            attributes["number"] = currentMeasureNumberToken ?? "\(measures.count)"
            measures.append(TimewiseMeasure(attributes: attributes, partIDToInnerXML: [:]))
            return
        }

        if isInsideMeasure, let currentMeasureNumberToken, matches(elementName, qName: qName, localName: "part") {
            _ = currentMeasureNumberToken
            currentPartID = attributeDict["id"] ?? ""
            if let currentPartID, !currentPartID.isEmpty, !orderedPartIDs.contains(currentPartID) {
                orderedPartIDs.append(currentPartID)
            }
            capturingPartInnerXMLDepth = 0
            partInnerBuilder = XMLStringBuilder()
            return
        }

        if capturingPartInnerXMLDepth != nil {
            capturingPartInnerXMLDepth! += 1
            partInnerBuilder.startElement(localName(from: elementName), attributes: attributeDict)
        }
    }

    public func parser(_: XMLParser, foundCharacters string: String) {
        if capturingHeaderDepth != nil {
            headerBuilder.characters(string)
            return
        }
        if capturingPartInnerXMLDepth != nil {
            partInnerBuilder.characters(string)
        }
    }

    public func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let text = String(data: data, encoding: .utf8) {
            self.parser(parser, foundCharacters: text)
        }
    }

    public func parser(
        _: XMLParser,
        didEndElement elementName: String,
        namespaceURI _: String?,
        qualifiedName qName: String?
    ) {
        defer { depth -= 1 }
        if matches(elementName, qName: qName, localName: "measure") {
            isInsideMeasure = false
            currentMeasureNumberToken = nil
        }

        if capturingHeaderDepth != nil {
            headerBuilder.endElement(localName(from: elementName))
            capturingHeaderDepth! -= 1
            if capturingHeaderDepth == 0 {
                headerXML += headerBuilder.finish()
                capturingHeaderDepth = nil
            }
            return
        }

        if capturingPartInnerXMLDepth != nil {
            if capturingPartInnerXMLDepth! > 0 {
                partInnerBuilder.endElement(localName(from: elementName))
                capturingPartInnerXMLDepth! -= 1
                return
            }

            let innerXML = partInnerBuilder.finish()
            if let currentPartID, let measureIndex = measures.indices.last {
                measures[measureIndex].partIDToInnerXML[currentPartID] = innerXML
            }
            currentPartID = nil
            capturingPartInnerXMLDepth = nil
            return
        }
    }
}

private struct XMLStringBuilder {
    private var output = ""

    mutating func startElement(_ name: String, attributes: [String: String]) {
        output += "<\(name)"
        for key in attributes.keys.sorted() {
            guard let value = attributes[key] else { continue }
            output += " \(key)=\"\(escapeAttribute(value))\""
        }
        output += ">"
    }

    mutating func endElement(_ name: String) {
        output += "</\(name)>"
    }

    mutating func characters(_ text: String) {
        output += escapeText(text)
    }

    mutating func finish() -> String {
        let finished = output
        output = ""
        return finished
    }

    private func escapeText(_ text: String) -> String {
        text
            .replacing("&", with: "&amp;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
    }

    private func escapeAttribute(_ value: String) -> String {
        value
            .replacing("&", with: "&amp;")
            .replacing("\"", with: "&quot;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
    }
}
