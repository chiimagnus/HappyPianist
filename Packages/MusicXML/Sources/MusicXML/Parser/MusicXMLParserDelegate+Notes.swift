import Foundation

extension MusicXMLParserDelegate {
    func notePerformanceQuantity(_ rawValue: String?) -> MusicXMLProjectedDecimal? {
        guard let rawValue else { return nil }
        let scalar = MusicXMLScalar(rawValue)
        return .init(quantity: .init(units: scalar.value, divisions: currentDivisions,
            lexicalValue: rawValue, sourceReference: state.currentSourceReference),
            ticks: parseNotePerformanceOffsetTicks(rawValue))
    }

    func parseNotePerformanceOffsetTicks(_ rawValue: String?) -> Int? {
        guard let rawValue = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              rawValue.isEmpty == false
        else {
            return nil
        }

        guard let offsetInDivisions = Double(rawValue), offsetInDivisions.isFinite else {
            return nil
        }

        let divisions = Double(state.partDivisions[state.currentPartID] ?? 1)
        guard divisions > 0 else { return nil }

        let ticksPerDivision = Double(state.normalizedTicksPerQuarter) / divisions
        guard let offsetTicks = Int(exactly: (offsetInDivisions * ticksPerDivision).rounded(.towardZero)) else {
            recordWrittenRhythmError(.invalidDuration)
            return nil
        }
        // A written zero is an explicit performance instruction, distinct from no attribute.
        return offsetTicks
    }

    func recordPerformanceNotation(elementName: String, attributes: [String: String]) {
        guard state.isInNote else { return }
        let rawElementToken = elementName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard rawElementToken.isEmpty == false else { return }
        let kind = MusicXMLPerformanceNotationKind(rawValue: rawElementToken) ?? .other
        let parent = state.elementPath.dropLast().last
        let attachment: MusicXMLParserDelegateState.PendingAccidentalAttachment?
        if kind == .accidentalMark {
            attachment = parent == "ornaments" ? .ornament(state.currentOrnamentSourceOrdinal) : .note
        } else { attachment = nil }
        // A previously unconsumed standalone written mark must not renumber
        // existing performance declarations on this note.
        let ordinal: Int? = if case .note? = attachment {
            nil
        } else if rawElementToken == "slide" || rawElementToken == "other-technical"
                    || kind == .dynamics || kind == .harmonic || kind == .arrow
                    || MusicXMLTechnicalSign.elementNames.contains(rawElementToken) {
            nil
        } else {
            nextNoteNotationSourceOrdinal()
        }
        if parent == "ornaments", kind != .accidentalMark {
            state.currentOrnamentSourceOrdinal = ordinal
        }
        let pending = MusicXMLParserDelegateState.PendingPerformanceNotation(
            sourceOrdinal: ordinal,
            kind: kind,
            rawElementToken: rawElementToken,
            typeToken: attributes["type"],
            numberToken: attributes["number"],
            placementToken: attributes["placement"],
            textToken: nil,
            attributes: attributes,
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
                && (!(kind == .harmonic || rawElementToken == "other-notation")
                    || MusicXMLLexical.yesNo(attributes["print-object"]) != false),
            accidentalAttachment: attachment,
            editorial: state.editorial.editorial(for: "notations")
        )
        state.notePerformanceNotations.append(pending)
        state.currentPerformanceNotationIndexByElement[rawElementToken] = state.notePerformanceNotations.count - 1
    }

    /// A note's point-symbol subtree is written-only. Sharing the element buffer keeps
    /// nested content out of the independent direction/playback capture.
    func beginWrittenNotePoint(_ name: String, attributes: [String: String]) -> Bool {
        let parent = state.elementPath.dropLast().last
        let isRoot = (["dynamics", "other-notation"].contains(name) && parent == "notations")
            || ((["harmonic", "arrow", "other-technical"].contains(name)
                    || MusicXMLTechnicalSign.elementNames.contains(name)) && parent == "technical")
        let isCapturing = isWrittenNotePoint(state.writtenElementStack.first?.name)
        guard state.isInNote, isCapturing || isRoot else { return false }
        if state.writtenElementStack.isEmpty {
            recordPerformanceNotation(elementName: name, attributes: attributes)
        }
        state.writtenElementStack.append(.init(name: name, attributes: attributes))
        return true
    }

