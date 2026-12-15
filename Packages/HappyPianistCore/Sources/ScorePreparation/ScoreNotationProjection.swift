import MusicXML
import MusicCore
import ScorePerformance

extension ScoreNotationProjection {
    /// Maps written facts once; MusicCore supplies one inactive occurrence per source note.
    public init(
        sourceScore: MusicXMLScore,
        instruments: [MusicXMLLogicalInstrument] = []
    ) throws {
        let sourceAttributeTimeline = MusicXMLCoreMapping.attributeTimeline(sourceScore)
        let grandStaffRoles = Dictionary(
            instruments.flatMap(\.grandStaffPartAssignments).map { ($0.partID, $0.role) },
            uniquingKeysWith: { first, _ in first }
        )
        func projectedStaff(_ scope: MusicXMLScope) -> Int? {
            Self.displayStaff(sourceStaff: scope.staff, partID: scope.partID, grandStaffRoles: grandStaffRoles)
        }
        func projectedStaff(_ part: String, _ staff: Int) -> Int {
            Self.displayStaff(sourceStaff: staff, partID: part, grandStaffRoles: grandStaffRoles)
        }

        let associations = MusicXMLNoteAssociations(notes: sourceScore.notes,
            sourceBarlineContinuations: sourceScore.writtenBarlines.flatMap(\.lineContinuations))
        let chordAssociation = associations.chords
        let canonicalSources = chordAssociation.sourceIndices.compactMap { index -> CanonicalSource? in
            let note = sourceScore.notes[index]
            guard let id = note.sourceID, let chordID = chordAssociation.chordIDs[id] else { return nil }
            return .init(sourceID: MusicXMLCoreMapping.noteID(id),
                         chordID: MusicXMLCoreMapping.noteID(chordID), noteIndex: index)
        }
        let beamAssociation = associations.beams
        let directionLines = MusicXMLDirectionLinePairing(
            source: sourceScore.directionLineEndpoints,
            performed: sourceScore.directionLineEndpoints,
            measures: sourceScore.measures
        )
        let curves = associations.curves
        let tremolos = associations.doubleTremolos
        let noteLines = associations.noteLines
        let endings = MusicXMLEndingPairing(
            source: sourceScore.writtenBarlines.flatMap(\.endingEndpoints),
            performed: sourceScore.writtenBarlines.flatMap(\.endingEndpoints),
            measures: sourceScore.measures
        )
        let marks = Self.marks(from: sourceScore, directionLines: directionLines,
                               grandStaffRoles: grandStaffRoles)
        let attributeChanges = Self.attributeChanges(
            from: sourceScore, timeline: sourceAttributeTimeline,
            after: canonicalSources.map { sourceScore.notes[$0.noteIndex].tick }.min() ?? 0, grandStaffRoles: grandStaffRoles
        ) + (try Self.referenceAttributeChanges(from: sourceScore,
            timeline: sourceAttributeTimeline, grandStaffRoles: grandStaffRoles))
        let sourceNotes = canonicalSources.map { canonical in
            let note = sourceScore.notes[canonical.noteIndex]
            return SourceNote(
                id: canonical.sourceID, chordID: canonical.chordID,
                writtenOnTick: note.tick, writtenDurationTicks: note.durationTicks,
                writtenPitch: note.writtenPitch.flatMap(MusicXMLCoreMapping.pitch),
                writtenRhythm: MusicXMLCoreMapping.rhythm(note),
                noteheadToken: note.noteheadToken,
                appearance: MusicXMLCoreMapping.noteAppearance(note.appearance),
                isRest: note.isRest, isMeasureRest: note.isMeasureRest,
                isPrintObjectVisible: note.isPrintObjectVisible,
                staff: projectedStaff(note.partID, note.staff ?? 1), voice: note.voice ?? 1,
                voiceToken: note.voiceToken, isGrace: note.isGrace, isCue: note.isCue, graceSlash: note.graceSlash,
                stem: MusicXMLCoreMapping.stem(note.stem),
                beams: note.sourceID.flatMap { beamAssociation.membersByNoteID[$0] }?.map(MusicXMLCoreMapping.beam) ?? [],
                articulations: Set(note.articulations.map(MusicXMLCoreMapping.articulation)),
                tuplets: note.tuplets.map(MusicXMLCoreMapping.tuplet),
                arpeggiates: note.arpeggiates.map(MusicXMLCoreMapping.arpeggiate),
                performanceNotations: note.performanceNotations.map(MusicXMLCoreMapping.performanceNotation),
                fingerings: note.fingerings.map(MusicXMLCoreMapping.writtenFingering),
                keySignature: sourceAttributeTimeline.keySignature(
                    atTick: note.tick, partID: note.partID, staffNumber: note.staff ?? 1)?.signature,
                meter: sourceAttributeTimeline.meter(atTick: note.tick, partID: note.partID, staffNumber: note.staff ?? 1),
                clef: sourceAttributeTimeline.clef(atTick: note.tick, partID: note.partID, staffNumber: note.staff ?? 1)?.clef,
                transpose: sourceScore.effectiveTranspose(for: note).map {
                    .init(diatonic: $0.diatonic, chromatic: $0.chromatic, octaveChange: $0.octaveChange, isDouble: $0.isDouble)
                },
                octaveShifts: sourceScore.effectiveOctaveShifts(for: note).map {
                    let kind: ScoreOctaveShiftKind = switch $0.kind {
                    case .up: .up; case .down: .down; case .stop: .stop; case .continue: .continue
                    }
                    return .init(kind: kind, size: $0.size, numberToken: $0.numberToken)
                }
            )
        }
        let fallbacks = Self.fallbacks(from: canonicalSources, notes: sourceScore.notes, mappedNotes: sourceNotes)
            + sourceScore.writtenFermataEvents.compactMap { event -> Fallback? in
                guard let sourceID = event.sourceNoteID, let appearance = event.appearance,
                      !appearance.isRenderable else { return nil }
                return .init(sourceID: MusicXMLCoreMapping.noteID(sourceID), kind: .mark, sourceKindToken: "fermata",
                             reason: .unsupportedPerformanceNotation, placeholderPolicy: .omit)
            }
        self.init(
            sourceNotes: sourceNotes, marks: marks,
            wedgeEndpoints: sourceScore.writtenWedgeEvents.map {
                .init(source: MusicXMLCoreMapping.wedge($0), staff: projectedStaff($0.scope) ?? 1)
            },
            wedgePairing: MusicXMLCoreMapping.wedgePairing(.init(events: sourceScore.writtenWedgeEvents)),
            nonArpeggiatePairing: MusicXMLCoreMapping.nonArpeggiatePairing(associations.nonArpeggiates),
            curveSpans: curves.spans.map(MusicXMLCoreMapping.curveSpan),
            invalidCurveEndpoints: curves.invalidEndpoints.map(MusicXMLCoreMapping.curveEndpoint),
            doubleTremoloSpans: tremolos.spans.map(MusicXMLCoreMapping.doubleTremoloSpan),
            invalidDoubleTremoloEndpoints: tremolos.invalidEndpoints.map(MusicXMLCoreMapping.doubleTremoloEndpoint),
            noteLineSpans: noteLines.spans.map { MusicXMLCoreMapping.noteLineSpan($0, displayStaff: projectedStaff) },
            invalidNoteLineEndpoints: noteLines.invalidEndpoints.map(MusicXMLCoreMapping.noteLineEndpoint),
            unresolvedBarlineContinuations: noteLines.unresolvedBarlineContinuations.map {
                MusicXMLCoreMapping.barlineContinuation($0, displayStaff: grandStaffRoles[$0.sourceID.measure.partID]?.displayStaff)
            },
            directionLinePairing: MusicXMLCoreMapping.directionLinePairing(directionLines, displayStaff: projectedStaff),
            writtenBarlines: sourceScore.writtenBarlines.map {
                MusicXMLCoreMapping.barline($0, displayStaff: grandStaffRoles[$0.sourceMeasureID.partID]?.displayStaff)
            },
            endingPairing: MusicXMLCoreMapping.endingPairing(endings, displayStaff: projectedStaff),
            measureStyleSpans: sourceScore.resolvedMeasureStyles(performedMeasures: sourceScore.measures).map {
                MusicXMLCoreMapping.measureStyle($0, timeline: sourceAttributeTimeline, displayStaff: projectedStaff)
            },
            staffLayout: try MusicXMLCoreMapping.staffLayout(source: sourceScore, performed: sourceScore,
                                                            displayStaff: projectedStaff),
            printLayout: MusicXMLCoreMapping.printLayout(sourceScore, displayStaff: projectedStaff),
            performedBarlineContinuations: sourceScore.writtenBarlines.flatMap(\.lineContinuations).map {
                MusicXMLCoreMapping.barlineContinuation($0, displayStaff: grandStaffRoles[$0.sourceID.measure.partID]?.displayStaff)
            },
            attributeChanges: attributeChanges, fallbacks: fallbacks
        )
    }

