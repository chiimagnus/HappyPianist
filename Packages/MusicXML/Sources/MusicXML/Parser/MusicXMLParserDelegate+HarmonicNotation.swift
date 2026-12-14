extension MusicXMLParserDelegate {
    func beginWrittenHarmonicNotation(_ name: String, attributes: [String: String]) -> Bool {
        let isRoot = (name == "harmony" || name == "figured-bass") && state.elementPath.dropLast().last == "measure"
        let isInside = state.writtenElementStack.first.map { $0.name == "harmony" || $0.name == "figured-bass" } == true
        guard isRoot || isInside else { return false }
        if isRoot {
            state.writtenElementRootSourceReference = state.currentSourceReference
            state.harmonicFigureEditorial = []
        }
        state.writtenElementStack.append(.init(name: name, attributes: attributes))
        return true
    }

    func endWrittenHarmonicNotation(_ name: String) -> Bool {
        guard let root = state.writtenElementStack.first, root.name == "harmony" || root.name == "figured-bass",
              let element = state.writtenElementStack.popLast() else { return false }
        if let index = state.writtenElementStack.indices.last {
            if name == "figure" { state.harmonicFigureEditorial.append(state.editorial.editorial(for: "figure")) }
            state.writtenElementStack[index].children.append(element)
            return true
        }
        let measure = MusicXMLMeasureID(partID: state.currentPartID, sourceMeasureIndex: state.currentMeasureIndex,
            sourceNumberToken: state.currentMeasureNumberToken)
        let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        let divisions = state.partDivisionDeclarations[state.currentPartID]
            ?? .init(unitsPerQuarter: state.partDivisions[state.currentPartID] ?? 1)
        let content: MusicXMLHarmonicNotation.Content = element.name == "harmony"
            ? .harmony(.init(element: element))
            : .figuredBass(.init(element: element, divisions: divisions, editorial: state.harmonicFigureEditorial))
        let offset = element.children.first { $0.name == "offset" }.map {
            MusicXMLDecimalQuantity(units: MusicXMLLexical.finiteNumber($0.text), divisions: divisions, lexicalValue: $0.text)
        }
        let visible = MusicXMLLexical.yesNo(element.attributes["print-object"])
        let staffToken = element.children.first { $0.name == "staff" }?.text
        let staff = MusicXMLLexical.xmlToken(staffToken).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        state.harmonicNotations.append(.init(sourceMeasureID: measure, sourceOrdinal: state.currentHarmonicOrdinal,
            offsetTicks: tick - state.currentMeasureStartTick, followingSourceNoteOrdinal: state.currentSourceNoteOrdinal,
            content: content, style: .init(attributes: element.attributes), isPrintObjectVisible: visible,
            hasUnsupportedVisibility: element.attributes["print-object"] != nil && visible == nil,
            staff: staff,
            offset: offset, editorial: state.editorial.editorial(for: element.name),
            sourceElement: element, sourceReference: state.writtenElementRootSourceReference,
            attachmentIssue: staffToken != nil && staff == nil ? .invalidStaff : nil))
        state.currentHarmonicOrdinal += 1
        return true
    }

    func finalizeHarmonicNoteAssociations() {
        var offsets: [MusicXMLNoteID: Int] = [:]
        var invalidOffsets = Set<MusicXMLNoteID>()
        for index in state.harmonicNotations.indices {
            let declaration = state.harmonicNotations[index]
            guard case let .figuredBass(figures) = declaration.content else { continue }
            let next = state.notes.first { note in
                guard !note.isGrace, !note.isChord, let id = note.sourceID,
                      id.partID == declaration.sourceMeasureID.partID else { return false }
                return id.sourceMeasureIndex > declaration.sourceMeasureID.sourceMeasureIndex
                    || (id.sourceMeasureIndex == declaration.sourceMeasureID.sourceMeasureIndex
                        && id.sourceOrdinal >= declaration.followingSourceNoteOrdinal)
            }
            guard let id = next?.sourceID else {
                state.harmonicNotations[index].attachmentIssue = .missingFollowingNote
                continue
            }
            state.harmonicNotations[index].anchorNoteID = id
            state.harmonicNotations[index].anchorOffsetTicks = offsets[id] ?? 0
            if invalidOffsets.contains(id) {
                state.harmonicNotations[index].attachmentIssue = .invalidDuration
                continue
            }
            if let duration = figures.duration {
                guard let units = duration.units,
                      let ticks = state.directionOffsetResolver.offsetTicks(rawDivisions: units, divisions: duration.divisions.unitsPerQuarter),
                      let end = try? MusicXMLTickPosition.adding(offsets[id] ?? 0, ticks) else {
                    state.harmonicNotations[index].attachmentIssue = .invalidDuration
                    invalidOffsets.insert(id)
                    continue
                }
                // A figure duration advances only this note's figure sequence.
                offsets[id] = end
            }
        }
    }
}