    private func isWrittenNotePoint(_ name: String?) -> Bool {
        guard let name else { return false }
        return ["dynamics", "harmonic", "arrow", "other-technical", "other-notation"].contains(name)
            || MusicXMLTechnicalSign.elementNames.contains(name)
    }

    func endWrittenNotePoint(_ name: String) -> Bool {
        guard state.isInNote, isWrittenNotePoint(state.writtenElementStack.first?.name),
              state.writtenElementStack.last?.name == name,
              let element = state.writtenElementStack.popLast() else { return false }
        if let parent = state.writtenElementStack.indices.last {
            state.writtenElementStack[parent].children.append(element)
        } else if let index = state.currentPerformanceNotationIndexByElement.removeValue(forKey: name) {
            state.notePerformanceNotations[index].pointElement = element
            if name == "other-notation" || MusicXMLTechnicalSign.elementNames.contains(name) {
                state.notePerformanceNotations[index].textToken = element.text
            }
        }
        return true
    }

    func recordTie(sourceElement: MusicXMLTieSourceElement, attributes: [String: String]) {
        guard state.isInNote else { return }
        state.noteTies.append(.init(
            sourceOrdinal: nextNoteNotationSourceOrdinal(),
            sourceElement: sourceElement,
            attributes: attributes,
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
        ))
    }

    func recordSlur(attributes: [String: String]) {
        guard state.isInNote else { return }
        state.noteSlurs.append(.init(
            sourceOrdinal: nextNoteNotationSourceOrdinal(),
            attributes: attributes,
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
        ))
    }

    func recordTuplet(attributes: [String: String]) {
        guard state.isInNote else { return }
        state.noteTuplets.append(.init(
            sourceOrdinal: nextNoteNotationSourceOrdinal(),
            typeToken: attributes["type"],
            numberToken: attributes["number"],
            bracketToken: attributes["bracket"],
            placementToken: attributes["placement"],
            showNumberToken: attributes["show-number"],
            showTypeToken: attributes["show-type"],
            lineShapeToken: attributes["line-shape"],
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
        ))
    }

    func updateTupletPortion(elementName: String, text: String? = nil, attributes: [String: String]? = nil) {
        guard state.isInNote, let index = state.noteTuplets.indices.last,
              state.elementPath.count >= 3 else { return }
        let path = Array(state.elementPath.suffix(3))
        guard path[0] == "tuplet", path[2] == elementName else { return }
        let keyPath: WritableKeyPath<MusicXMLParserDelegateState.PendingTuplet, MusicXMLTupletPortion?>
        switch path[1] {
        case "tuplet-actual": keyPath = \.actual
        case "tuplet-normal": keyPath = \.normal
        default: return
        }
        var portion = state.noteTuplets[index][keyPath: keyPath] ?? MusicXMLTupletPortion()
        switch elementName {
        case "tuplet-number":
            if let text { portion.numberToken = text }
            if let attributes { portion.numberAttributes = attributes }
        case "tuplet-type":
            if let text { portion.typeToken = text }
            if let attributes { portion.typeAttributes = attributes }
        case "tuplet-dot":
            if let attributes { portion.dotAttributes.append(attributes) }
        default: return
        }
        state.noteTuplets[index][keyPath: keyPath] = portion
    }

    private func nextNoteNotationSourceOrdinal() -> Int {
        defer { state.nextNoteNotationSourceOrdinal += 1 }
        let ordinal = state.nextNoteNotationSourceOrdinal
        if let editorial = state.editorial.editorial(for: "notations") {
            state.noteNotationEditorial[ordinal] = editorial
        }
        return ordinal
    }

    func recordArpeggiate(attributes: [String: String]) {
        guard state.isInNote, state.isInNoteNotations else { return }
        state.noteArpeggiates.append(.init(
            sourceOrdinal: nextNoteNotationSourceOrdinal(), attributes: attributes,
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
        ))
    }

    func recordNonArpeggiate(attributes: [String: String]) {
        guard state.isInNote, state.isInNoteNotations else { return }
        state.noteNonArpeggiates.append(.init(
            sourceOrdinal: nextNoteNotationSourceOrdinal(), attributes: attributes,
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
        ))
    }