    /// Associates this written mapping with the same selected source and its actual traversal.
    public func associatingPerformance(
        plan: ScorePerformancePlan,
        sourceScore: MusicXMLScore,
        performedScore: MusicXMLScore,
        instruments: [MusicXMLLogicalInstrument] = []
    ) throws -> ScoreNotationProjection {
        let sourceAttributeTimeline = MusicXMLCoreMapping.attributeTimeline(sourceScore)
        let performedAttributeTimeline = MusicXMLCoreMapping.attributeTimeline(performedScore)
        let grandStaffRoles = Dictionary(
            instruments.flatMap(\.grandStaffPartAssignments).map { ($0.partID, $0.role) },
            uniquingKeysWith: { first, _ in first })
        func projectedStaff(_ scope: MusicXMLScope) -> Int? {
            Self.displayStaff(sourceStaff: scope.staff, partID: scope.partID, grandStaffRoles: grandStaffRoles)
        }
        func projectedStaff(_ part: String, _ staff: Int) -> Int {
            Self.displayStaff(sourceStaff: staff, partID: part, grandStaffRoles: grandStaffRoles)
        }
        let directionLines = MusicXMLDirectionLinePairing(
            source: sourceScore.directionLineEndpoints,
            performed: performedScore.directionLineEndpoints,
            measures: performedScore.measures)
        let endings = MusicXMLEndingPairing(
            source: sourceScore.writtenBarlines.flatMap(\.endingEndpoints),
            performed: performedScore.writtenBarlines.flatMap(\.endingEndpoints),
            measures: performedScore.measures)
        let marks = Self.marks(from: performedScore, directionLines: directionLines,
            grandStaffRoles: grandStaffRoles)
        let attributeChanges = Self.attributeChanges(
            from: performedScore, timeline: performedAttributeTimeline,
            after: sourceNotes.map(\.writtenOnTick).min() ?? 0, grandStaffRoles: grandStaffRoles)
            + (try Self.referenceAttributeChanges(from: performedScore,
                timeline: performedAttributeTimeline, grandStaffRoles: grandStaffRoles))
        let sourceNoteIDs = Set(sourceNotes.map(\.id))
        let writtenTicksByPerformedID = Dictionary(uniqueKeysWithValues: performedScore.notes.compactMap { note in
            note.performedID.map { (MusicXMLCoreMapping.noteOccurrence($0), note.tick) }
        })
        var occurrencesByID: [ScoreNoteOccurrenceID: PerformedOccurrence] = [:]
        for event in plan.noteEvents {
            for performedNoteID in event.contributingPerformedNoteIDs {
                let sourceNoteID = performedNoteID.sourceID
                guard sourceNoteIDs.contains(sourceNoteID) else { continue }
                let writtenOnTick = writtenTicksByPerformedID[performedNoteID] ?? event.writtenOnTick
                if let existing = occurrencesByID[performedNoteID] {
                    let eventIDs = existing.performanceEventIDs.contains(event.id)
                        ? existing.performanceEventIDs : existing.performanceEventIDs + [event.id]
                    occurrencesByID[performedNoteID] = .init(id: existing.id, sourceNoteID: existing.sourceNoteID,
                        performanceEventIDs: eventIDs, writtenOnTick: min(existing.writtenOnTick, writtenOnTick),
                        handAssignment: existing.handAssignment)
                } else {
                    occurrencesByID[performedNoteID] = .init(id: performedNoteID, sourceNoteID: sourceNoteID,
                        performanceEventIDs: [event.id], writtenOnTick: writtenOnTick, handAssignment: event.handAssignment)
                }
            }
        }
        for note in performedScore.notes {
            guard let nativeSourceID = note.sourceID, let nativePerformedID = note.performedID else { continue }
            let sourceID = MusicXMLCoreMapping.noteID(nativeSourceID)
            let performedID = MusicXMLCoreMapping.noteOccurrence(nativePerformedID)
            guard occurrencesByID[performedID] == nil else { continue }
            occurrencesByID[performedID] = .init(id: performedID, sourceNoteID: sourceID,
                performanceEventIDs: [], writtenOnTick: note.tick, handAssignment: .unknown)
        }
        let performedOccurrences = occurrencesByID.values.sorted {
            $0.writtenOnTick == $1.writtenOnTick
                ? $0.id.description < $1.id.description : $0.writtenOnTick < $1.writtenOnTick
        }
        return ScoreNotationProjection(
            written: self, performedOccurrences: performedOccurrences, marks: marks,
            wedgeEndpoints: performedScore.writtenWedgeEvents.map {
                .init(source: MusicXMLCoreMapping.wedge($0), staff: projectedStaff($0.scope) ?? 1)
            },
            wedgePairing: MusicXMLCoreMapping.wedgePairing(.init(events: performedScore.writtenWedgeEvents)),
            directionLinePairing: MusicXMLCoreMapping.directionLinePairing(directionLines, displayStaff: projectedStaff),
            writtenBarlines: performedScore.writtenBarlines.map {
                MusicXMLCoreMapping.barline($0, displayStaff: grandStaffRoles[$0.sourceMeasureID.partID]?.displayStaff)
            },
            endingPairing: MusicXMLCoreMapping.endingPairing(endings, displayStaff: projectedStaff),
            measureStyleSpans: sourceScore.resolvedMeasureStyles(performedMeasures: performedScore.measures).map {
                MusicXMLCoreMapping.measureStyle($0, timeline: sourceAttributeTimeline, displayStaff: projectedStaff)
            },
            staffLayout: try MusicXMLCoreMapping.staffLayout(source: sourceScore, performed: performedScore,
                displayStaff: projectedStaff),
            performedBarlineContinuations: performedScore.writtenBarlines.flatMap(\.lineContinuations).map {
                MusicXMLCoreMapping.barlineContinuation($0, displayStaff: grandStaffRoles[$0.sourceID.measure.partID]?.displayStaff)
            },
            attributeChanges: attributeChanges)
    }

