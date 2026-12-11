import Foundation
import MusicXML
import MusicCore

extension ScoreNotationProjection {
    public init(
        plan: ScorePerformancePlan,
        sourceScore: MusicXMLScore,
        performedScore: MusicXMLScore? = nil,
        instruments: [MusicXMLLogicalInstrument] = []
    ) {
        let performedScore = performedScore ?? sourceScore
        let sourceAttributeTimeline = ScoreAttributeTimeline(
            timeSignatureEvents: sourceScore.timeSignatureEvents,
            keySignatureEvents: sourceScore.keySignatureEvents,
            clefEvents: sourceScore.clefEvents
        )
        let performedAttributeTimeline = ScoreAttributeTimeline(
            timeSignatureEvents: performedScore.timeSignatureEvents,
            keySignatureEvents: performedScore.keySignatureEvents,
            clefEvents: performedScore.clefEvents
        )
        let grandStaffRoles = Dictionary(
            instruments
                .flatMap(\.grandStaffPartAssignments)
                .map { ($0.partID, $0.role) },
            uniquingKeysWith: { first, _ in first }
        )
        let canonicalSources = Self.canonicalSources(from: sourceScore.notes)
        let beamFactsBySourceID = Self.beamFactsBySourceID(from: canonicalSources)
        let fallbacks = Self.fallbacks(from: canonicalSources) + sourceScore.fermataEvents.compactMap { event in
            guard let sourceID = event.sourceNoteID,
                  let appearance = event.appearance,
                  !appearance.isRenderable else { return nil }
            return Fallback(sourceID: sourceID, kind: .mark, sourceKindToken: "fermata",
                            reason: .unsupportedPerformanceNotation, placeholderPolicy: .omit)
        }
        let marks = Self.marks(
            from: performedScore,
            structuralSourceScore: sourceScore,
            performedMeasures: performedScore.measures,
            grandStaffRoles: grandStaffRoles
        )
        let attributeChanges = Self.attributeChanges(
            from: performedScore,
            timeline: performedAttributeTimeline,
            after: canonicalSources.map(\.note.tick).min() ?? 0,
            grandStaffRoles: grandStaffRoles
        )
        let sourceNotes = canonicalSources.map { canonical in
            let note = canonical.note
            let sourceID = canonical.sourceID
            return SourceNote(
                id: sourceID,
                chordID: canonical.chordID,
                writtenOnTick: note.tick,
                writtenDurationTicks: note.durationTicks,
                writtenPitch: note.writtenPitch,
                writtenRhythm: note.writtenRhythm,
                noteheadToken: note.noteheadToken,
                appearance: note.appearance,
                isRest: note.isRest,
                isMeasureRest: note.isMeasureRest,
                isPrintObjectVisible: note.isPrintObjectVisible,
                staff: Self.displayStaff(
                    sourceStaff: note.staff ?? 1,
                    partID: note.partID,
                    grandStaffRoles: grandStaffRoles
                ),
                voice: note.voice ?? 1,
                isGrace: note.isGrace,
                isCue: note.isCue,
                graceSlash: note.graceSlash,
                ties: note.ties,
                slurs: note.slurs,
                tuplets: note.tuplets,
                stem: note.stem,
                beams: beamFactsBySourceID[sourceID] ?? [],
                articulations: note.articulations,
                arpeggiates: note.arpeggiates,
                performanceNotations: note.performanceNotations,
                fingerings: note.fingerings,
                keySignature: Self.keySignatureFact(for: note, in: sourceAttributeTimeline),
                meter: sourceAttributeTimeline.meter(
                    atTick: note.tick,
                    partID: note.partID,
                    staffNumber: note.staff ?? 1
                ),
                clef: Self.clefFact(for: note, in: sourceAttributeTimeline),
                transpose: Self.transposeFact(for: note, in: sourceScore),
                octaveShifts: Self.octaveShiftFacts(for: note, in: sourceScore)
            )
        }
        let sourceNotesByID = Dictionary(uniqueKeysWithValues: sourceNotes.map { ($0.id, $0) })
        let scoreNotesByPerformedID = Dictionary(uniqueKeysWithValues: performedScore.notes.compactMap { note in
            note.performedID.map { ($0, note) }
        })
        var occurrencesByID: [ScoreNoteOccurrenceID: PerformedOccurrence] = [:]

        for event in plan.noteEvents {
            for performedNoteID in event.contributingPerformedNoteIDs {
                let sourceNoteID = performedNoteID.sourceID
                guard sourceNotesByID[sourceNoteID] != nil else {
                    continue
                }
                let writtenOnTick = scoreNotesByPerformedID[performedNoteID]?.tick ?? event.writtenOnTick
                if let existing = occurrencesByID[performedNoteID] {
                    let eventIDs = existing.performanceEventIDs.contains(event.id)
                        ? existing.performanceEventIDs
                        : existing.performanceEventIDs + [event.id]
                    occurrencesByID[performedNoteID] = PerformedOccurrence(
                        id: existing.id,
                        sourceNoteID: existing.sourceNoteID,
                        performanceEventIDs: eventIDs,
                        writtenOnTick: min(existing.writtenOnTick, writtenOnTick),
                        handAssignment: existing.handAssignment
                    )
                } else {
                    occurrencesByID[performedNoteID] = PerformedOccurrence(
                        id: performedNoteID,
                        sourceNoteID: sourceNoteID,
                        performanceEventIDs: [event.id],
                        writtenOnTick: writtenOnTick,
                        handAssignment: event.handAssignment
                    )
                }
            }
        }
        for note in performedScore.notes {
            guard let sourceID = note.sourceID,
                  let performedID = note.performedID,
                  occurrencesByID[performedID] == nil
            else {
                continue
            }
            occurrencesByID[performedID] = PerformedOccurrence(
                id: performedID,
                sourceNoteID: sourceID,
                performanceEventIDs: [],
                writtenOnTick: note.tick,
                handAssignment: .unknown
            )
        }
        let performedOccurrences = occurrencesByID.values.sorted { lhs, rhs in
            if lhs.writtenOnTick != rhs.writtenOnTick { return lhs.writtenOnTick < rhs.writtenOnTick }
            return lhs.id.description < rhs.id.description
        }
        self.init(
            sourceNotes: sourceNotes,
            performedOccurrences: performedOccurrences,
            marks: marks,
            wedgeEndpoints: performedScore.wedgeEvents.map { endpoint in
                WedgeEndpoint(
                    source: endpoint,
                    staff: Self.displayStaff(
                        sourceStaff: endpoint.scope.staff,
                        partID: endpoint.scope.partID,
                        grandStaffRoles: grandStaffRoles
                    )
                )
            },
            attributeChanges: attributeChanges,
            fallbacks: fallbacks
        )
    }