    func recordFingering(attributes: [String: String]) {
        guard state.isInNote, state.isInTechnical else { return }
        state.noteFingerings.append(.init(
            sourceOrdinal: nextNoteNotationSourceOrdinal(),
            substitution: MusicXMLFingeringOption(sourceToken: attributes["substitution"]),
            alternate: MusicXMLFingeringOption(sourceToken: attributes["alternate"]),
            hand: MusicXMLFingeringHand(sourceToken: attributes["hand"]),
            appearance: MusicXMLFingeringAppearance(attributes: attributes,
                isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible),
            text: nil
        ))
        state.currentFingeringIndex = state.noteFingerings.indices.last
    }

    func finalizeFingering(text: String) {
        guard let index = state.currentFingeringIndex,
              state.noteFingerings.indices.contains(index)
        else {
            return
        }
        state.noteFingerings[index].text = normalizedNotationToken(text)
        state.currentFingeringIndex = nil
    }

    func finalizePerformanceNotationText(elementName: String, text: String) {
        let rawElementToken = elementName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let index = state.currentPerformanceNotationIndexByElement.removeValue(forKey: rawElementToken),
              state.notePerformanceNotations.indices.contains(index)
        else {
            return
        }
        state.notePerformanceNotations[index].textToken = text
    }

    func shouldRecordUnsupportedOrnament(elementName: String) -> Bool {
        guard state.isInNote, state.isInNoteOrnaments else { return false }
        let token = elementName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return token.isEmpty == false && token != "ornaments"
    }

    private func normalizedNotationToken(_ rawValue: String?) -> String? {
        let token = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return token.isEmpty ? nil : token
    }

