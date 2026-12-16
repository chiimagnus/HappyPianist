import Foundation

extension MusicXMLParserDelegate: XMLParserDelegate {
    private static let writtenAttributeNames: Set<String> = [
        "staves", "instruments", "staff-details", "part-symbol", "measure-style", "transpose"
    ]

    private static let writtenPartNames: Set<String> = [
        "part-name", "part-name-display", "part-abbreviation", "part-abbreviation-display"
    ]
    private static let writtenLayoutRoots = writtenAttributeNames.union(writtenPartNames).union(["defaults", "print", "lyric", "part-group", "unpitched"])

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI _: String?,
        qualifiedName _: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        // Keep this event's source snapshot only while its synchronous handlers consume it.
        defer { state.currentSourceReference = nil }
        guard abortIfCancelled(parser) == false else { return }
        state.elementPath.append(elementName)
        state.currentElement = elementName
        state.elementText = ""
        let measure = state.elementPath.contains("measure")
            ? MusicXMLMeasureID(partID: state.currentPartID,
                sourceMeasureIndex: state.currentMeasureIndex,
                sourceNumberToken: state.currentMeasureNumberToken) : nil
        state.editorial.begin(path: state.elementPath, attributes: attributeDict, measure: measure,
            offset: measure.map { _ in
                (state.partTick[state.currentPartID] ?? state.currentMeasureStartTick) - state.currentMeasureStartTick
            })
        // The raw attribute subtree has its own element scope. Its nested
        // pitch, voice and slash tokens must not mutate note or direction state.
        let parent = state.elementPath.dropLast().last
        if beginWrittenNotePoint(elementName, attributes: attributeDict) { return }
        if beginWrittenHarmonicNotation(elementName, attributes: attributeDict) { return }
        if state.writtenElementStack.first.map({ Self.writtenLayoutRoots.contains($0.name) }) == true
            || (Self.writtenAttributeNames.contains(elementName) && parent == "attributes")
            || (elementName == "print" && parent == "measure")
            || (["lyric", "unpitched"].contains(elementName) && parent == "note" && state.isInNote)
            || (elementName == "defaults" && state.elementPath.count == 2)
            || (elementName == "part-group" && parent == "part-list")
            || (Self.writtenPartNames.contains(elementName) && parent == "score-part"
                && state.currentScorePartMetadata != nil) {
            if state.writtenElementStack.isEmpty { state.writtenElementRootSourceReference = state.currentSourceReference }
            state.writtenElementStack.append(.init(name: elementName, attributes: attributeDict))
            return
        }
        handleStartElement(elementName, attributes: attributeDict)
        if state.isInBarline {
            if state.writtenElementStack.isEmpty { state.writtenElementRootSourceReference = state.currentSourceReference }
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
        defer { state.currentSourceReference = nil }
        guard abortIfCancelled(parser) == false else { return }
        // Legacy performance and metadata consumers keep their existing policy.
        // Written consumers decode the original state.elementText by its declared XML type.
        let text = state.elementText.trimmingCharacters(in: .whitespacesAndNewlines)
        state.editorial.readLeaf(path: state.elementPath, text: state.elementText)
        defer {
            state.editorial.end(path: state.elementPath)
            state.elementPath.removeLast()
            state.currentElement = ""
            state.elementText = ""
        }
        if endWrittenNotePoint(elementName) { return }
        if endWrittenHarmonicNotation(elementName) { return }
        if state.writtenElementStack.first.map({ Self.writtenLayoutRoots.contains($0.name) }) == true {
            // Retain the source tree. Each typed consumer applies its declared XSD whitespace rule.
            guard let element = state.writtenElementStack.popLast() else { return }
            if let index = state.writtenElementStack.indices.last {
                state.writtenElementStack[index].children.append(element)
            } else if element.name == "unpitched" {
                state.noteUnpitched = .init(element: element, sourceReference: state.writtenElementRootSourceReference)
            } else if element.name == "lyric" {
                state.noteLyrics.append(.init(attributes: element.attributes,
                    components: element.children.map {
                        .init(element: $0.name, text: $0.text, attributes: $0.attributes)
                    }, ordinal: state.noteLyrics.count, timeOnlyPasses: parseTimeOnlyPasses(attributes: element.attributes),
                    editorial: state.editorial.editorial(for: "lyric")))
            } else if element.name == "part-group" {
                state.partGroupDeclarations.append(.init(sourceOrdinal: state.partGroupDeclarations.count,
                    partListIndex: state.partMetadataOrder.count, element: element,
                    sourceReference: state.writtenElementRootSourceReference))
            } else if element.name == "defaults" {
                state.writtenDefaults = element
            } else if element.name == "transpose" {
                let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
                if let event = MusicXMLTransposeEvent(element: element, tick: tick, owner: currentMeasureOccurrenceID,
                        sourceReference: state.writtenElementRootSourceReference) {
                    state.transposeEvents.append(event)
                }
            } else if Self.writtenPartNames.contains(element.name) {
                state.currentScorePartMetadata?.writtenNames.append(element)
            } else {
                let measure = MusicXMLMeasureID(partID: state.currentPartID,
                    sourceMeasureIndex: state.currentMeasureIndex,
                    sourceNumberToken: state.currentMeasureNumberToken)
                let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
                if element.name == "staves", let count = MusicXMLLexical.xmlToken(element.text).flatMap(Int.init), count >= 0,
                   state.editorial.editorial(for: "attributes")?.isReference != true {
                    state.partStaves[state.currentPartID] = count
                }
                state.writtenAttributes.append(.init(sourceMeasureID: measure,
                    sourceOrdinal: state.currentWrittenAttributeOrdinal,
                    offsetTicks: tick - state.currentMeasureStartTick,
                    declaredStaffCount: state.partStaves[state.currentPartID], element: element,
                    sourceReference: state.writtenElementRootSourceReference))
                state.currentWrittenAttributeOrdinal += 1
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
        finalizeHarmonicNoteAssociations()
        finalizeWrittenPedalControllers()
        excludeEditorialReferenceDirections()
        state.tempoEvents = finalizeTempoEvents()
    }
}
