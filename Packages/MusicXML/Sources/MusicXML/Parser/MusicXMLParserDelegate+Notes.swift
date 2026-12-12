import Foundation
import MusicCore

extension MusicXMLParserDelegate {
    func parseGraceStealFraction(_ rawValue: String?) -> Double? {
        guard let rawValue = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              rawValue.isEmpty == false,
              let value = Double(rawValue),
              value.isFinite
        else {
            return nil
        }

        let normalized: Double = if value > 1 {
            value / 100.0
        } else {
            value
        }

        let clamped = min(1, max(0, normalized))
        return clamped == 0 ? nil : clamped
    }

    func parseGraceMakeTimeTicks(_ rawValue: String?) -> Int? {
        guard let ticks = parseNotePerformanceOffsetTicks(rawValue), ticks > 0 else {
            return nil
        }
        return ticks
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
        let offsetTicks = Int(offsetInDivisions * ticksPerDivision)
        // A written zero is an explicit performance instruction, distinct from no attribute.
        return offsetTicks
    }

    func recordPerformanceNotation(elementName: String, attributes: [String: String]) {
        guard state.isInNote else { return }
        let rawElementToken = elementName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard rawElementToken.isEmpty == false else { return }
        let kind = ScorePerformanceNotationKind(rawValue: rawElementToken) ?? .other
        let parent = state.elementPath.dropLast().last
        let attachment: MusicXMLParserDelegateState.PendingAccidentalAttachment?
        if kind == .accidentalMark {
            attachment = parent == "ornaments" ? .ornament(state.currentOrnamentSourceOrdinal) : .note
        } else { attachment = nil }
        // A previously unconsumed standalone written mark must not renumber
        // existing performance declarations on this note.
        let ordinal: Int? = if case .note? = attachment {
            nil
        } else if rawElementToken == "slide" {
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
            typeToken: normalizedNotationToken(attributes["type"]),
            numberToken: normalizedNotationToken(attributes["number"]),
            placementToken: normalizedNotationToken(attributes["placement"]),
            textToken: nil,
            attributes: attributes,
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible,
            accidentalAttachment: attachment,
            editorial: state.editorial.editorial(for: "notations")
        )
        state.notePerformanceNotations.append(pending)
        state.currentPerformanceNotationIndexByElement[rawElementToken] = state.notePerformanceNotations.count - 1
    }

