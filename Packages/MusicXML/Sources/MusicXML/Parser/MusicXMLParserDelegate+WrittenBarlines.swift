import Foundation

extension MusicXMLParserDelegate {
    func endWrittenBarlineElement(_ name: String) {
        guard state.writtenElementStack.last?.name == name,
              let element = state.writtenElementStack.popLast() else { return }
        if let parent = state.writtenElementStack.indices.last {
            state.writtenElementStack[parent].children.append(element)
            return
        }

        let sourceMeasureID = MusicXMLMeasureID(
            partID: state.currentPartID, sourceMeasureIndex: state.currentMeasureIndex,
            sourceNumberToken: state.currentMeasureNumberToken)
        let tick: Int
        switch MusicXMLLexical.xmlToken(element.attributes["location"]) {
        case "left":
            tick = state.currentMeasureStartTick
        case "middle":
            tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        default:
            // The right boundary follows the longest voice, not the last
            // cursor after a backup and a shorter voice.
            tick = state.partMeasureMaxTick[state.currentPartID] ?? state.currentMeasureStartTick
        }
        let editorial = state.editorial.editorial(for: "barline")
        state.writtenBarlines.append(.init(
            measureOccurrenceID: .init(sourceMeasureID: sourceMeasureID,
                                       occurrenceIndex: max(0, state.currentMeasureIndex - 1)),
            sourceOrdinal: state.currentBarlineSourceOrdinal, tick: tick, element: element, editorial: editorial,
            sourceReference: state.writtenElementRootSourceReference))
        state.currentBarlineSourceOrdinal += 1

        // Playback directives are derived from the same written children,
        // without consuming their print attributes or display text.
        guard editorial?.isReference != true else { return }
        for child in element.children {
            let attributes = child.attributes
            switch child.name {
            case "repeat":
                guard let raw = MusicXMLLexical.xmlToken(attributes["direction"]),
                      let direction = MusicXMLRepeatDirection(rawValue: raw) else { continue }
                state.repeatDirectives.append(.init(
                    partID: state.currentPartID, measureNumber: state.currentMeasureNumber,
                    direction: direction, times: MusicXMLLexical.xmlToken(attributes["times"]).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil },
                    afterJump: MusicXMLLexical.yesNo(attributes["after-jump"])))
            case "ending":
                guard let number = MusicXMLLexical.xmlToken(attributes["number"]),
                      let raw = MusicXMLLexical.xmlToken(attributes["type"]),
                      let type = MusicXMLEndingType(rawValue: raw) else { continue }
                state.endingDirectives.append(.init(
                    partID: state.currentPartID, measureNumber: state.currentMeasureNumber,
                    number: number, type: type))
            default:
                break
            }
        }
    }
}