    private static func marks(
        from score: MusicXMLScore, directionLines: MusicXMLDirectionLinePairing,
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) -> [Mark] {
        func projectedStaff(_ scope: MusicXMLScope) -> Int? {
            displayStaff(sourceStaff: scope.staff, partID: scope.partID, grandStaffRoles: grandStaffRoles)
        }
        var marks = score.resolvedPointDirections(linePairing: directionLines).map {
            MusicXMLCoreMapping.pointMark($0, displayStaff: projectedStaff($0.declaration.scope))
        }
        marks.append(contentsOf: score.notes.flatMap { note in
            MusicXMLCoreMapping.noteDynamics(note, displayStaff: displayStaff(
                sourceStaff: note.staff ?? 1, partID: note.partID, grandStaffRoles: grandStaffRoles))
        })
        marks.append(contentsOf: score.writtenFermataEvents.enumerated().map { index, event in
            let attachedNoteID = event.sourceNoteID.map {
                ScoreNoteOccurrenceID(sourceID: MusicXMLCoreMapping.noteID($0), occurrenceIndex: event.performedOccurrenceIndex)
            }
            let id = attachedNoteID.map { "fermata:\($0.description):\(event.sourceElementOrdinal)" }
                ?? event.performedID.map {
                    event.sourceElementOrdinal == 0 ? $0.description : "\($0.description):fermata:\(event.sourceElementOrdinal)"
                }
                ?? "fermata-\(event.tick)-\(index)"
            return Mark(
                id: id, tick: event.tick, staff: projectedStaff(event.scope), voice: event.scope.voice,
                kind: .fermata, text: nil, placement: event.resolvedPlacement.map(MusicXMLCoreMapping.placement),
                fermataAppearance: event.appearance.map(MusicXMLCoreMapping.fermata), attachedNoteID: attachedNoteID,
                writtenPoint: event.editorial.flatMap { editorial in
                    let owner: ScoreWrittenPointMark.Owner?
                    if let attachedNoteID { owner = .note(attachedNoteID) }
                    else { owner = event.performedID.map { .direction(MusicXMLCoreMapping.directionOccurrence($0)) } }
                    return owner.map {
                        .init(owner: $0, sourceElementOrdinal: event.sourceElementOrdinal, horizontalOriginTick: event.tick,
                              style: event.appearance.map { MusicXMLCoreMapping.style($0.style) } ?? .init(),
                              runs: [.fermata], editorial: MusicXMLCoreMapping.editorial(editorial))
                    }
                }
            )
        })
        marks.append(contentsOf: score.writtenBarlines.flatMap {
            MusicXMLCoreMapping.barlineMarks($0, displayStaff: grandStaffRoles[$0.sourceMeasureID.partID]?.displayStaff)
        })
        return marks.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if let a = $0.writtenPoint, let b = $1.writtenPoint, a.owner == b.owner {
                return a.sourceElementOrdinal < b.sourceElementOrdinal
            }
            return $0.id < $1.id
        }
    }

    private static func attributeChanges(
        from score: MusicXMLScore, timeline: ScoreAttributeTimeline, after initialTick: Int,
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
            let sourceStaves = staff.map { [$0] } ?? (grandStaffRoles[partID] == nil ? [1, 2] : [1])
            for sourceStaff in sourceStaves {
                let display = displayStaff(sourceStaff: sourceStaff, partID: partID, grandStaffRoles: grandStaffRoles)
                changesByKey[.init(tick: tick, partID: partID, sourceStaff: sourceStaff, displayStaff: display),
                             default: .init()].kinds.formUnion(kind)
            }
        }
        for event in score.clefEvents {
            let staff = event.scope.staff ?? event.clef.staffNumber
            if event.clef.isAdditional {
                let key = Key(tick: event.tick, partID: event.scope.partID, sourceStaff: staff,
                    displayStaff: displayStaff(sourceStaff: staff, partID: event.scope.partID, grandStaffRoles: grandStaffRoles))
                changesByKey[key, default: .init()].additionalClefs.append(MusicXMLCoreMapping.clef(event.clef))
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
                ? timeline.clef(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff) : nil
            let keyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff) : nil
            // A recorded change is strictly after initialTick, so this predecessor cannot underflow.
            let previousKeyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick - 1, partID: key.partID, staffNumber: key.sourceStaff) : nil
            let precedingClef = keyEvent.flatMap { _ in
                timeline.clef(atTick: key.tick - 1, partID: key.partID, staffNumber: key.sourceStaff)
            }
            return .init(id: "attribute-\(key.partID)-\(key.tick)-staff-\(key.displayStaff)",
                tick: key.tick, staff: key.displayStaff, clef: clefEvent?.clef, additionalClefs: changes.additionalClefs,
                precedingClef: precedingClef?.clef, keySignature: keyEvent?.signature,
                previousKeySignature: previousKeyEvent?.signature, keyCancellation: keyEvent?.cancellation,
                meter: kinds.contains(.meter)
                    ? timeline.meter(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff) : nil)
        }.sorted { $0.tick == $1.tick ? $0.staff < $1.staff : $0.tick < $1.tick }
    }

    private static func referenceAttributeChanges(
        from score: MusicXMLScore, timeline: ScoreAttributeTimeline,
        grandStaffRoles: [String: MusicXMLGrandStaffPartRole]
    ) throws -> [AttributeChange] {
        var changes: [AttributeChange] = []
        for reference in try score.referenceAttributeVisits() {
            let group = reference.group
            let part = group.sourceMeasureID.partID
            let defaultStaves = grandStaffRoles[part] == nil ? [1, 2] : [1]
            func sourceStaff(_ event: MusicXMLClefEvent) -> Int { event.scope.staff ?? event.clef.staffNumber }
            var staves = Set(group.clefs.map(sourceStaff))
            for event in group.keys { staves.formUnion(event.scope.staff.map { [$0] } ?? defaultStaves) }
            for event in group.meters { staves.formUnion(event.scope.staff.map { [$0] } ?? defaultStaves) }
            for staff in staves.sorted() {
                let tick = reference.tick
                let display = displayStaff(sourceStaff: staff, partID: part, grandStaffRoles: grandStaffRoles)
                let clefs = group.clefs.filter { sourceStaff($0) == staff }
                let primary = clefs.last { !$0.clef.isAdditional }?.clef
                let additional = clefs.filter { $0.clef.isAdditional }.map(\.clef)
                let key = group.keys.last { $0.scope.staff == staff } ?? group.keys.last { $0.scope.staff == nil }
                let meter = group.meters.last { $0.scope.staff == staff } ?? group.meters.last { $0.scope.staff == nil }
                changes.append(.init(
                    id: "reference-attribute-\(MusicXMLCoreMapping.measure(reference.measure).id)-\(group.sourceOrdinal)-\(display)",
                    tick: tick, staff: display, clef: primary.map(MusicXMLCoreMapping.clef),
                    additionalClefs: additional.map(MusicXMLCoreMapping.clef),
                    precedingClef: timeline.clef(atTick: tick, partID: part, staffNumber: staff)?.clef,
                    keySignature: key.map { MusicXMLCoreMapping.keySignature($0.signature) },
                    previousKeySignature: nil, keyCancellation: key?.cancellation.map(MusicXMLCoreMapping.keyCancellation),
                    meter: meter.map { MusicXMLCoreMapping.meter($0.meter) }, editorial: MusicXMLCoreMapping.editorial(group.editorial)))
            }
        }
        return changes.sorted { $0.tick == $1.tick ? $0.id < $1.id : $0.tick < $1.tick }
    }

    private static func displayStaff(sourceStaff: Int, partID: String,
                                     grandStaffRoles: [String: MusicXMLGrandStaffPartRole]) -> Int {
        grandStaffRoles[partID]?.displayStaff ?? sourceStaff
    }

    private static func displayStaff(sourceStaff: Int?, partID: String,
                                     grandStaffRoles: [String: MusicXMLGrandStaffPartRole]) -> Int? {
        grandStaffRoles[partID]?.displayStaff ?? sourceStaff
    }

    private struct CanonicalSource {
        let sourceID: ScoreSourceNoteID
        let chordID: ScoreSourceNoteID
        let noteIndex: Int
    }

    private static func fallbacks(from sources: [CanonicalSource], notes: [MusicXMLNoteEvent],
                                  mappedNotes: [SourceNote]) -> [Fallback] {
        var result: [Fallback] = []
        let fanSourcesByChordID = Dictionary(grouping: sources.filter { notes[$0.noteIndex].beams.contains { $0.fanToken != nil } }, by: \.chordID)
        for (index, source) in sources.enumerated() {
            let note = notes[source.noteIndex]
            let appearance = mappedNotes[index].appearance
            if let pitch = note.writtenPitch, pitch.typedStep == nil {
                result.append(.init(sourceID: source.sourceID, kind: .pitch, sourceKindToken: pitch.step,
                    reason: .unsupportedPitchStep, placeholderPolicy: .reserveRhythmicSpace))
            }
            if source.sourceID == source.chordID, let members = fanSourcesByChordID[source.chordID] {
                let fans = Set(members.flatMap { notes[$0.noteIndex].beams }
                    .filter { $0.value == .begin || $0.value == .continue }.compactMap(\.fan))
                if fans.count > 1 {
                    result.append(.init(sourceID: source.sourceID, kind: .beam,
                        sourceKindToken: fans.map(\.rawValue).sorted().joined(separator: "/"),
                        reason: .conflictingBeamFan, placeholderPolicy: .omit))
                }
            }
            if appearance.notehead == nil {
                result.append(.init(sourceID: source.sourceID, kind: .notehead,
                    sourceKindToken: note.appearance.notehead.smuflName ?? note.noteheadToken,
                    reason: .unsupportedNoteheadToken, placeholderPolicy: .reserveRhythmicSpace))
            }
            for run in note.appearance.noteheadTextRuns where run.kind == .accidentalText {
                let hasUnsupportedToken = run.accidental?.hasUnsupportedToken == true
                guard hasUnsupportedToken || run.accidental.flatMap(MusicXMLCoreMapping.accidental) == nil else { continue }
                result.append(.init(sourceID: source.sourceID, kind: .accidental,
                    sourceKindToken: hasUnsupportedToken ? run.text : run.style.smuflName ?? run.text,
                    reason: .unsupportedAccidentalToken, placeholderPolicy: .omit))
            }
            if let token = note.appearance.unsupportedNoteTypeSizeToken {
                result.append(.init(sourceID: source.sourceID, kind: .noteSize, sourceKindToken: token,
                    reason: .unsupportedNoteSize, placeholderPolicy: .reserveRhythmicSpace))
            }
            if note.isRest, let position = note.appearance.restDisplayPosition, !position.isValid {
                result.append(.init(sourceID: source.sourceID, kind: .rest, sourceKindToken: "display-step/display-octave",
                    reason: .invalidRestDisplayPosition, placeholderPolicy: .omit))
            }
            if let pitch = note.writtenPitch {
                let symbol: ScoreWrittenAccidental? = switch appearance.accidental {
                case .absent: .init(kind: ScoreAccidentalKind(alter: pitch.alter))
                case let .symbol(value): value
                case .unsupported: nil
                }
                let declared = note.appearance.accidental
                if declared.hasUnsupportedToken || symbol == nil {
                    let reason: Fallback.Reason
                    if declared.hasUnsupportedToken || pitch.accidentalToken != nil || declared.smuflName != nil {
                        reason = .unsupportedAccidentalToken
                    } else if pitch.alter.isFinite && pitch.alter.rounded() != pitch.alter {
                        reason = .microtonalAccidental
                    } else { reason = .unsupportedAccidentalValue }
                    result.append(.init(sourceID: source.sourceID, kind: .accidental,
                        sourceKindToken: declared.hasUnsupportedToken ? declared.rawToken : declared.smuflName ?? pitch.accidentalToken,
                        reason: reason, placeholderPolicy: .omit))
                }
            }
            if note.beams.contains(where: { if case .unsupported = $0.value { return true }; return false }) {
                result.append(.init(sourceID: source.sourceID, kind: .beam,
                    reason: .unsupportedBeamValue, placeholderPolicy: .omit))
            }
            for beam in note.beams where beam.hasUnsupportedFan {
                result.append(.init(sourceID: source.sourceID, kind: .beam, sourceKindToken: beam.fanToken,
                    reason: .unsupportedBeamFan, placeholderPolicy: .omit))
            }
            for tuplet in note.tuplets {
                for token in tuplet.unsupportedDisplayTokens {
                    result.append(.init(sourceID: source.sourceID, sourceNotationID: tuplet.sourceID.map(MusicXMLCoreMapping.notationID),
                        kind: .mark, sourceKindToken: token, reason: .unsupportedTupletDisplay, placeholderPolicy: .omit))
                }
            }
            for declared in note.appearance.articulationAppearances where declared.writtenArticulation == nil {
                result.append(.init(sourceID: source.sourceID, sourceNotationID: declared.sourceID.map(MusicXMLCoreMapping.notationID),
                    kind: .mark, sourceKindToken: declared.rawElementToken, reason: .unsupportedArticulation, placeholderPolicy: .omit))
            }
            for arpeggiate in note.arpeggiates where !arpeggiate.hasSupportedDirection {
                result.append(.init(sourceID: source.sourceID, sourceNotationID: arpeggiate.sourceID.map(MusicXMLCoreMapping.notationID),
                    kind: .mark, reason: .unsupportedArpeggioDirection, placeholderPolicy: .omit))
            }
            let notations = mappedNotes[index].performanceNotations
            let ornamentIDs = Set(notations.compactMap { $0.writtenOrnament == nil ? nil : $0.sourceID })
            for (declared, notation) in zip(note.performanceNotations, notations) {
                let hasSupportedAccidental = notation.writtenAccidentalMark?.hasSupportedAttachment(ornamentIDs: ornamentIDs) == true
                if hasSupportedAccidental, declared.accidental?.hasUnsupportedToken == true {
                    result.append(.init(sourceID: source.sourceID, sourceNotationID: notation.sourceID, kind: .accidental,
                        sourceKindToken: declared.accidental?.rawToken,
                        reason: .unsupportedAccidentalToken, placeholderPolicy: .omit))
                }
                guard notation.writtenOrnament == nil, !notation.isDoubleTremoloEndpoint, notation.noteLineKind == nil,
                      !hasSupportedAccidental, notation.writtenDynamics == nil,
                      notation.writtenPauseAppearance?.writtenArticulation == nil,
                      note.isRest || notation.writtenSingleTremolo == nil else { continue }
                result.append(.init(sourceID: source.sourceID, sourceNotationID: notation.sourceID, kind: .mark,
                    sourceKindToken: declared.kind == .accidentalMark
                        ? declared.line.style.smuflName ?? declared.diagnosticKindToken : declared.diagnosticKindToken,
                    reason: .unsupportedPerformanceNotation, placeholderPolicy: .omit))
            }
        }
        return result
    }
}
