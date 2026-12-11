import Foundation
import MusicCore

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
        // A measure-style is an ordered source tree, not a direction or a
        // note. Its nested slash-type/dot/voice tokens must not affect rhythm.
        if state.writtenElementStack.first?.name == "measure-style"
            || (elementName == "measure-style" && state.elementPath.dropLast().last == "attributes") {
            state.writtenElementStack.append(.init(name: elementName, attributes: attributeDict))
            return
        }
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
        if state.writtenElementStack.first?.name == "measure-style" {
            guard var element = state.writtenElementStack.popLast() else { return }
            element.text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let index = state.writtenElementStack.indices.last {
                state.writtenElementStack[index].children.append(element)
            } else {
                let measure = ScoreSourceMeasureID(partID: state.currentPartID,
                    sourceMeasureIndex: state.currentMeasureIndex,
                    sourceNumberToken: state.currentMeasureNumberToken)
                let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
                state.writtenMeasureStyles.append(.init(sourceMeasureID: measure,
                    sourceOrdinal: state.currentMeasureStyleSourceOrdinal,
                    offsetTicks: tick - state.currentMeasureStartTick,
                    declaredStaffCount: state.partStaves[state.currentPartID], element: element))
                state.currentMeasureStyleSourceOrdinal += 1
            }
            return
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