    func recordTie(sourceElement: ScoreTieSourceElement, attributes: [String: String]) {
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
            typeToken: normalizedNotationToken(attributes["type"]),
            numberToken: normalizedNotationToken(attributes["number"]),
            bracketToken: normalizedNotationToken(attributes["bracket"]),
            placementToken: normalizedNotationToken(attributes["placement"]),
            showNumberToken: normalizedNotationToken(attributes["show-number"]),
            showTypeToken: normalizedNotationToken(attributes["show-type"]),
            lineShapeToken: normalizedNotationToken(attributes["line-shape"]),
            isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible
        ))
    }

    func updateTupletPortion(elementName: String, text: String? = nil, attributes: [String: String]? = nil) {
        guard state.isInNote, let index = state.noteTuplets.indices.last,
              state.elementPath.count >= 3 else { return }
        let path = Array(state.elementPath.suffix(3))
        guard path[0] == "tuplet", path[2] == elementName else { return }
        let keyPath: WritableKeyPath<MusicXMLParserDelegateState.PendingTuplet, ScoreTupletPortion?>
        switch path[1] {
        case "tuplet-actual": keyPath = \.actual
        case "tuplet-normal": keyPath = \.normal
        default: return
        }
        var portion = state.noteTuplets[index][keyPath: keyPath] ?? ScoreTupletPortion()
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
            substitution: ScoreFingeringOption(sourceToken: attributes["substitution"]),
            alternate: ScoreFingeringOption(sourceToken: attributes["alternate"]),
            placementToken: normalizedNotationToken(attributes["placement"]),
            hand: ScoreFingeringHand(sourceToken: attributes["hand"]),
            appearance: ScoreFingeringAppearance(attributes: attributes,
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
        let normalizedText = normalizedNotationToken(text)
        state.notePerformanceNotations[index].textToken = normalizedText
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
        let noteType: ScoreNoteType?
        if let typeToken = state.noteType {
            guard let parsedType = ScoreNoteType(rawValue: typeToken.trimmingCharacters(in: .whitespacesAndNewlines)) else {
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
        let writtenRhythm: ScoreWrittenRhythm? = if state.noteIsMeasureRest && noteType == nil
            && state.noteDotAttributes.count == 0 && timeModification == nil {
            nil
        } else {
            ScoreWrittenRhythm(
                noteType: noteType,
                dotCount: state.noteDotAttributes.count,
                timeModification: timeModification,
                omittedTypeDuration: noteType == nil && !state.noteIsGrace ? state.noteDurationUnits.map {
                    .init(units: $0, unitsPerQuarter: max(1, state.partDivisions[state.currentPartID] ?? 1))
                } : nil
            )
        }

        let currentTick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
        let startTick: Int
        if state.noteIsChord {
            startTick = state.partLastNonChordStartTick[state.currentPartID] ?? currentTick
        } else if state.noteIsGrace {
            startTick = currentTick
        } else {
            startTick = currentTick
            state.partLastNonChordStartTick[state.currentPartID] = startTick
            state.partTick[state.currentPartID] = currentTick + duration
        }

        let writtenPitch: ScoreWrittenPitch? = if state.noteIsRest {
            nil
        } else if let step = state.noteStep, let octave = state.noteOctave {
            ScoreWrittenPitch(
                step: step,
                octave: octave,
                alter: state.noteAlter ?? 0,
                accidentalToken: state.noteAccidentalToken
            )
        } else {
            nil
        }
        let midiNote = writtenPitch.flatMap(Self.makeMIDINote)

        let sourceID = ScoreSourceNoteID(
            partID: state.currentPartID,
            sourceMeasureIndex: state.currentMeasureIndex,
            sourceMeasureNumberToken: state.currentMeasureNumberToken,
            staff: state.noteStaff,
            voice: state.noteVoice,
            sourceOrdinal: state.currentSourceNoteOrdinal
        )
        state.currentSourceNoteOrdinal += 1

        func notationSourceID(_ ordinal: Int) -> ScoreNotationSourceID {
            ScoreNotationSourceID(sourceNoteID: sourceID, sourceOrdinal: ordinal)
        }
        let ties = state.noteTies.map { pending in
            ScoreTie(
                sourceID: notationSourceID(pending.sourceOrdinal),
                sourceElement: pending.sourceElement,
                attributes: pending.attributes,
                isPrintObjectVisible: pending.isPrintObjectVisible
            )
        }
        let slurs = state.noteSlurs.map { pending in
            ScoreSlur(
                sourceID: notationSourceID(pending.sourceOrdinal),
                attributes: pending.attributes,
                isPrintObjectVisible: pending.isPrintObjectVisible
            )
        }
        let tuplets = state.noteTuplets.map { pending in
            ScoreTuplet(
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
            let attachment: ScoreAccidentalMarkAttachment? = switch pending.accidentalAttachment {
            case .note: .note
            case let .ornament(owner): .ornament(owner.map(notationSourceID))
            case nil: nil
            }
            return ScorePerformanceNotation(
                sourceID: notationSourceID(ordinal),
                kind: pending.kind,
                rawElementToken: pending.rawElementToken,
                typeToken: pending.typeToken,
                numberToken: pending.numberToken,
                placementToken: pending.placementToken,
                textToken: pending.textToken,
                attributes: pending.attributes,
                isPrintObjectVisible: pending.isPrintObjectVisible,
                accidentalMarkAttachment: attachment, editorial: pending.editorial
            )
        }
        let fingerings = state.noteFingerings.compactMap { pending -> ScoreFingering? in
            guard let text = pending.text else { return nil }
            return ScoreFingering(
                sourceID: ScoreFingeringSourceID(
                    sourceNoteID: sourceID,
                    sourceOrdinal: pending.sourceOrdinal
                ),
                text: text,
                substitution: pending.substitution,
                alternate: pending.alternate,
                placementToken: pending.placementToken,
                hand: pending.hand,
                provenance: .score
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
                writtenRhythm: writtenRhythm,
                noteheadToken: state.noteNoteheadToken,
                appearance: .init(
                    noteheadAttributes: state.noteheadAttributes,
                    noteheadTextRuns: state.noteheadTextRuns,
                    accidentalAttributes: state.accidentalAttributes,
                    restDisplayPosition: state.restDisplayStepToken != nil || state.restDisplayOctaveToken != nil
                        ? ScoreRestDisplayPosition(stepToken: state.restDisplayStepToken, octaveToken: state.restDisplayOctaveToken)
                        : nil,
                    noteTypeSizeToken: state.noteTypeSizeToken,
                    nonArpeggiates: state.noteNonArpeggiates.map {
                        ScoreNonArpeggiate(sourceID: notationSourceID($0.sourceOrdinal),
                            attributes: $0.attributes, isPrintObjectVisible: $0.isPrintObjectVisible)
                    },
                    fingeringAppearances: Dictionary(uniqueKeysWithValues: state.noteFingerings.compactMap { pending in
                        guard pending.text != nil else { return nil }
                        return (ScoreFingeringSourceID(sourceNoteID: sourceID, sourceOrdinal: pending.sourceOrdinal),
                                pending.appearance)
                    }),
                    // Written-only declarations use the remaining note-local ordinals,
                    // preserving the established identities of performance notations.
                    articulationAppearances: state.noteArticulationAppearances.enumerated().map { index, pending in
                        ScoreArticulationAppearance(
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
                        })) { current, _ in current }
                ),
                midiNote: midiNote,
                isRest: state.noteIsRest,
                isMeasureRest: state.noteIsMeasureRest,
                isPrintObjectVisible: state.noteIsPrintObjectVisible,
                isChord: state.noteIsChord,
                isGrace: state.noteIsGrace,
                isCue: state.noteIsCue,
                graceSlash: state.noteGraceSlash,
                graceStealTimePrevious: state.noteGraceStealTimePrevious,
                graceStealTimeFollowing: state.noteGraceStealTimeFollowing,
                graceMakeTimeTicks: state.noteGraceMakeTimeTicks,
                ties: ties,
                slurs: slurs,
                tuplets: tuplets,
                stem: state.noteStem,
                beams: state.noteBeams,
                staff: state.noteStaff,
                voice: state.noteVoice,
                voiceToken: state.noteVoiceToken,
                attackTicks: state.noteAttackTicks,
                releaseTicks: state.noteReleaseTicks,
                dynamicsOverrideVelocity: state.noteDynamicsOverrideVelocity,
                articulations: noteEditorial?.isReference == true ? [] : state.noteArticulations,
                arpeggiates: state.noteArpeggiates.map {
                    ScoreArpeggiate(sourceID: notationSourceID($0.sourceOrdinal), attributes: $0.attributes,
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
                    scope: ScoreEventScope(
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

        let noteEndTick = startTick + duration
        let currentMax = state.partMeasureMaxTick[state.currentPartID] ?? state.currentMeasureStartTick
        state.partMeasureMaxTick[state.currentPartID] = max(
            currentMax,
            noteEndTick,
            state.partTick[state.currentPartID] ?? currentTick
        )
    }

    private func timeModification() -> ScoreTimeModification? {
        if state.noteTimeModificationActualNotes != nil ||
            state.noteTimeModificationNormalNotes != nil ||
            state.noteTimeModificationNormalType != nil ||
            state.noteTimeModificationNormalDotCount > 0
        {
            ScoreTimeModification(
                actualNotes: state.noteTimeModificationActualNotes,
                normalNotes: state.noteTimeModificationNormalNotes,
                normalTypeToken: state.noteTimeModificationNormalType,
                normalDotCount: state.noteTimeModificationNormalDotCount
            )
        } else {
            nil
        }
    }

    private func recordWrittenRhythmError(_ failure: MusicXMLWrittenRhythmFailure) {
        if state.writtenRhythmError == nil {
            state.writtenRhythmError = .invalidWrittenRhythm(failure)
        }
    }

    static func makeMIDINote(_ pitch: ScoreWrittenPitch) -> Int? {
        let roundedAlter = pitch.alter.rounded()
        guard abs(pitch.alter - roundedAlter) < 0.000_001 else { return nil }
        let stepBase: [String: Int] = [
            "C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11,
        ]
        guard let base = stepBase[pitch.step] else { return nil }
        let value = (pitch.octave + 1) * 12 + base + Int(roundedAlter)
        return (0 ... 127).contains(value) ? value : nil
    }
}