    func finalizeNote() {
        let noteType: MusicXMLNoteType?
        if let typeToken = state.noteTypeToken {
            guard let parsedType = MusicXMLNoteType(rawValue: typeToken) else {
                recordWrittenRhythmError(.unsupportedType)
                return
            }
            noteType = parsedType
        } else {
            noteType = nil
        }

        let duration: Int
        if state.noteIsGrace {
            duration = 0
        } else {
            guard let parsedDuration = state.noteDuration else {
                recordWrittenRhythmError(.missingDuration)
                return
            }
            guard parsedDuration > 0 else {
                recordWrittenRhythmError(.invalidDuration)
                return
            }
            duration = parsedDuration
        }

        let timeModification = timeModification()
        let writtenRhythm = MusicXMLRhythm(
            noteType: noteType,
            noteTypeToken: state.noteTypeToken,
            dotCount: state.noteDotAttributes.count,
            timeModification: timeModification,
            duration: MusicXMLIntegerQuantity(
                units: state.noteDurationUnits,
                divisions: state.noteDurationDivisions ?? currentDivisions,
                lexicalValue: state.noteDurationToken,
                sourceReference: state.noteDurationReference
            )
        )

        let currentTick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        let startTick: Int
        if state.noteIsChord {
            startTick = state.partLastNonChordStartTick[state.currentPartID] ?? currentTick
        } else if state.noteIsGrace {
            startTick = currentTick
        } else {
            startTick = currentTick
            state.partLastNonChordStartTick[state.currentPartID] = startTick
            guard let nextTick = checkedTickSum(currentTick, duration) else { return }
            state.partTick[state.currentPartID] = nextTick
        }

        guard let noteEndTick = checkedTickSum(startTick, duration) else { return }
        let writtenPitch: MusicXMLPitch? = if state.noteIsRest || state.noteUnpitched != nil {
            nil
        } else if let step = state.noteStep, let octave = state.noteOctave {
            MusicXMLPitch(
                step: step,
                octave: octave,
                alter: state.noteAlter ?? 0,
                alterToken: state.noteAlterToken,
                accidentalToken: state.noteAccidentalToken
            )
        } else {
            nil
        }

        let sourceID = MusicXMLNoteID(
            partID: state.currentPartID,
            sourceMeasureIndex: state.currentMeasureIndex,
            sourceMeasureNumberToken: state.currentMeasureNumberToken,
            staff: state.noteStaff,
            voice: state.noteVoice,
            sourceOrdinal: state.currentSourceNoteOrdinal
        )
        state.currentSourceNoteOrdinal += 1

        func notationSourceID(_ ordinal: Int) -> MusicXMLNotationID {
            MusicXMLNotationID(sourceNoteID: sourceID, sourceOrdinal: ordinal)
        }
        let ties = state.noteTies.map { pending in
            MusicXMLTie(
                sourceID: notationSourceID(pending.sourceOrdinal),
                sourceElement: pending.sourceElement,
                attributes: pending.attributes,
                isPrintObjectVisible: pending.isPrintObjectVisible
            )
        }
        let slurs = state.noteSlurs.map { pending in
            MusicXMLSlur(
                sourceID: notationSourceID(pending.sourceOrdinal),
                attributes: pending.attributes,
                isPrintObjectVisible: pending.isPrintObjectVisible
            )
        }
        let tuplets = state.noteTuplets.map { pending in
            MusicXMLTuplet(
                sourceID: notationSourceID(pending.sourceOrdinal),
                typeToken: pending.typeToken,
                numberToken: pending.numberToken,
                bracketToken: pending.bracketToken,
                placementToken: pending.placementToken,
                showNumberToken: pending.showNumberToken,
                showTypeToken: pending.showTypeToken,
                lineShapeToken: pending.lineShapeToken,
                actual: pending.actual,
                normal: pending.normal,
                isPrintObjectVisible: pending.isPrintObjectVisible
            )
        }
        var nextWrittenNotationOrdinal = state.nextNoteNotationSourceOrdinal + state.noteArticulationAppearances.count
        let performanceNotations = state.notePerformanceNotations.map { pending in
            let ordinal = pending.sourceOrdinal ?? nextWrittenNotationOrdinal
            if pending.sourceOrdinal == nil { nextWrittenNotationOrdinal += 1 }
            if let editorial = pending.editorial { state.noteNotationEditorial[ordinal] = editorial }
            let attachment: MusicXMLAccidentalMarkAttachment? = switch pending.accidentalAttachment {
            case .note: .note
            case let .ornament(owner): .ornament(owner.map(notationSourceID))
            case nil: nil
            }
            return MusicXMLPerformanceNotation(
                sourceID: notationSourceID(ordinal),
                kind: pending.kind,
                rawElementToken: pending.rawElementToken,
                typeToken: pending.typeToken,
                numberToken: pending.numberToken,
                placementToken: pending.placementToken,
                textToken: pending.textToken,
                attributes: pending.attributes,
                isPrintObjectVisible: pending.isPrintObjectVisible,
                pointElement: pending.pointElement,
                accidentalMarkAttachment: attachment, editorial: pending.editorial
            )
        }
        let fingerings = state.noteFingerings.compactMap { pending -> MusicXMLFingering? in
            guard let text = pending.text else { return nil }
            return MusicXMLFingering(
                sourceID: MusicXMLFingeringID(
                    sourceNoteID: sourceID,
                    sourceOrdinal: pending.sourceOrdinal
                ),
                text: text,
                substitution: pending.substitution,
                alternate: pending.alternate,
                hand: pending.hand,
                appearance: pending.appearance
            )
        }

        let noteEditorial = state.editorial.editorial(for: "note")
        state.notes.append(
            MusicXMLNoteEvent(
                sourceID: sourceID,
                partID: state.currentPartID,
                measureNumber: state.currentMeasureNumber,
                tick: startTick,
                durationTicks: duration,
                hasExplicitDuration: state.noteDuration != nil,
                writtenPitch: writtenPitch,
                unpitched: state.noteUnpitched,
                writtenRhythm: writtenRhythm,
                noteheadToken: state.noteNoteheadToken,
                appearance: .init(
                    noteheadAttributes: state.noteheadAttributes,
                    noteheadTextRuns: state.noteheadTextRuns,
                    accidentalAttributes: state.accidentalAttributes,
                    restDisplayPosition: state.restDisplayStepToken != nil || state.restDisplayOctaveToken != nil
                        ? MusicXMLRestDisplayPosition(stepToken: state.restDisplayStepToken, octaveToken: state.restDisplayOctaveToken)
                        : nil,
                    noteTypeSizeToken: state.noteTypeSizeToken,
                    nonArpeggiates: state.noteNonArpeggiates.map {
                        MusicXMLNonArpeggiate(sourceID: notationSourceID($0.sourceOrdinal),
                            attributes: $0.attributes, isPrintObjectVisible: $0.isPrintObjectVisible)
                    },
                    // Written-only declarations use the remaining note-local ordinals,
                    // preserving the established identities of performance notations.
                    articulationAppearances: state.noteArticulationAppearances.enumerated().map { index, pending in
                        MusicXMLArticulationAppearance(
                            sourceID: notationSourceID(state.nextNoteNotationSourceOrdinal + index),
                            rawElementToken: pending.rawElementToken, attributes: pending.attributes,
                            textToken: pending.textToken, isPrintObjectVisible: pending.isPrintObjectVisible, editorial: pending.editorial)
                    },
                    noteAttributes: state.noteAttributes,
                    dotAttributes: state.noteDotAttributes,
                    stemAttributes: state.noteStemAttributes,
                    lyrics: state.noteLyrics,
                    editorial: noteEditorial,
                    notationEditorial: state.noteNotationEditorial.merging(
                        Dictionary(uniqueKeysWithValues: state.noteArticulationAppearances.enumerated().compactMap { index, pending in
                            pending.editorial.map { (state.nextNoteNotationSourceOrdinal + index, $0) }
                        })) { current, _ in current },
                    noteheadToken: state.noteNoteheadToken,
                    accidentalToken: state.noteAccidentalToken,
                    hasAccidental: state.noteHasAccidental
                ),
                sourceReference: state.noteSourceReference,
                performance: state.notePerformance,
                isRest: state.noteIsRest,
                isMeasureRest: state.noteIsMeasureRest,
                isPrintObjectVisible: state.noteIsPrintObjectVisible,
                isChord: state.noteIsChord,
                isGrace: state.noteIsGrace,
                isCue: state.noteIsCue,
                ties: ties,
                slurs: slurs,
                tuplets: tuplets,
                stem: state.noteStem,
                beams: state.noteBeams,
                staff: state.noteStaff,
                voice: state.noteVoice,
                voiceToken: state.noteVoiceToken,
                articulations: noteEditorial?.isReference == true ? [] : state.noteArticulations,
                arpeggiates: state.noteArpeggiates.map {
                    MusicXMLArpeggiate(sourceID: notationSourceID($0.sourceOrdinal), attributes: $0.attributes,
                                    isPrintObjectVisible: $0.isPrintObjectVisible)
                },
                performanceNotations: performanceNotations,
                fingerings: fingerings
            )
        )

        for (ordinal, pending) in state.noteFermatas.enumerated() {
            let appearance = pending.appearance
            state.fermataEvents.append(
                MusicXMLFermataEvent(
                    tick: startTick,
                    scope: MusicXMLScope(
                        partID: state.currentPartID,
                        staff: state.noteStaff,
                        voice: state.noteVoice
                    ),
                    source: .noteNotations,
                    placementToken: appearance.attributes["placement"],
                    sourceNoteID: sourceID,
                    sourceElementOrdinal: ordinal,
                    appearance: appearance,
                    editorial: noteEditorial?.isReference == true ? noteEditorial : pending.editorial
                )
            )
        }

        let currentMax = state.partMeasureMaxTick[state.currentPartID] ?? state.currentMeasureStartTick
        state.partMeasureMaxTick[state.currentPartID] = max(
            currentMax,
            noteEndTick,
            state.partTick[state.currentPartID] ?? currentTick
        )
    }

    private func timeModification() -> MusicXMLTimeModification? {
        if state.noteTimeModificationActualNotes != nil ||
            state.noteTimeModificationNormalNotes != nil ||
            state.noteTimeModificationNormalType != nil ||
            state.noteTimeModificationNormalDotCount > 0
        {
            MusicXMLTimeModification(
                actualNotes: state.noteTimeModificationActualNotes,
                normalNotes: state.noteTimeModificationNormalNotes,
                normalTypeToken: state.noteTimeModificationNormalType,
                normalDotCount: state.noteTimeModificationNormalDotCount,
                actualNotesToken: state.noteTimeModificationActualNotesToken,
                normalNotesToken: state.noteTimeModificationNormalNotesToken
            )
        } else {
            nil
        }
    }

    func recordWrittenRhythmError(_ failure: MusicXMLWrittenRhythmFailure) {
        if state.writtenRhythmError == nil {
            state.writtenRhythmError = .invalidWrittenRhythm(failure)
        }
    }

}
