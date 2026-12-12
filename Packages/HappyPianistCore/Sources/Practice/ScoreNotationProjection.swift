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
        let fallbacks = Self.fallbacks(from: canonicalSources) + sourceScore.writtenFermataEvents.compactMap { event in
            guard let sourceID = event.sourceNoteID,
                  let appearance = event.appearance,
                  !appearance.isRenderable else { return nil }
            return Fallback(sourceID: sourceID, kind: .mark, sourceKindToken: "fermata",
                            reason: .unsupportedPerformanceNotation, placeholderPolicy: .omit)
        }
        let directionLines = WrittenDirectionLineProjection.pairing(
            source: sourceScore, performed: performedScore,
            displayStaff: { scope in
                Self.displayStaff(sourceStaff: scope.staff, partID: scope.partID,
                    grandStaffRoles: grandStaffRoles)
            })
        let marks = Self.marks(
            from: performedScore,
            directionLines: directionLines,
            grandStaffRoles: grandStaffRoles
        )
        let attributeChanges = Self.attributeChanges(
            from: performedScore,
            timeline: performedAttributeTimeline,
            after: canonicalSources.map(\.note.tick).min() ?? 0,
            grandStaffRoles: grandStaffRoles
        ) + Self.referenceAttributeChanges(from: performedScore, timeline: performedAttributeTimeline,
            grandStaffRoles: grandStaffRoles)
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
                voiceToken: note.voiceToken,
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
            wedgeEndpoints: performedScore.writtenWedgeEvents.map { endpoint in
                WedgeEndpoint(
                    source: endpoint,
                    staff: Self.displayStaff(
                        sourceStaff: endpoint.scope.staff,
                        partID: endpoint.scope.partID,
                        grandStaffRoles: grandStaffRoles
                    )
                )
            },
            directionLinePairing: directionLines,
            writtenBarlines: WrittenBarlineProjection.barlines(from: performedScore.writtenBarlines,
                displayStaff: { grandStaffRoles[$0]?.displayStaff }),
            endingPairing: WrittenBarlineProjection.endingPairing(source: sourceScore,
                performed: performedScore, displayStaff: { grandStaffRoles[$0]?.displayStaff }),
            measureStyleSpans: WrittenMeasureStyleProjection.spans(source: sourceScore,
                performed: performedScore, timeline: sourceAttributeTimeline,
                displayStaff: { part, staff in Self.displayStaff(sourceStaff: staff, partID: part,
                    grandStaffRoles: grandStaffRoles) }),
            staffLayout: WrittenStaffLayoutProjection.make(source: sourceScore, performed: performedScore,
                displayStaff: { part, staff in Self.displayStaff(sourceStaff: staff, partID: part,
                    grandStaffRoles: grandStaffRoles) }),
            printLayout: WrittenPrintLayoutProjection.make(source: sourceScore,
                displayStaff: { part, staff in Self.displayStaff(sourceStaff: staff, partID: part,
                    grandStaffRoles: grandStaffRoles) }),
            sourceBarlineContinuations: WrittenBarlineProjection.lineContinuations(from: sourceScore.writtenBarlines,
                displayStaff: { grandStaffRoles[$0]?.displayStaff }),
            performedBarlineContinuations: WrittenBarlineProjection.lineContinuations(from: performedScore.writtenBarlines,
                displayStaff: { grandStaffRoles[$0]?.displayStaff }),
            attributeChanges: attributeChanges,
            fallbacks: fallbacks
        )
    }

    private static func marks(
        from score: MusicXMLScore,
        directionLines: ScoreDirectionLinePairing,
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
        marks.append(contentsOf: WrittenPointDirectionProjection.marks(
            from: score.writtenDirections, directionLines: directionLines, displayStaff: projectedStaff))
        marks.append(contentsOf: score.writtenFermataEvents.enumerated().map { index, event in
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
                attachedNoteID: attachedNoteID,
                writtenPoint: event.editorial.flatMap { editorial in
                    let owner: ScoreWrittenPointMark.Owner?
                    if let attachedNoteID { owner = .note(attachedNoteID) }
                    else { owner = event.performedID.map(ScoreWrittenPointMark.Owner.direction) }
                    return owner.map { .init(owner: $0, sourceElementOrdinal: event.sourceElementOrdinal,
                        horizontalOriginTick: event.tick, attributes: event.appearance?.attributes ?? [:],
                        runs: [.fermata], editorial: editorial) }
                }
            )
        })
        marks.append(contentsOf: WrittenBarlineProjection.marks(from: score.writtenBarlines,
            displayStaff: { grandStaffRoles[$0]?.displayStaff }))
        return marks.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if let a = $0.writtenPoint, let b = $1.writtenPoint,
               a.owner == b.owner {
                return a.sourceElementOrdinal < b.sourceElementOrdinal
            }
            return $0.id < $1.id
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

        struct Changes {
            var kinds: ChangedKinds = []
            var additionalClefs: [ScoreClef] = []
        }
        var changesByKey: [Key: Changes] = [:]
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
                ), default: .init()].kinds.formUnion(kind)
            }
        }
        for event in score.clefEvents {
            let staff = event.scope.staff ?? event.numberToken.flatMap(Int.init) ?? 1
            if event.clef.isAdditional {
                // Additional clefs belong to this written visit, even at the first note.
                let key = Key(tick: event.tick, partID: event.scope.partID, sourceStaff: staff,
                    displayStaff: displayStaff(sourceStaff: staff, partID: event.scope.partID,
                        grandStaffRoles: grandStaffRoles))
                changesByKey[key, default: .init()].additionalClefs.append(event.clef)
            } else {
                record(tick: event.tick, partID: event.scope.partID, staff: staff, kind: .clef)
            }
        }
        for event in score.keySignatureEvents {
            record(tick: event.tick, partID: event.scope.partID, staff: event.scope.staff, kind: .key)
        }
        for event in score.timeSignatureEvents {
            record(tick: event.tick, partID: event.scope.partID, staff: event.scope.staff, kind: .meter)
        }

        return changesByKey.map { key, changes in
            let kinds = changes.kinds
            let clefEvent = kinds.contains(.clef)
                ? timeline.clef(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff)
                : nil
            let keyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff)
                : nil
            let previousKeyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick - 1, partID: key.partID, staffNumber: key.sourceStaff)
                : nil
            let precedingClef = keyEvent.flatMap { _ in
                timeline.clef(atTick: key.tick - 1, partID: key.partID, staffNumber: key.sourceStaff)
            }
            return AttributeChange(
                id: "attribute-\(key.partID)-\(key.tick)-staff-\(key.displayStaff)",
                tick: key.tick,
                staff: key.displayStaff,
                clef: clefEvent?.clef,
                additionalClefs: changes.additionalClefs,
                precedingClef: precedingClef?.clef,
                keySignature: keyEvent?.signature,
                previousKeySignature: previousKeyEvent?.signature,
                keyCancellation: keyEvent?.cancellation,
                meter: kinds.contains(.meter)
                    ? timeline.meter(
                        atTick: key.tick,
                        partID: key.partID,
                        staffNumber: key.sourceStaff
                    )
                    : nil
            )
        }.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            return $0.staff < $1.staff
        }
    }

    /// Reference declarations are engraved at every written visit, not inserted
    /// into the effective attribute timeline or restored at a repeat jump.
    private static func referenceAttributeChanges(
        from score: MusicXMLScore, timeline: ScoreAttributeTimeline,
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) -> [AttributeChange] {
        let visits = Dictionary(grouping: score.measures, by: \.sourceMeasureID)
        var changes: [AttributeChange] = []
        for group in score.referenceAttributes {
            let part = group.sourceMeasureID.partID
            let defaultStaves: [Int] = grandStaffRoles[part] == nil ? [1, 2] : [1]
            func sourceStaff(_ event: ScoreClefEvent) -> Int {
                event.scope.staff ?? event.numberToken.flatMap { Int($0) } ?? 1
            }
            var staves = Set(group.clefs.map(sourceStaff))
            for event in group.keys {
                staves.formUnion(event.scope.staff.map { [$0] } ?? defaultStaves)
            }
            for event in group.meters {
                staves.formUnion(event.scope.staff.map { [$0] } ?? defaultStaves)
            }
            for visit in visits[group.sourceMeasureID] ?? [] {
                for staff in staves.sorted() {
                    let tick = visit.startTick + group.offsetTicks
                    let display: Int = displayStaff(sourceStaff: staff, partID: part, grandStaffRoles: grandStaffRoles)
                    let clefs = group.clefs.filter { sourceStaff($0) == staff }
                    let primary = clefs.last { !$0.clef.isAdditional }?.clef
                    let additional = clefs.filter { $0.clef.isAdditional }.map(\.clef)
                    let preceding = timeline.clef(atTick: tick, partID: part, staffNumber: staff)?.clef
                    let key = group.keys.last { $0.scope.staff == staff } ?? group.keys.last { $0.scope.staff == nil }
                    let meter = group.meters.last { $0.scope.staff == staff } ?? group.meters.last { $0.scope.staff == nil }
                    changes.append(AttributeChange(
                        id: "reference-attribute-\(visit.id)-\(group.sourceOrdinal)-\(display)",
                        tick: tick, staff: display, clef: primary,
                        additionalClefs: additional, precedingClef: preceding,
                        keySignature: key?.signature, previousKeySignature: nil,
                        keyCancellation: key?.cancellation, meter: meter?.meter, editorial: group.editorial))
                }
            }
        }
        return changes.sorted { $0.tick == $1.tick ? $0.id < $1.id : $0.tick < $1.tick }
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

            if let token = note.appearance.noteTypeSizeToken, ScoreNoteSize(writtenToken: token) == nil {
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
    ) -> ScoreKeySignature? {
        timeline.keySignature(
            atTick: note.tick,
            partID: note.partID,
            staffNumber: note.staff ?? 1
        )?.signature
    }

    private static func clefFact(
        for note: MusicXMLNoteEvent,
        in timeline: ScoreAttributeTimeline
    ) -> ScoreClef? {
        timeline.clef(atTick: note.tick, partID: note.partID, staffNumber: note.staff ?? 1)?.clef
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
