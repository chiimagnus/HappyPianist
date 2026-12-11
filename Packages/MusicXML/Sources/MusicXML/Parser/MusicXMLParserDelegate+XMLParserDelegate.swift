import Foundation


extension MusicXMLParserDelegate: XMLParserDelegate {
    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard abortIfCancelled(parser) == false else { return }
        state.elementPath.append(elementName)
        state.currentElement = elementName
        state.elementText = ""
        handleStartElement(elementName, attributes: attributeDict)
        if state.isInBarline {
            state.writtenElementStack.append(.init(name: elementName, attributes: attributeDict))
        } else {
            beginWrittenDirectionElement(elementName, attributes: attributeDict)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard abortIfCancelled(parser) == false else { return }
        state.elementText += string
        if let index = state.writtenElementStack.indices.last {
            state.writtenElementStack[index].text += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let text = String(data: data, encoding: .utf8) {
            self.parser(parser, foundCharacters: text)
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI _: String?, qualifiedName _: String?) {
        guard abortIfCancelled(parser) == false else { return }
        let text = state.elementText.trimmingCharacters(in: .whitespacesAndNewlines)
        defer {
            state.elementPath.removeLast()
            state.currentElement = ""
            state.elementText = ""
        }
        if state.isInBarline {
            endWrittenBarlineElement(elementName)
        } else {
            endWrittenDirectionElement(elementName)
        }
        handleEndElement(elementName, text: text)
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        guard abortIfCancelled(parser) == false else { return }
        state.tempoEvents = finalizeTempoEvents()
        finalizeWrittenPedalControllers()
    }
}
