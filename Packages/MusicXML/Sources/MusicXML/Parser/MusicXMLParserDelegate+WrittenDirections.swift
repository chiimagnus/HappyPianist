import Foundation

extension MusicXMLParserDelegate {
    func beginWrittenDirectionElement(_ name: String, attributes: [String: String]) {
        guard state.isInDirection else { return }
        if name == "direction" {
            state.currentWrittenDirectionAttributes = attributes
            state.currentWrittenDirectionOffsetToken = nil
            state.currentWrittenDirectionOffsetAttributes = [:]
            state.currentWrittenDirectionTypeAttributes = [:]
            state.nextWrittenDirectionElementOrdinal = 0
            state.writtenElementStack = []
            state.pendingWrittenDirectionElements = []
            return
        }
        if !state.writtenElementStack.isEmpty {
            state.writtenElementStack.append(.init(name: name, attributes: attributes))
            return
        }
        if name == "offset", state.elementPath.dropLast().last == "direction" {
            state.currentWrittenDirectionOffsetAttributes = attributes
            return
        }
        if name == "direction-type" {
            state.currentWrittenDirectionTypeAttributes = attributes
            return
        }
        guard state.elementPath.dropLast().last == "direction-type" else { return }
        state.nextWrittenDirectionElementOrdinal += 1
        // Wedge and fermata already have their own written fact models.
        guard name != "wedge", name != "fermata" else { return }
        state.writtenElementRootSourceReference = state.currentSourceReference
        state.writtenElementStack.append(.init(name: name, attributes: attributes))
    }

    func endWrittenDirectionElement(_ name: String) {
        guard state.isInDirection else { return }
        if name == "offset", state.elementPath.dropLast().last == "direction" {
            state.currentWrittenDirectionOffsetToken = state.elementText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard state.writtenElementStack.last?.name == name,
              let element = state.writtenElementStack.popLast() else { return }
        if let parent = state.writtenElementStack.indices.last {
            state.writtenElementStack[parent].children.append(element)
        } else {
            state.pendingWrittenDirectionElements.append((
                ordinal: state.nextWrittenDirectionElementOrdinal - 1,
                typeAttributes: state.currentWrittenDirectionTypeAttributes,
                element: element, sourceReference: state.writtenElementRootSourceReference
            ))
        }
    }

    func finalizeWrittenDirections() {
        defer {
            state.pendingWrittenDirectionElements = []
            state.writtenElementStack = []
            state.currentWrittenDirectionAttributes = [:]
            state.currentWrittenDirectionTypeAttributes = [:]
        }
        guard let sourceID = state.currentDirectionSourceID else { return }
        let base = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        let scope = MusicXMLScope(partID: state.currentPartID, staff: state.currentDirectionStaff,
                                    voice: state.currentDirectionVoiceToken.flatMap(Int.init))
        let tick = state.directionOffsetResolver.absoluteTick(directionStartTick: base,
            offsetTicks: state.currentDirectionWrittenOffsetTicks)
        var inheritedStyle: [String: String] = [:]
        for pending in state.pendingWrittenDirectionElements {
            // MusicXML: an explicit default-x supersedes the visual offset.
            let explicitX = pending.element.attributes["default-x"].flatMap(Double.init)
            let writtenTick = explicitX?.isFinite == true ? base : tick
            state.writtenDirections.append(.init(
                sourceID: sourceID, sourceElementOrdinal: pending.ordinal,
                performedOccurrenceIndex: 0, tick: writtenTick,
                measureStartTick: state.currentMeasureStartTick, scope: scope,
                voiceToken: state.currentDirectionVoiceToken,
                offsetToken: state.currentWrittenDirectionOffsetToken,
                offsetAttributes: state.currentWrittenDirectionOffsetAttributes,
                directionAttributes: state.currentWrittenDirectionAttributes,
                directionTypeAttributes: pending.typeAttributes, element: pending.element,
                editorial: state.editorial.editorial(for: "direction"),
                inheritedStyle: inheritedStyle, sourceReference: pending.sourceReference))
            for (key, value) in pending.element.attributes where MusicXMLDirectionContent.inheritableStyle.contains(key) {
                inheritedStyle[key] = value
            }
        }
    }
}
