import Foundation

extension MusicXMLParserDelegate {
    func handleStartElement(_ elementName: String, attributes attributeDict: [String: String]) {
        switch elementName {
        case "score-partwise", "score-timewise":
            if state.scoreVersion == nil {
                state.scoreVersion = attributeDict["version"]
            }
        case "creator":
            state.currentCreatorIsComposer = state.elementPath == ["score-partwise", "identification", "creator"]
                && normalizedMetadataToken(attributeDict["type"]) == "composer"
        case "part-list":
            state.isInPartList = true
        case "score-part" where state.isInPartList:
            guard let partID = normalizedMetadataToken(attributeDict["id"]) else {
                state.metadataError = .invalidPartMetadata(reason: "score-part is missing id")
                break
            }
            guard state.partMetadataByID[partID] == nil,
                  state.currentScorePartMetadata?.partID != partID
            else {
                state.metadataError = .invalidPartMetadata(reason: "duplicate score-part id: \(partID)")
                break
            }
            state.currentScorePartMetadata = MusicXMLPartMetadata(partID: partID)
        case "score-instrument" where state.currentScorePartMetadata != nil:
            guard let instrumentID = normalizedMetadataToken(attributeDict["id"]) else {
                state.metadataError = .invalidPartMetadata(reason: "score-instrument is missing id")
                break
            }
            state.currentScoreInstrumentMetadata = MusicXMLScoreInstrumentMetadata(id: instrumentID, name: nil)
        case "midi-instrument" where state.currentScorePartMetadata != nil:
            guard let instrumentID = normalizedMetadataToken(attributeDict["id"]) else {
                state.metadataError = .invalidPartMetadata(reason: "midi-instrument is missing id")
                break
            }
            state.currentMIDIInstrumentMetadata = MusicXMLMIDIInstrumentMetadata(
                id: instrumentID,
                channel: nil,
                program: nil,
                bank: nil
            )
        case "part":
            guard let partID = normalizedMetadataToken(attributeDict["id"]) else {
                state.metadataError = .invalidPartMetadata(reason: "part is missing id")
                break
            }
            guard state.bodyPartIDs.insert(partID).inserted else {
                state.metadataError = .invalidPartMetadata(reason: "duplicate part id: \(partID)")
                break
            }
            guard state.partMetadataByID.isEmpty || state.partMetadataByID[partID] != nil else {
                state.metadataError = .invalidPartMetadata(reason: "part references unknown score-part id: \(partID)")
                break
            }
            state.currentPartID = partID
            if state.partDivisions[state.currentPartID] == nil {
                state.partDivisions[state.currentPartID] = 1
            }
            state.currentMeasureIndex = 0
            state.currentMeasureNumberToken = nil
            state.currentMeasureNumber = 0
            state.currentMeasureStartTick = state.partTick[state.currentPartID] ?? 0
            state.partMeasureMaxTick[state.currentPartID] = state.currentMeasureStartTick
        case "measure":
            state.currentMeasureSourceReference = state.currentSourceReference
            state.currentMeasureIndex += 1
            state.currentMeasureNumber = state.currentMeasureIndex
            state.currentMeasureNumberToken = attributeDict["number"]
            if attributeDict.keys.contains(where: { $0 != "number" }) {
                let id = MusicXMLMeasureID(partID: state.currentPartID, sourceMeasureIndex: state.currentMeasureIndex,
                    sourceNumberToken: state.currentMeasureNumberToken)
                state.writtenMeasureAttributes[id] = attributeDict
            }
            state.currentSourceNoteOrdinal = 0
            state.currentDirectionSourceOrdinal = 0
            state.currentBarlineSourceOrdinal = 0
            state.currentWrittenAttributeOrdinal = 0
            state.attributeGroupOrdinal = 0
            state.currentDirectionSourceID = nil
            state.currentSoundSourceID = nil
            state.currentMeasureStartTick = state.partTick[state.currentPartID] ?? 0
            state.partMeasureMaxTick[state.currentPartID] = state.currentMeasureStartTick
            state.partLastNonChordStartTick[state.currentPartID] = nil
        case "attributes":
            state.isInAttributes = true
            state.attributeGroupStart = (state.timeSignatureEvents.count, state.keySignatureEvents.count,
                state.clefEvents.count, state.transposeEvents.count, state.writtenAttributes.count)
        case "time":
            if state.isInAttributes {
                state.isInTime = true
                state.primaryMeter = .init(symbolToken: normalizedMetadataToken(attributeDict["symbol"]),
                    separatorToken: normalizedMetadataToken(attributeDict["separator"]))
                state.interchangeableMeter = nil
                state.isInInterchangeableMeter = false
                state.timeRelationToken = nil
                state.timeAttributes = attributeDict
                state.timeSenzaMisuraText = nil
            }
        case "interchangeable" where state.isInTime:
            state.interchangeableMeter = .init(symbolToken: normalizedMetadataToken(attributeDict["symbol"]),
                separatorToken: normalizedMetadataToken(attributeDict["separator"]))
            state.isInInterchangeableMeter = true
        case "key":
            if state.isInAttributes {
                state.isInKey = true
                state.sawKeyFifths = false
                state.keyFifths = nil
                state.keyAlteration = nil
                state.keyAlterations = []
                state.keyModeToken = nil
                state.keyAttributes = attributeDict
                state.keyCancellationFifths = nil
                state.keyOctaves = []
                state.keyOctaveAttributes = [:]
                state.keyCancellationLocationToken = nil
            }
        case "cancel" where state.isInKey:
            state.keyCancellationLocationToken = normalizedMetadataToken(attributeDict["location"])
        case "key-octave" where state.isInKey:
            state.keyOctaveAttributes = attributeDict
        case "key-accidental" where state.isInKey:
            state.keyAlteration?.smuflName = normalizedMetadataToken(attributeDict["smufl"])
        case "transpose":
            if state.isInAttributes {
                state.isInTranspose = true
                state.transposeDiatonic = nil
                state.transposeChromatic = nil
                state.transposeOctaveChange = nil
                state.transposeIsDouble = false
            }
        case "clef":
            if state.isInAttributes {
                state.isInClef = true
                state.clefSignToken = nil
                state.clefLine = nil
                state.clefOctaveChange = nil
                state.clefNumberToken = attributeDict["number"]
                state.clefAttributes = attributeDict
            }
        case "direction":
            state.isInDirection = true
            state.currentDirectionSourceID = nextDirectionSourceID()
            state.currentDirectionOffsetTicks = 0
            state.currentDirectionOffsetAffectsSound = false
            state.currentDirectionWrittenOffsetTicks = 0
            state.currentDirectionVoiceToken = nil
            state.pendingWedgeAttributes = []
            state.currentDirectionStaff = nil
            state.currentDirectionPlacementToken = attributeDict["placement"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            state.isInDirectionTypeDynamics = false
        case "direction-type":
            break
        case "dynamics":
            if state.isInDirection {
                state.isInDirectionTypeDynamics = true
            }
        case "pedal":
            recordPedalEvent(attributes: attributeDict)
        case "wedge":
            recordWedgeEvent(attributes: attributeDict)
        case "octave-shift":
            recordOctaveShiftEvent(attributes: attributeDict)
        case "offset":
            if state.isInDirection, state.isInSound == false {
                state.currentDirectionOffsetAffectsSound = attributeDict["sound"] == "yes"
            }
        case "barline":
            state.isInBarline = true
        case "metronome":
            if state.isInDirection {
                state.isInDirectionTypeMetronome = true
                state.metronomeBeatUnit = nil
                state.metronomeBeatUnitDotCount = 0
                state.metronomePerMinute = nil
            }
        case "sound":
            state.isInSound = true
            state.currentSoundSourceID = state.currentDirectionSourceID ?? nextDirectionSourceID()
            state.currentSoundBaseTick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
            state.currentSoundEventStartIndices = MusicXMLSoundEventStartIndices(
                tempo: state.rawTempoEventsByPart[state.currentPartID]?.count ?? 0,
                sound: state.soundDirectives.count,
                pedal: state.pedalEvents.count
            )
            if let tempoText = attributeDict["tempo"], let bpm = Double(tempoText) {
                recordTempoEvent(quarterBPM: bpm, source: .sound)
            }
            recordPedalEventsFromSound(attributes: attributeDict)
            recordSoundDynamicsAttributeIfPresent(attributes: attributeDict)
            recordSoundDirective(attributes: attributeDict)
        case "backup":
            state.isInBackup = true
        case "forward":
            state.isInForward = true
        case "note":
            state.isInNote = true
            state.noteAttributes = attributeDict
            state.noteSourceReference = state.currentSourceReference
            state.noteIsRest = false
            state.noteIsMeasureRest = false
            state.restDisplayStepToken = nil
            state.restDisplayOctaveToken = nil
            let printObjectToken = attributeDict["print-object"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            state.noteIsPrintObjectVisible = printObjectToken != "no" &&
                printObjectToken != "false" && printObjectToken != "0"
            state.noteIsChord = false
            state.noteIsGrace = false
            state.noteIsCue = false
            state.noteStep = nil
            state.noteAlter = nil
            state.noteAlterToken = nil
            state.noteAccidentalToken = nil
            state.noteOctave = nil
            state.noteDuration = nil
            state.noteDurationUnits = nil
            state.noteDurationToken = nil
            state.noteDurationReference = nil
            state.noteDurationDivisions = nil
            state.noteNoteheadToken = nil
            state.noteheadAttributes = [:]
            state.noteheadTextRuns = []
            state.noteLyrics = []
            state.noteheadTextRunAttributes = [:]
            state.accidentalAttributes = [:]
            state.noteHasAccidental = false
            state.noteType = nil
            state.noteTypeToken = nil
            state.noteTypeSizeToken = nil
            state.noteDotAttributes = []
            state.isInTimeModification = false
            state.noteTimeModificationActualNotes = nil
            state.noteTimeModificationActualNotesToken = nil
            state.noteTimeModificationNormalNotes = nil
            state.noteTimeModificationNormalNotesToken = nil
            state.noteTimeModificationNormalType = nil
            state.noteTimeModificationNormalDotCount = 0
            state.noteStaff = nil
            state.noteVoice = nil
            state.noteVoiceToken = nil
            state.noteTies = []
            state.noteSlurs = []
            state.noteTuplets = []
            state.nextNoteNotationSourceOrdinal = 0
            state.noteStem = .unspecified
            state.noteStemAttributes = [:]
            state.noteBeams = []
            state.currentBeamAttributes = [:]
            state.notePerformance = .init(
                attack: notePerformanceQuantity(attributeDict["attack"]),
                release: notePerformanceQuantity(attributeDict["release"]),
                dynamics: attributeDict["dynamics"].map(MusicXMLScalar.init))
            state.isInNoteArticulations = false
            state.noteArticulations = []
            state.noteNotationEditorial = [:]
            state.noteArticulationAppearances = []
            state.noteFermatas = []
            state.currentFermataAttributes = nil
            state.noteNotationsVisible = true
            state.noteArpeggiates = []
            state.noteNonArpeggiates = []
            state.notePerformanceNotations = []
            state.currentPerformanceNotationIndexByElement = [:]
            state.isInNoteNotations = false
            state.isInNoteOrnaments = false
            state.currentOrnamentSourceOrdinal = nil
            state.noteFingerings = []
            state.currentFingeringIndex = nil
            state.isInTechnical = false
        case "notations":
            if state.isInNote {
                state.isInNoteNotations = true
                state.noteNotationsVisible = attributeDict["print-object"] != "no"
            }
        case "ornaments":
            if state.isInNote {
                state.isInNoteOrnaments = true
                state.currentOrnamentSourceOrdinal = nil
            }
        case "accidental-mark":
            if state.isInNote, let parent = state.elementPath.dropLast().last,
               parent == "ornaments" || parent == "notations" {
                recordPerformanceNotation(elementName: elementName, attributes: attributeDict)
            }
        case "slur":
            recordSlur(attributes: attributeDict)
        case "tuplet":
            recordTuplet(attributes: attributeDict)
        case "tuplet-number", "tuplet-type", "tuplet-dot":
            updateTupletPortion(elementName: elementName, attributes: attributeDict)
        case "trill-mark", "mordent", "inverted-mordent", "turn", "inverted-turn",
             "tremolo", "glissando", "slide", "breath-mark", "caesura", "other-notation":
            recordPerformanceNotation(elementName: elementName, attributes: attributeDict)
        case "technical":
            if state.isInNote {
                state.isInTechnical = true
            }
        case "fingering":
            recordFingering(attributes: attributeDict)
        case "fermata" where state.isInNote || state.isInDirection:
            state.currentFermataAttributes = attributeDict
        case "non-arpeggiate":
            recordNonArpeggiate(attributes: attributeDict)
        case "arpeggiate":
            recordArpeggiate(attributes: attributeDict)
        case "cue" where state.isInNote && state.elementPath.suffix(2) == ["note", "cue"]:
            state.noteIsCue = true
        case "type" where state.isInNote && state.elementPath.suffix(2) == ["note", "type"]:
            state.noteTypeSizeToken = attributeDict["size"]
        case "grace":
            if state.isInNote {
                state.noteIsGrace = true
                let slash = attributeDict["slash"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                state.notePerformance.grace = .init(
                    slash: slash == "yes" || slash == "true" || slash == "1",
                    stealTimePrevious: attributeDict["steal-time-previous"].map(MusicXMLScalar.init),
                    stealTimeFollowing: attributeDict["steal-time-following"].map(MusicXMLScalar.init),
                    makeTime: notePerformanceQuantity(attributeDict["make-time"]))
            }
        case "stem" where state.isInNote && state.elementPath.suffix(2) == ["note", "stem"]:
            state.noteStemAttributes = attributeDict
        case "dot" where state.isInNote && state.elementPath.suffix(2) == ["note", "dot"]:
            state.noteDotAttributes.append(attributeDict)
        case "time-modification":
            if state.isInNote {
                state.isInTimeModification = true
                state.noteTimeModificationActualNotes = nil
            state.noteTimeModificationActualNotesToken = nil
                state.noteTimeModificationNormalNotes = nil
            state.noteTimeModificationNormalNotesToken = nil
                state.noteTimeModificationNormalType = nil
                state.noteTimeModificationNormalDotCount = 0
            }
        case "normal-dot":
            if state.isInNote, state.isInTimeModification {
                state.noteTimeModificationNormalDotCount += 1
            }
        case "display-text", "accidental-text":
            if state.isInNote, state.elementPath.suffix(3) == ["note", "notehead-text", elementName] {
                state.noteheadTextRunAttributes = attributeDict
            }
        case "notehead" where state.isInNote:
            state.noteheadAttributes = attributeDict
        case "accidental" where state.isInNote:
            state.accidentalAttributes = attributeDict
            state.noteHasAccidental = true
        case "beam":
            if state.isInNote {
                state.currentBeamAttributes = attributeDict
            }
        case "rest":
            if state.isInNote {
                state.noteIsRest = true
                state.noteIsMeasureRest = attributeDict["measure"]?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased() == "yes"
            }
        case "chord":
            if state.isInNote {
                state.noteIsChord = true
            }
        case "tie":
            recordTie(sourceElement: .sound, attributes: attributeDict)
        case "tied":
            recordTie(sourceElement: .notation, attributes: attributeDict)
        case "articulations":
            if state.isInNote {
                state.isInNoteArticulations = true
            }
        default:
            recordDirectionDynamicsMarkIfPresent(elementName: elementName)
            if state.isInNoteArticulations {
                let rawName = elementName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if state.elementPath.dropLast().last == "articulations" {
                    state.noteArticulationAppearances.append(.init(rawElementToken: rawName,
                        attributes: attributeDict,
                        isPrintObjectVisible: state.noteIsPrintObjectVisible && state.noteNotationsVisible,
                        textToken: nil, editorial: state.editorial.editorial(for: "notations")))
                }
                if let articulation = MusicXMLArticulation(rawValue: rawName),
                   state.editorial.editorial(for: "notations")?.isReference != true {
                    state.noteArticulations.insert(articulation)
                }
            }
            if shouldRecordUnsupportedOrnament(elementName: elementName) {
                recordPerformanceNotation(elementName: elementName, attributes: attributeDict)
            }
        }
    }

    func handleEndElement(_ elementName: String, text: String) {
        finalizePerformanceNotationText(elementName: elementName, text: text)
        if state.isInNoteArticulations, state.elementPath.dropLast().last == "articulations",
           let index = state.noteArticulationAppearances.indices.last,
           state.noteArticulationAppearances[index].rawElementToken == elementName {
            let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
            state.noteArticulationAppearances[index].textToken = token.isEmpty ? nil : token
        }
        switch elementName {
        case "tuplet-number", "tuplet-type", "tuplet-dot":
            updateTupletPortion(elementName: elementName, text: text)
        case "work-title" where state.elementPath == ["score-partwise", "work", "work-title"]:
            state.workTitle = normalizedMetadataToken(text)
        case "movement-title" where state.elementPath == ["score-partwise", "movement-title"]:
            state.movementTitle = normalizedMetadataToken(text)
        case "creator":
            if state.currentCreatorIsComposer, let composer = normalizedMetadataToken(text) {
                state.composers.append(composer)
            }
            state.currentCreatorIsComposer = false
        case "instrument-name" where state.currentScoreInstrumentMetadata != nil:
            state.currentScoreInstrumentMetadata?.name = normalizedMetadataToken(text)
        case "midi-channel" where state.currentMIDIInstrumentMetadata != nil:
            state.currentMIDIInstrumentMetadata?.channel = Int(text)
        case "midi-program" where state.currentMIDIInstrumentMetadata != nil:
            state.currentMIDIInstrumentMetadata?.program = Int(text)
        case "midi-bank" where state.currentMIDIInstrumentMetadata != nil:
            state.currentMIDIInstrumentMetadata?.bank = Int(text)
        case "score-instrument" where state.currentScoreInstrumentMetadata != nil:
            if let instrument = state.currentScoreInstrumentMetadata {
                state.currentScorePartMetadata?.scoreInstruments.append(instrument)
            }
            state.currentScoreInstrumentMetadata = nil
        case "midi-instrument" where state.currentMIDIInstrumentMetadata != nil:
            if let instrument = state.currentMIDIInstrumentMetadata {
                state.currentScorePartMetadata?.midiInstruments.append(instrument)
            }
            state.currentMIDIInstrumentMetadata = nil
        case "score-part" where state.currentScorePartMetadata != nil:
            if let metadata = state.currentScorePartMetadata {
                state.partMetadataByID[metadata.partID] = metadata
                state.partMetadataOrder.append(metadata.partID)
            }
            state.currentScorePartMetadata = nil
            state.currentScoreInstrumentMetadata = nil
            state.currentMIDIInstrumentMetadata = nil
        case "part-list":
            state.isInPartList = false
        case "divisions" where state.isInAttributes:
            let previous = currentDivisions
            let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
            let value = Int(text)
            if let value, value > 0 {
                state.partDivisions[state.currentPartID] = value
                state.partDivisionDeclarations[state.currentPartID] = .init(
                    unitsPerQuarter: value, lexicalValue: state.elementText,
                    sourceReference: state.currentSourceReference)
            }
            state.timeDeclarations.append(.init(kind: .divisions, partID: state.currentPartID,
                sourceMeasureIndex: state.currentMeasureIndex, lexicalValue: state.elementText,
                integerValue: value, divisions: previous, tickBefore: tick, tickAfter: tick,
                projectedTicks: nil, sourceReference: state.currentSourceReference))
        case "beats" where state.isInTime:
            if let groups = parseMeterBeatGroups(text) {
                state.currentMeterSignature.beatGroups.append(groups)
            }
        case "beat-type" where state.isInTime:
            if let beatType = Int(text), beatType > 0 {
                state.currentMeterSignature.beatTypes.append(beatType)
            }
        case "time-relation" where state.isInInterchangeableMeter:
            state.timeRelationToken = normalizedMetadataToken(text)
        case "interchangeable" where state.isInInterchangeableMeter:
            state.isInInterchangeableMeter = false
        case "senza-misura" where state.isInTime:
            state.timeSenzaMisuraText = text
        case "time" where state.isInTime:
            let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
            if let meter = makeCurrentMeter() {
                state.timeSignatureEvents.append(
                    MusicXMLTimeSignatureEvent(
                        tick: tick,
                        meter: meter,
                        scope: MusicXMLScope(
                            partID: state.currentPartID,
                            staff: normalizedMetadataToken(state.timeAttributes["number"]).flatMap(Int.init),
                            voice: nil
                        )
                    )
                )
            }
            state.isInTime = false
        case "cancel" where state.isInKey:
            state.keyCancellationFifths = Int(text)
        case "key-octave" where state.isInKey:
            if let number = normalizedMetadataToken(state.keyOctaveAttributes["number"]).flatMap(Int.init),
               number > 0, let octave = Int(text), (0...9).contains(octave) {
                state.keyOctaves.append(.init(number: number, octave: octave,
                    cancelToken: normalizedMetadataToken(state.keyOctaveAttributes["cancel"])))
            }
        case "fifths" where state.isInKey:
            state.sawKeyFifths = true
            state.keyFifths = Int(text)
        case "key-step" where state.isInKey:
            if let previous = state.keyAlteration?.fact {
                state.keyAlterations.append(previous)
            }
            state.keyAlteration = .init(step: text.trimmingCharacters(in: .whitespacesAndNewlines))
        case "key-alter" where state.isInKey:
            state.keyAlteration?.alter = Double(text)
        case "key-accidental" where state.isInKey:
            state.keyAlteration?.accidentalToken = normalizedMetadataToken(text)
        case "mode" where state.isInKey:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            state.keyModeToken = trimmed.isEmpty ? nil : trimmed
        case "key" where state.isInKey:
            if let alteration = state.keyAlteration?.fact {
                state.keyAlterations.append(alteration)
            }
            let octaves = state.keyOctaves.filter { $0.cancelToken != "yes" }
            let signature: MusicXMLKeySignature?
            if let fifths = state.keyFifths {
                signature = .init(fifths: fifths, modeToken: state.keyModeToken,
                    attributes: state.keyAttributes, octaves: octaves,
                    editorial: state.editorial.editorial(for: "attributes"))
            } else if !state.sawKeyFifths && (state.keyAlteration == nil || !state.keyAlterations.isEmpty) {
                // The schema permits a non-traditional key with zero alterations.
                signature = .init(alterations: state.keyAlterations, attributes: state.keyAttributes, octaves: octaves,
                    editorial: state.editorial.editorial(for: "attributes"))
            } else {
                signature = nil
            }
            if let signature {
                let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
                state.keySignatureEvents.append(
                    MusicXMLKeySignatureEvent(
                        tick: tick,
                        signature: signature,
                        cancellation: state.keyCancellationFifths.map { fifths in
                            .init(fifths: fifths, locationToken: state.keyCancellationLocationToken,
                                octaves: state.keyOctaves.filter { $0.cancelToken == "yes" })
                        },
                        scope: MusicXMLScope(
                            partID: state.currentPartID,
                            staff: normalizedMetadataToken(state.keyAttributes["number"]).flatMap(Int.init),
                            voice: nil
                        )
                    )
                )
            }
            state.isInKey = false
        case "diatonic" where state.isInTranspose:
            state.transposeDiatonic = Int(text)
        case "chromatic" where state.isInTranspose:
            state.transposeChromatic = Int(text)
        case "octave-change" where state.isInTranspose:
            state.transposeOctaveChange = Int(text)
        case "double" where state.isInTranspose:
            state.transposeIsDouble = true
        case "transpose" where state.isInTranspose:
            if let chromatic = state.transposeChromatic {
                let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
                state.transposeEvents.append(
                    MusicXMLTransposeEvent(
                        tick: tick,
                        diatonic: state.transposeDiatonic,
                        chromatic: chromatic,
                        octaveChange: state.transposeOctaveChange ?? 0,
                        isDouble: state.transposeIsDouble,
                        scope: MusicXMLScope(partID: state.currentPartID, staff: nil, voice: nil)
                    )
                )
            }
            state.isInTranspose = false
        case "sign" where state.isInClef:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            state.clefSignToken = trimmed.isEmpty ? nil : trimmed
        case "line" where state.isInClef:
            state.clefLine = Int(text)
        case "clef-octave-change" where state.isInClef:
            state.clefOctaveChange = Int(text)
        case "clef" where state.isInClef:
            if state.clefSignToken != nil {
                let tick = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
                let numberToken = state.clefNumberToken?.trimmingCharacters(in: .whitespacesAndNewlines)
                let staff = numberToken.flatMap(Int.init)
                state.clefEvents.append(
                    MusicXMLClefEvent(
                        tick: tick,
                        signToken: state.clefSignToken,
                        line: state.clefLine,
                        octaveChange: state.clefOctaveChange,
                        numberToken: numberToken?.isEmpty == true ? nil : numberToken,
                        scope: MusicXMLScope(partID: state.currentPartID, staff: staff, voice: nil),
                        attributes: state.clefAttributes,
                        editorial: state.editorial.editorial(for: "attributes")
                    )
                )
            }
            state.isInClef = false
        case "beat-unit" where state.isInDirectionTypeMetronome:
            state.metronomeBeatUnit = text
        case "beat-unit-dot" where state.isInDirectionTypeMetronome:
            state.metronomeBeatUnitDotCount += 1
        case "per-minute" where state.isInDirectionTypeMetronome:
            state.metronomePerMinute = Double(text)
        case "metronome":
            finalizeMetronomeTempoIfNeeded()
            state.isInDirectionTypeMetronome = false
        case "dynamics":
            state.isInDirectionTypeDynamics = false
        case "words" where state.isInDirection:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.isEmpty == false else { break }
            state.wordsEvents.append(
                MusicXMLWordsEvent(
                    sourceID: state.currentDirectionSourceID,
                    tick: currentDirectionEventTick(),
                    text: trimmed,
                    scope: MusicXMLScope(
                        partID: state.currentPartID,
                        staff: state.currentDirectionStaff,
                        voice: nil
                    ),
                    placementToken: state.currentDirectionPlacementToken
                )
            )
        case "offset":
            if let rawOffset = Double(text), rawOffset.isFinite {
                if state.isInSound {
                    applySoundOffset(rawOffset)
                } else if state.isInDirection {
                    state.currentDirectionWrittenOffsetTicks = state.directionOffsetResolver.offsetTicks(
                        rawDivisions: rawOffset,
                        divisions: state.partDivisions[state.currentPartID]
                    ) ?? 0
                    if state.currentDirectionOffsetAffectsSound {
                        applyDirectionOffset(rawOffset)
                    }
                }
            }
        case "fermata":
            if let attributes = state.currentFermataAttributes {
                let appearance = MusicXMLFermataAppearance(
                    shapeToken: text,
                    attributes: attributes,
                    isPrintObjectVisible: !state.isInNote ||
                        (state.noteIsPrintObjectVisible && state.noteNotationsVisible)
                )
                if state.isInNote {
                    state.noteFermatas.append((appearance, state.editorial.editorial(for: "notations")))
                } else if state.isInDirection {
                    recordDirectionFermataEvent(appearance: appearance)
                }
                state.currentFermataAttributes = nil
            }
        case "technical" where state.isInNote:
            state.isInTechnical = false
        case "fingering" where state.isInNote && state.isInTechnical:
            finalizeFingering(text: text)
        case "duration":
            let units = Int(text)
            let divisions = currentDivisions
            let before = state.partTick[state.currentPartID] ?? state.currentMeasureStartTick
            var projection: Int?
            let kind: MusicXMLTimeDeclaration.Kind? = state.isInNote ? .noteDuration
                : state.isInBackup ? .backup : state.isInForward ? .forward : nil
            if state.isInNote {
                state.noteDurationUnits = units
                state.noteDurationToken = state.elementText
                state.noteDurationReference = state.currentSourceReference
                state.noteDurationDivisions = divisions
            }
            if let units, units >= 0 {
                let normalizedDuration = normalizeDuration(units)
                projection = normalizedDuration
                if state.isInNote {
                    state.noteDuration = normalizedDuration
                } else if state.isInBackup {
                    moveCurrentTick(by: -normalizedDuration)
                } else if state.isInForward {
                    moveCurrentTick(by: normalizedDuration)
                }
            }
            if let kind {
                state.timeDeclarations.append(.init(kind: kind, partID: state.currentPartID,
                    sourceMeasureIndex: state.currentMeasureIndex, lexicalValue: state.elementText,
                    integerValue: units, divisions: divisions, tickBefore: before,
                    tickAfter: state.partTick[state.currentPartID] ?? state.currentMeasureStartTick,
                    projectedTicks: projection, sourceReference: state.currentSourceReference))
            }
        case "type" where state.isInNote && state.elementPath.suffix(2) == ["note", "type"]:
            state.noteType = text
            state.noteTypeToken = state.elementText
        case "display-text", "accidental-text":
            if state.isInNote, state.elementPath.suffix(3) == ["note", "notehead-text", elementName],
               let kind = MusicXMLNoteheadTextRun.Kind(rawValue: elementName) {
                state.noteheadTextRuns.append(.init(kind: kind, text: state.elementText,
                    style: .init(attributes: state.noteheadTextRunAttributes),
                    accidental: kind == .accidentalText
                        ? MusicXMLAccidental(token: state.elementText, attributes: state.noteheadTextRunAttributes) : nil))
                state.noteheadTextRunAttributes = [:]
            }
        case "notehead" where state.isInNote:
            state.noteNoteheadToken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "actual-notes" where state.isInNote && state.isInTimeModification:
            state.noteTimeModificationActualNotes = Int(text)
            state.noteTimeModificationActualNotesToken = state.elementText
        case "normal-notes" where state.isInNote && state.isInTimeModification:
            state.noteTimeModificationNormalNotes = Int(text)
            state.noteTimeModificationNormalNotesToken = state.elementText
        case "normal-type" where state.isInNote && state.isInTimeModification:
            state.noteTimeModificationNormalType = text
        case "time-modification":
            if state.isInNote {
                state.isInTimeModification = false
            }
        case "articulations":
            if state.isInNote {
                state.isInNoteArticulations = false
            }
        case "ornaments":
            if state.isInNote {
                state.isInNoteOrnaments = false
                state.currentOrnamentSourceOrdinal = nil
            }
        case "notations":
            if state.isInNote {
                state.isInNoteNotations = false
                state.noteNotationsVisible = true
            }
        case "display-step" where state.isInNote && state.noteIsRest:
            state.restDisplayStepToken = text
        case "display-octave" where state.isInNote && state.noteIsRest:
            state.restDisplayOctaveToken = text
        case "step" where state.isInNote:
            state.noteStep = text
        case "alter" where state.isInNote:
            state.noteAlter = Double(text)
            state.noteAlterToken = state.elementText
        case "accidental" where state.isInNote:
            let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
            state.noteAccidentalToken = token.isEmpty ? nil : token
        case "octave" where state.isInNote:
            state.noteOctave = Int(text)
        case "staff" where state.isInNote:
            state.noteStaff = Int(text)
        case "staff" where state.isInDirection:
            state.currentDirectionStaff = Int(text)
            if let staff = state.currentDirectionStaff {
                if var tempoEvents = state.rawTempoEventsByPart[state.currentPartID] {
                    for i in tempoEvents.indices
                        where tempoEvents[i].sourceID == state.currentDirectionSourceID && tempoEvents[i].staff == nil
                    {
                        tempoEvents[i] = MusicXMLParserDelegateState.RawTempoEvent(
                            sourceID: tempoEvents[i].sourceID,
                            partID: tempoEvents[i].partID,
                            tick: tempoEvents[i].tick,
                            quarterBPM: tempoEvents[i].quarterBPM,
                            source: tempoEvents[i].source,
                            staff: staff,
                            placementToken: tempoEvents[i].placementToken,
                            notationBeatUnitToken: tempoEvents[i].notationBeatUnitToken,
                            notationBeatUnitDotCount: tempoEvents[i].notationBeatUnitDotCount,
                            notationPerMinute: tempoEvents[i].notationPerMinute
                        )
                    }
                    state.rawTempoEventsByPart[state.currentPartID] = tempoEvents
                }
                for i in state.pedalEvents.indices
                    where state.pedalEvents[i].sourceID == state.currentDirectionSourceID
                    && state.pedalEvents[i].staff == nil
                {
                    let event = state.pedalEvents[i]
                    state.pedalEvents[i] = MusicXMLPedalEvent(
                        sourceID: event.sourceID,
                        performedOccurrenceIndex: event.performedOccurrenceIndex,
                        partID: event.partID,
                        measureNumber: event.measureNumber,
                        tick: event.tick,
                        kind: event.kind,
                        controller: event.controller,
                        value: event.value,
                        timeOnlyPasses: event.timeOnlyPasses,
                        staff: staff,
                        placementToken: event.placementToken
                    )
                }
                for i in state.dynamicEvents.indices
                    where state.dynamicEvents[i].sourceID == state.currentDirectionSourceID
                    && state.dynamicEvents[i].scope.staff == nil
                {
                    state.dynamicEvents[i] = MusicXMLDynamicEvent(
                        sourceID: state.dynamicEvents[i].sourceID,
                        tick: state.dynamicEvents[i].tick,
                        value: state.dynamicEvents[i].value,
                        scope: MusicXMLScope(
                            partID: state.dynamicEvents[i].scope.partID,
                            staff: staff,
                            voice: state.dynamicEvents[i].scope.voice
                        ),
                        source: state.dynamicEvents[i].source,
                        markToken: state.dynamicEvents[i].markToken,
                        placementToken: state.dynamicEvents[i].placementToken
                    )
                }
                for i in state.fermataEvents.indices
                    where state.fermataEvents[i].sourceID == state.currentDirectionSourceID
                    && state.fermataEvents[i].scope.staff == nil
                {
                    state.fermataEvents[i] = MusicXMLFermataEvent(
                        sourceID: state.fermataEvents[i].sourceID,
                        tick: state.fermataEvents[i].tick,
                        scope: MusicXMLScope(
                            partID: state.fermataEvents[i].scope.partID,
                            staff: staff,
                            voice: state.fermataEvents[i].scope.voice
                        ),
                        source: state.fermataEvents[i].source,
                        placementToken: state.fermataEvents[i].placementToken,
                        sourceNoteID: state.fermataEvents[i].sourceNoteID,
                        sourceElementOrdinal: state.fermataEvents[i].sourceElementOrdinal,
                        appearance: state.fermataEvents[i].appearance
                    )
                }
                for i in state.wordsEvents.indices
                    where state.wordsEvents[i].sourceID == state.currentDirectionSourceID
                    && state.wordsEvents[i].scope.staff == nil
                {
                    state.wordsEvents[i] = MusicXMLWordsEvent(
                        sourceID: state.wordsEvents[i].sourceID,
                        tick: state.wordsEvents[i].tick,
                        text: state.wordsEvents[i].text,
                        scope: MusicXMLScope(
                            partID: state.wordsEvents[i].scope.partID,
                            staff: staff,
                            voice: state.wordsEvents[i].scope.voice
                        ),
                        placementToken: state.wordsEvents[i].placementToken
                    )
                }
            }
        case "stem" where state.isInNote:
            state.noteStem = MusicXMLStem(sourceToken: text)
        case "beam" where state.isInNote:
            state.noteBeams.append(MusicXMLBeam(
                numberToken: normalizedMetadataToken(state.currentBeamAttributes["number"]),
                value: MusicXMLBeamValue(sourceToken: text),
                repeaterToken: normalizedMetadataToken(state.currentBeamAttributes["repeater"]),
                fanToken: normalizedMetadataToken(state.currentBeamAttributes["fan"]),
                colorToken: state.currentBeamAttributes["color"],
                idToken: state.currentBeamAttributes["id"]
            ))
            state.currentBeamAttributes = [:]
        case "voice" where state.isInNote:
            state.noteVoice = Int(text)
            state.noteVoiceToken = normalizedMetadataToken(text)
        case "voice" where state.isInDirection:
            state.currentDirectionVoiceToken = normalizedMetadataToken(text)
        case "note":
            finalizeNote()
            state.isInNote = false
            state.isInTechnical = false
            state.isInNoteNotations = false
            state.isInNoteOrnaments = false
            state.currentPerformanceNotationIndexByElement = [:]
        case "attributes":
            finalizeEditorialAttributes()
            state.isInAttributes = false
            state.isInTime = false
            state.isInKey = false
            state.isInClef = false
            state.isInTranspose = false
        case "direction":
            finalizeWedgeEvents()
            finalizeWrittenDirections()
            finalizeEditorialDirection()
            state.pendingWedgeAttributes = []
            state.currentDirectionVoiceToken = nil
            state.currentDirectionWrittenOffsetTicks = 0
            state.isInDirection = false
            state.currentDirectionOffsetTicks = 0
            state.currentDirectionOffsetAffectsSound = false
            state.currentDirectionStaff = nil
            state.currentDirectionPlacementToken = nil
            state.currentDirectionSourceID = nil
            state.isInDirectionTypeDynamics = false
        case "sound":
            state.isInSound = false
            state.currentSoundBaseTick = 0
            state.currentSoundEventStartIndices = MusicXMLSoundEventStartIndices()
            state.currentSoundSourceID = nil
        case "barline":
            state.isInBarline = false
        case "backup":
            state.isInBackup = false
        case "forward":
            state.isInForward = false
        case "measure":
            let endTick = state.partMeasureMaxTick[state.currentPartID] ?? state.currentMeasureStartTick
            state.measures.append(
                MusicXMLMeasure(
                    partID: state.currentPartID,
                    measureNumber: state.currentMeasureNumber,
                    sourceMeasureIndex: state.currentMeasureIndex,
                    sourceMeasureNumberToken: state.currentMeasureNumberToken,
                    occurrenceIndex: max(0, state.currentMeasureIndex - 1),
                    startTick: state.currentMeasureStartTick,
                    endTick: endTick,
                    sourceReference: state.currentMeasureSourceReference
                )
            )
            state.partTick[state.currentPartID] = max(endTick, state.partTick[state.currentPartID] ?? 0)
        default:
            break
        }
    }

    func normalizedMetadataToken(_ raw: String?) -> String? {
        let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }
}