    private static func marks(
        from score: MusicXMLScore,
        structuralSourceScore: MusicXMLScore,
        performedMeasures: [ScoreMeasureSpan],
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) -> [Mark] {
        var marks: [Mark] = []
        func projectedStaff(_ scope: ScoreEventScope) -> Int? {
            displayStaff(
                sourceStaff: scope.staff,
                partID: scope.partID,
                grandStaffRoles: grandStaffRoles
            )
        }
        marks.append(contentsOf: score.dynamicEvents.enumerated().compactMap { index, event in
            guard event.source == .directionDynamics else { return nil }
            return Mark(
                id: event.performedID?.description ?? "dynamic-\(event.tick)-\(index)",
                tick: event.tick,
                staff: projectedStaff(event.scope),
                voice: event.scope.voice,
                kind: .dynamic,
                text: event.markToken ?? dynamicText(velocity: event.velocity),
                placementToken: event.placementToken
            )
        })
        marks.append(contentsOf: score.tempoEvents.enumerated().compactMap { index, event in
            guard let text = tempoNotationText(event) else { return nil }
            return Mark(
                id: event.performedID?.description ?? "tempo-\(event.tick)-\(index)",
                tick: event.tick,
                staff: projectedStaff(event.scope),
                voice: event.scope.voice,
                kind: .tempo,
                text: text,
                placementToken: event.placementToken
            )
        })
        marks.append(contentsOf: score.wordsEvents.enumerated().map { index, event in
            Mark(
                id: event.performedID?.description ?? "words-\(event.tick)-\(index)",
                tick: event.tick,
                staff: projectedStaff(event.scope),
                voice: event.scope.voice,
                kind: .text,
                text: event.text,
                placementToken: event.placementToken
            )
        })
        var seenPedalMarkIDs: Set<String> = []
        for event in score.pedalEvents where event.controller == .damper {
            let kind: Mark.Kind = switch event.kind {
            case .start: .pedalStart
            case .stop: .pedalStop
            case .change: .pedalChange
            case .continue: .pedalContinue
            }
            let kindToken = switch kind {
            case .pedalStart: "start"
            case .pedalStop: "stop"
            case .pedalChange: "change"
            case .pedalContinue: "continue"
            default: "unknown"
            }
            let id = event.performedID?.description
                ?? "pedal-\(event.tick)-\(event.staff ?? 0)-\(kindToken)"
            // 回放将踏板变化展开为关闭/开启；记谱为每个源方向只保留一个标记。
            guard seenPedalMarkIDs.insert(id).inserted else { continue }
            marks.append(Mark(
                id: id,
                tick: event.tick,
                staff: displayStaff(
                    sourceStaff: event.staff,
                    partID: event.partID,
                    grandStaffRoles: grandStaffRoles
                ),
                voice: nil,
                kind: kind,
                text: nil,
                placementToken: event.placementToken
            ))
        }
        marks.append(contentsOf: score.fermataEvents.enumerated().map { index, event in
            let attachedNoteID = event.sourceNoteID.map {
                ScoreNoteOccurrenceID(sourceID: $0, occurrenceIndex: event.performedOccurrenceIndex)
            }
            let id = attachedNoteID.map { "fermata:\($0.description):\(event.sourceElementOrdinal)" }
                ?? event.performedID.map {
                    event.sourceElementOrdinal == 0 ? $0.description : "\($0.description):fermata:\(event.sourceElementOrdinal)"
                }
                ?? "fermata-\(event.tick)-\(index)"
            return Mark(
                id: id,
                tick: event.tick,
                staff: projectedStaff(event.scope),
                voice: event.scope.voice,
                kind: .fermata,
                text: nil,
                placementToken: event.placementToken,
                fermataAppearance: event.appearance,
                attachedNoteID: attachedNoteID
            )
        })
        for (index, directive) in structuralSourceScore.repeatDirectives.enumerated() {
            guard let sourceMeasure = structuralSourceScore.measures.first(where: {
                $0.partID == directive.partID && $0.measureNumber == directive.measureNumber
            }) else { continue }
            let measures = performedMeasures.filter {
                $0.partID == directive.partID &&
                    $0.sourceMeasureIndex == sourceMeasure.sourceMeasureIndex &&
                    $0.sourceMeasureNumberToken == sourceMeasure.sourceMeasureNumberToken
            }
            for measure in measures.isEmpty ? [sourceMeasure] : measures {
                marks.append(Mark(
                    id: "repeat-\(directive.partID)-\(directive.measureNumber)-\(measure.occurrenceIndex)-\(index)",
                    tick: directive.direction == .forward ? measure.startTick : measure.endTick,
                    staff: nil,
                    voice: nil,
                    kind: directive.direction == .forward ? .repeatForward : .repeatBackward,
                    text: directive.times.map { "×\($0)" },
                    placementToken: nil
                ))
            }
        }
        for (index, directive) in structuralSourceScore.endingDirectives.enumerated() {
            guard let sourceMeasure = structuralSourceScore.measures.first(where: {
                $0.partID == directive.partID && $0.measureNumber == directive.measureNumber
            }) else { continue }
            let kind: Mark.Kind = switch directive.type {
            case .start: .endingStart
            case .stop: .endingStop
            case .discontinue: .endingDiscontinue
            }
            let measures = performedMeasures.filter {
                $0.partID == directive.partID &&
                    $0.sourceMeasureIndex == sourceMeasure.sourceMeasureIndex &&
                    $0.sourceMeasureNumberToken == sourceMeasure.sourceMeasureNumberToken
            }
            for measure in measures.isEmpty ? [sourceMeasure] : measures {
                marks.append(Mark(
                    id: "ending-\(directive.partID)-\(directive.measureNumber)-\(measure.occurrenceIndex)-\(index)",
                    tick: directive.type == .start ? measure.startTick : measure.endTick,
                    staff: 1,
                    voice: nil,
                    kind: kind,
                    text: directive.number,
                    placementToken: "above"
                ))
            }
        }
        return marks.sorted {
            $0.tick == $1.tick ? $0.id < $1.id : $0.tick < $1.tick
        }
    }

    private static func attributeChanges(
        from score: MusicXMLScore,
        timeline: ScoreAttributeTimeline,
        after initialTick: Int,
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) -> [AttributeChange] {
        struct Key: Hashable {
            let tick: Int
            let partID: String
            let sourceStaff: Int
            let displayStaff: Int
        }
        struct ChangedKinds: OptionSet {
            let rawValue: Int

            static let clef = ChangedKinds(rawValue: 1 << 0)
            static let key = ChangedKinds(rawValue: 1 << 1)
            static let meter = ChangedKinds(rawValue: 1 << 2)
        }

        var changesByKey: [Key: ChangedKinds] = [:]
        func record(tick: Int, partID: String, staff: Int?, kind: ChangedKinds) {
            guard tick > initialTick else { return }
            let sourceStaves = staff.map { [$0] }
                ?? (grandStaffRoles[partID] == nil ? [1, 2] : [1])
            for sourceStaff in sourceStaves {
                let displayStaff = displayStaff(
                    sourceStaff: sourceStaff,
                    partID: partID,
                    grandStaffRoles: grandStaffRoles
                )
                changesByKey[Key(
                    tick: tick,
                    partID: partID,
                    sourceStaff: sourceStaff,
                    displayStaff: displayStaff
                ), default: []].formUnion(kind)
            }
        }
        for event in score.clefEvents {
            record(
                tick: event.tick,
                partID: event.scope.partID,
                staff: event.scope.staff ?? event.numberToken.flatMap(Int.init),
                kind: .clef
            )
        }
        for event in score.keySignatureEvents {
            record(tick: event.tick, partID: event.scope.partID, staff: event.scope.staff, kind: .key)
        }
        for event in score.timeSignatureEvents {
            record(tick: event.tick, partID: event.scope.partID, staff: event.scope.staff, kind: .meter)
        }

        return changesByKey.map { key, kinds in
            let clefEvent = kinds.contains(.clef)
                ? timeline.clef(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff)
                : nil
            let keyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff)
                : nil
            let previousKeyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick - 1, partID: key.partID, staffNumber: key.sourceStaff)
                : nil
            return AttributeChange(
                id: "attribute-\(key.partID)-\(key.tick)-staff-\(key.displayStaff)",
                tick: key.tick,
                staff: key.displayStaff,
                clef: clefEvent.map {
                    ClefFact(
                        signToken: $0.signToken,
                        line: $0.line,
                        octaveChange: $0.octaveChange,
                        numberToken: $0.numberToken
                    )
                },
                keySignatureFifths: keyEvent?.fifths,
                previousKeySignatureFifths: previousKeyEvent?.fifths,
                meterText: kinds.contains(.meter)
                    ? timeline.meter(
                        atTick: key.tick,
                        partID: key.partID,
                        staffNumber: key.sourceStaff
                    )?.displayText
                    : nil
            )
        }.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            return $0.staff < $1.staff
        }
    }

    private static func displayStaff(
        sourceStaff: Int,
        partID: String,
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) -> Int {
        grandStaffRoles[partID]?.displayStaff ?? sourceStaff
    }

    private static func displayStaff(
        sourceStaff: Int?,
        partID: String,
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) -> Int? {
        grandStaffRoles[partID]?.displayStaff ?? sourceStaff
    }

    private static func dynamicText(velocity: UInt8) -> String {
        switch velocity {
        case ...34: "ppp"
        case ...44: "pp"
        case ...54: "p"
        case ...67: "mp"
        case ...82: "mf"
        case ...97: "f"
        case ...110: "ff"
        default: "fff"
        }
    }

    private static func tempoNotationText(_ event: MusicXMLTempoEvent) -> String? {
        guard let beatUnitToken = event.notationBeatUnitToken,
              let perMinute = event.notationPerMinute
        else {
            return nil
        }
        let beatUnit = switch beatUnitToken {
        case "whole": "𝅝"
        case "half": "𝅗𝅥"
        case "quarter": "♩"
        case "eighth": "♪"
        default: beatUnitToken
        }
        let dots = String(repeating: ".", count: event.notationBeatUnitDotCount)
        let tempo = perMinute.formatted(.number.precision(.fractionLength(0 ... 2)))
        return "\(beatUnit)\(dots) = \(tempo)"
    }

    private struct CanonicalSource {
        let sourceID: ScoreSourceNoteID
        let chordID: ScoreSourceNoteID
        let note: MusicXMLNoteEvent
    }

    private struct BeamTrackKey: Hashable {
        let partID: String
        let voice: Int
        let numberToken: String
        let isGrace: Bool
        let isCue: Bool
    }

    private static func canonicalSources(from notes: [MusicXMLNoteEvent]) -> [CanonicalSource] {
        var chordRootByPartID: [String: ScoreSourceNoteID] = [:]
        var seenSourceIDs: Set<ScoreSourceNoteID> = []
        var canonical: [CanonicalSource] = []

        for note in notes {
            guard let sourceID = note.sourceID else { continue }
            let chordID: ScoreSourceNoteID
            if note.isChord, let chordRoot = chordRootByPartID[note.partID] {
                chordID = chordRoot
            } else {
                chordID = sourceID
                chordRootByPartID[note.partID] = sourceID
            }
            guard seenSourceIDs.insert(sourceID).inserted else { continue }
            canonical.append(CanonicalSource(sourceID: sourceID, chordID: chordID, note: note))
        }
        return canonical
    }

    private static func fallbacks(from sources: [CanonicalSource]) -> [Fallback] {
        var result: [Fallback] = []

        let fanSourcesByChordID = Dictionary(grouping: sources.filter { $0.note.beams.contains { $0.fanToken != nil } }, by: \.chordID)
        for source in sources {
            let note = source.note
            if source.sourceID == source.chordID, let members = fanSourcesByChordID[source.chordID] {
                let tokens = Set(members.flatMap { $0.note.beams }
                    .filter { $0.value == .begin || $0.value == .continue }
                    .compactMap { $0.fanToken.flatMap(ScoreBeamFan.init(rawValue:)) })
                if tokens.count > 1 {
                    result.append(Fallback(sourceID: source.sourceID, kind: .beam,
                        sourceKindToken: tokens.map(\.rawValue).sorted().joined(separator: "/"),
                        reason: .conflictingBeamFan, placeholderPolicy: .omit))
                }
            }
            if ScoreWrittenNotehead(sourceToken: note.noteheadToken, smuflName: note.appearance.noteheadSMuFLName) == nil {
                result.append(Fallback(
                    sourceID: source.sourceID,
                    kind: .notehead,
                    sourceKindToken: note.appearance.noteheadSMuFLName ?? note.noteheadToken,
                    reason: .unsupportedNoteheadToken,
                    placeholderPolicy: .reserveRhythmicSpace
                ))
            }

            for run in note.appearance.noteheadTextRuns where run.kind == .accidentalText && run.writtenAccidental == nil {
                result.append(Fallback(sourceID: source.sourceID, kind: .accidental,
                    sourceKindToken: run.attributes["smufl"] ?? run.text,
                    reason: .unsupportedAccidentalToken, placeholderPolicy: .omit))
            }

            if let token = note.appearance.noteTypeSizeToken, ScoreNoteSize(rawValue: token) == nil {
                result.append(Fallback(sourceID: source.sourceID, kind: .noteSize, sourceKindToken: token,
                    reason: .unsupportedNoteSize, placeholderPolicy: .reserveRhythmicSpace))
            }

            if note.isRest, let position = note.appearance.restDisplayPosition, !position.isValid {
                result.append(Fallback(
                    sourceID: source.sourceID,
                    kind: .rest,
                    sourceKindToken: "display-step/display-octave",
                    reason: .invalidRestDisplayPosition,
                    placeholderPolicy: .omit
                ))
            }

            if let pitch = note.writtenPitch,
               ScoreWrittenAccidental(sourceToken: pitch.accidentalToken, alter: pitch.alter,
                   smuflName: note.appearance.accidentalAttributes["smufl"]) == nil
            {
                let reason: Fallback.Reason
                if pitch.accidentalToken != nil || note.appearance.accidentalAttributes["smufl"] != nil {
                    reason = .unsupportedAccidentalToken
                } else if pitch.alter.isFinite && pitch.alter.rounded() != pitch.alter {
                    reason = .microtonalAccidental
                } else {
                    reason = .unsupportedAccidentalValue
                }
                result.append(Fallback(
                    sourceID: source.sourceID,
                    kind: .accidental,
                    sourceKindToken: note.appearance.accidentalAttributes["smufl"] ?? pitch.accidentalToken,
                    reason: reason,
                    placeholderPolicy: .omit
                ))
            }

            if note.beams.contains(where: {
                if case .unsupported = $0.value { return true }
                return false
            }) {
                result.append(Fallback(
                    sourceID: source.sourceID,
                    kind: .beam,
                    reason: .unsupportedBeamValue,
                    placeholderPolicy: .omit
                ))
            }
            for beam in note.beams {
                guard let token = beam.fanToken else { continue }
                if ScoreBeamFan(rawValue: token) == nil ||
                    (token != "none" && beam.value != .begin && beam.value != .continue) {
                    result.append(Fallback(sourceID: source.sourceID, kind: .beam,
                        sourceKindToken: token, reason: .unsupportedBeamFan, placeholderPolicy: .omit))
                }
            }
            for tuplet in note.tuplets {
                var invalidTokens = [tuplet.showNumberToken, tuplet.showTypeToken].compactMap { $0 }
                    .filter { ScoreTupletDisplayMode(rawValue: $0) == nil }
                for portion in [tuplet.actual, tuplet.normal].compactMap({ $0 }) {
                    if let token = portion.typeToken, ScoreNoteType(rawValue: token) == nil { invalidTokens.append(token) }
                    if let token = portion.numberToken, Int(token).map({ $0 >= 0 }) != true { invalidTokens.append(token) }
                }
                if let token = tuplet.lineShapeToken, !["straight", "curved"].contains(token) { invalidTokens.append(token) }
                for token in invalidTokens {
                    result.append(Fallback(sourceID: source.sourceID, sourceNotationID: tuplet.sourceID,
                        kind: .mark, sourceKindToken: token, reason: .unsupportedTupletDisplay, placeholderPolicy: .omit))
                }
            }
            for appearance in note.appearance.articulationAppearances where appearance.writtenArticulation == nil {
                result.append(Fallback(sourceID: source.sourceID, sourceNotationID: appearance.sourceID,
                    kind: .mark, sourceKindToken: appearance.rawElementToken,
                    reason: .unsupportedArticulation, placeholderPolicy: .omit))
            }
            for arpeggiate in note.arpeggiates where arpeggiate.directionToken != nil && arpeggiate.direction == nil {
                result.append(Fallback(
                    sourceID: source.sourceID, sourceNotationID: arpeggiate.sourceID,
                    kind: .mark,
                    reason: .unsupportedArpeggioDirection,
                    placeholderPolicy: .omit
                ))
            }
            let supportedOrnamentIDs = Set(note.performanceNotations.compactMap { notation in
                notation.writtenOrnament == nil ? nil : notation.sourceID
            })
            result.append(contentsOf: note.performanceNotations.compactMap { notation in
                guard notation.writtenOrnament == nil, !notation.isDoubleTremoloEndpoint, notation.noteLineKind == nil,
                      notation.writtenAccidentalMark?.hasSupportedAttachment(ornamentIDs: supportedOrnamentIDs) != true,
                      notation.writtenPauseAppearance?.writtenArticulation == nil,
                      note.isRest || notation.writtenSingleTremolo == nil else { return nil }
                return Fallback(
                    sourceID: source.sourceID,
                    sourceNotationID: notation.sourceID,
                    kind: .mark,
                    sourceKindToken: notation.kind == .accidentalMark
                        ? notation.attributes["smufl"] ?? notation.diagnosticKindToken : notation.diagnosticKindToken,
                    reason: .unsupportedPerformanceNotation,
                    placeholderPolicy: .omit
                )
            })
        }
        return result
    }

    private static func normalizedToken(_ token: String?) -> String? {
        let normalized = token?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return normalized.isEmpty ? nil : normalized
    }

    private static func beamFactsBySourceID(
        from sources: [CanonicalSource]
    ) -> [ScoreSourceNoteID: [BeamFact]] {
        var result: [ScoreSourceNoteID: [BeamFact]] = [:]
        var activeGroups: [BeamTrackKey: BeamGroupID] = [:]
        var startIndex = 0

        while startIndex < sources.count {
            let chordID = sources[startIndex].chordID
            var endIndex = startIndex + 1
            while endIndex < sources.count, sources[endIndex].chordID == chordID {
                endIndex += 1
            }
            let chordSources = sources[startIndex ..< endIndex]
            let factsByTrack = Dictionary(grouping: chordSources.flatMap { source in
                source.note.beams.enumerated().map { beamOrdinal, beam in
                    (source.sourceID, source.note, beamOrdinal, beam)
                }
            }) { entry in
                BeamTrackKey(
                    partID: entry.1.partID,
                    voice: entry.1.voice ?? 1,
                    numberToken: entry.3.numberToken ?? "1",
                    isGrace: entry.1.isGrace,
                    isCue: entry.1.isCue
                )
            }

            for (track, entries) in factsByTrack {
                let values = entries.map(\.3.value)
                let isHook = values.contains(.forwardHook) || values.contains(.backwardHook)
                let groupID: BeamGroupID = if values.contains(.begin) || isHook {
                    BeamGroupID(
                        partID: track.partID,
                        voice: track.voice,
                        numberToken: track.numberToken,
                        startSourceNoteID: chordID
                    )
                } else if let active = activeGroups[track] {
                    active
                } else {
                    // 格式错误的 continue/end 仍保留可追踪分组，并以自身作为根。
                    BeamGroupID(
                        partID: track.partID,
                        voice: track.voice,
                        numberToken: track.numberToken,
                        startSourceNoteID: chordID
                    )
                }

                for (sourceID, _, sourceOrdinal, beam) in entries {
                    result[sourceID, default: []].append(BeamFact(
                        groupID: groupID,
                        sourceOrdinal: sourceOrdinal,
                        numberToken: beam.numberToken,
                        value: beam.value,
                        repeaterToken: beam.repeaterToken,
                        fanToken: beam.fanToken,
                        colorToken: beam.colorToken,
                        idToken: beam.idToken
                    ))
                }

                if values.contains(.end) || isHook {
                    activeGroups[track] = nil
                } else {
                    activeGroups[track] = groupID
                }
            }
            startIndex = endIndex
        }
        for sourceID in result.keys {
            result[sourceID]?.sort { $0.sourceOrdinal < $1.sourceOrdinal }
        }
        return result
    }

    private static func keySignatureFact(
        for note: MusicXMLNoteEvent,
        in timeline: ScoreAttributeTimeline
    ) -> KeySignatureFact? {
        timeline.keySignature(
            atTick: note.tick,
            partID: note.partID,
            staffNumber: note.staff ?? 1
        ).map { KeySignatureFact(fifths: $0.fifths, modeToken: $0.modeToken) }
    }

    private static func clefFact(
        for note: MusicXMLNoteEvent,
        in timeline: ScoreAttributeTimeline
    ) -> ClefFact? {
        timeline.clef(atTick: note.tick, partID: note.partID, staffNumber: note.staff ?? 1).map {
            ClefFact(
                signToken: $0.signToken,
                line: $0.line,
                octaveChange: $0.octaveChange,
                numberToken: $0.numberToken
            )
        }
    }

    private static func transposeFact(for note: MusicXMLNoteEvent, in score: MusicXMLScore) -> TransposeFact? {
        score.transposeEvents
            .filter { $0.tick <= note.tick && scope($0.scope, matches: note) }
            .max { lhs, rhs in
                lhs.tick == rhs.tick
                    ? scopeSpecificity(lhs.scope) < scopeSpecificity(rhs.scope)
                    : lhs.tick < rhs.tick
            }
            .map {
                TransposeFact(
                    diatonic: $0.diatonic,
                    chromatic: $0.chromatic,
                    octaveChange: $0.octaveChange,
                    isDouble: $0.isDouble
                )
            }
    }

    private static func octaveShiftFacts(for note: MusicXMLNoteEvent, in score: MusicXMLScore) -> [OctaveShiftFact] {
        let applicable = score.octaveShiftEvents
            .filter { $0.tick <= note.tick && scope($0.scope, matches: note) }
            .sorted { lhs, rhs in
                lhs.tick == rhs.tick
                    ? scopeSpecificity(lhs.scope) < scopeSpecificity(rhs.scope)
                    : lhs.tick < rhs.tick
            }
        let latestByNumber = applicable.reduce(into: [String: MusicXMLOctaveShiftEvent]()) { result, event in
            result[event.numberToken ?? "1"] = event
        }
        return latestByNumber.values
            .filter { $0.kind != .stop }
            .sorted { ($0.numberToken ?? "1") < ($1.numberToken ?? "1") }
            .map { OctaveShiftFact(kind: $0.kind, size: $0.size, numberToken: $0.numberToken) }
    }

    private static func scope(_ scope: ScoreEventScope, matches note: MusicXMLNoteEvent) -> Bool {
        scope.partID == note.partID &&
            (scope.staff == nil || scope.staff == note.staff) &&
            (scope.voice == nil || scope.voice == note.voice)
    }

    private static func scopeSpecificity(_ scope: ScoreEventScope) -> Int {
        (scope.staff == nil ? 0 : 1) + (scope.voice == nil ? 0 : 1)
    }
}
