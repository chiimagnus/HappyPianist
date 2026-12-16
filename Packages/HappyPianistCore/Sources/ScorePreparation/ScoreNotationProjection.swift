import MusicXML
import MusicCore
import ScorePerformance

extension ScoreNotationProjection {
    /// Maps written facts once; MusicCore supplies one inactive occurrence per source note.
    public init(
        sourceScore: MusicXMLScore,
        instruments: [MusicXMLLogicalInstrument] = []
    ) throws {
        try self.init(sourceScore: sourceScore, staves: MusicXMLDisplayStaves(score: sourceScore, instruments: instruments))
    }

    init(sourceScore: MusicXMLScore, staves: MusicXMLDisplayStaves) throws {
        let sourceAttributeTimeline = try MusicXMLCoreMapping.attributeTimeline(sourceScore, displayStaffScopes: staves.scopes)
        func projectedStaff(_ scope: MusicXMLScope) throws -> Int { try staves.display(scope) }
        func projectedStaff(_ part: String, _ staff: Int) throws -> Int { try staves.display(part, staff) }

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
        let marks = try Self.marks(from: sourceScore, directionLines: directionLines,
                               staves: staves)
        let attributeChanges = try Self.attributeChanges(
            from: sourceScore, timeline: sourceAttributeTimeline,
            after: canonicalSources.map { sourceScore.notes[$0.noteIndex].tick }.min() ?? 0, staves: staves
        ) + (try Self.referenceAttributeChanges(from: sourceScore,
            timeline: sourceAttributeTimeline, staves: staves))
        let sourceMeasures = Dictionary(grouping: sourceScore.measures, by: \.partID)
            .mapValues { Dictionary(grouping: $0, by: \.measureNumber) }
        let sourceNotes = try canonicalSources.map { canonical in
            let note = sourceScore.notes[canonical.noteIndex]
            let location = MusicXMLCoreMapping.sourceLocation(note, measures: sourceMeasures)
            return try SourceNote(
                id: canonical.sourceID, chordID: canonical.chordID,
                writtenOnTick: note.tick, writtenDurationTicks: note.durationTicks,
                writtenPitch: note.writtenPitch.flatMap(MusicXMLCoreMapping.pitch),
                unpitched: note.unpitched.map(MusicXMLCoreMapping.unpitched),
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
                    atTick: note.tick, partID: note.partID, staffNumber: note.staff ?? 1, atSource: location)?.signature,
                meter: sourceAttributeTimeline.meter(atTick: note.tick, partID: note.partID,
                    staffNumber: note.staff ?? 1, atSource: location),
                clef: sourceAttributeTimeline.clef(atTick: note.tick, partID: note.partID,
                    staffNumber: note.staff ?? 1, atSource: location)?.clef,
                transpose: sourceScore.effectiveTranspose(for: note).map {
                    let doubling: TransposeFact.Doubling? = switch $0.doubling {
                    case .up: .up
                    case .down: .down
                    case nil: nil
                    }
                    return .init(diatonic: $0.diatonic, chromatic: $0.chromatic,
                        octaveChange: $0.octaveChange, doubling: doubling)
                },
                octaveShifts: sourceScore.effectiveOctaveShifts(for: note).map {
                    let kind: ScoreOctaveShiftKind = switch $0.kind {
                    case .up: .up; case .down: .down; case .stop: .stop; case .continue: .continue
                    }
                    return .init(kind: kind, size: $0.size, numberToken: $0.numberToken)
                },
                sourceLocation: location
            )
        }
        let fallbacks = Self.fallbacks(from: canonicalSources, notes: sourceScore.notes, mappedNotes: sourceNotes)
            + sourceScore.writtenFermataEvents.compactMap { event -> Fallback? in
                guard let sourceID = event.sourceNoteID, let appearance = event.appearance,
                      !appearance.isRenderable else { return nil }
                return .init(sourceID: MusicXMLCoreMapping.noteID(sourceID), kind: .mark, sourceKindToken: "fermata",
                             reason: .unsupportedPerformanceNotation, placeholderPolicy: .omit)
            }
        try self.init(
            sourceNotes: sourceNotes, marks: marks,
            wedgeEndpoints: Self.wedgeEndpoints(from: sourceScore, displayStaff: projectedStaff),
            wedgePairing: MusicXMLCoreMapping.wedgePairing(.init(events: sourceScore.writtenWedgeEvents)),
            nonArpeggiatePairing: MusicXMLCoreMapping.nonArpeggiatePairing(associations.nonArpeggiates),
            curveSpans: curves.spans.map(MusicXMLCoreMapping.curveSpan),
            invalidCurveEndpoints: curves.invalidEndpoints.map(MusicXMLCoreMapping.curveEndpoint),
            doubleTremoloSpans: tremolos.spans.map(MusicXMLCoreMapping.doubleTremoloSpan),
            invalidDoubleTremoloEndpoints: tremolos.invalidEndpoints.map(MusicXMLCoreMapping.doubleTremoloEndpoint),
            noteLineSpans: noteLines.spans.map { try MusicXMLCoreMapping.noteLineSpan($0, displayStaff: projectedStaff) },
            invalidNoteLineEndpoints: noteLines.invalidEndpoints.map(MusicXMLCoreMapping.noteLineEndpoint),
            unresolvedBarlineContinuations: noteLines.unresolvedBarlineContinuations.map {
                MusicXMLCoreMapping.barlineContinuation($0, displayStaff: staves.singleDisplayStaff(in: $0.sourceID.measure.partID))
            },
            directionLinePairing: MusicXMLCoreMapping.directionLinePairing(directionLines, displayStaff: projectedStaff),
            writtenBarlines: sourceScore.writtenBarlines.map {
                MusicXMLCoreMapping.barline($0, displayStaff: staves.singleDisplayStaff(in: $0.sourceMeasureID.partID))
            },
            endingPairing: MusicXMLCoreMapping.endingPairing(endings, displayStaff: projectedStaff),
            measureStyleSpans: sourceScore.resolvedMeasureStyles(performedMeasures: sourceScore.measures).map {
                try MusicXMLCoreMapping.measureStyle($0, timeline: sourceAttributeTimeline, displayStaff: projectedStaff)
            },
            staffLayout: try MusicXMLCoreMapping.staffLayout(source: sourceScore, performed: sourceScore,
                                                            staves: staves),
            printLayout: MusicXMLCoreMapping.printLayout(sourceScore, staves: staves),
            performedBarlineContinuations: sourceScore.writtenBarlines.flatMap(\.lineContinuations).map {
                MusicXMLCoreMapping.barlineContinuation($0, displayStaff: staves.singleDisplayStaff(in: $0.sourceID.measure.partID))
            },
            attributeChanges: attributeChanges, fallbacks: fallbacks,
            measureSpans: sourceScore.measures.map(MusicXMLCoreMapping.measure)
        )
    }

    /// Associates this written mapping with the same selected source and its actual traversal.
    public func associatingPerformance(
        plan: ScorePerformancePlan,
        sourceScore: MusicXMLScore,
        performedScore: MusicXMLScore,
        instruments: [MusicXMLLogicalInstrument] = []
    ) throws -> ScoreNotationProjection {
        try associatingPerformance(plan: plan, sourceScore: sourceScore, performedScore: performedScore,
            staves: MusicXMLDisplayStaves(score: sourceScore, instruments: instruments))
    }

    func associatingPerformance(plan: ScorePerformancePlan, sourceScore: MusicXMLScore,
                                performedScore: MusicXMLScore, staves: MusicXMLDisplayStaves) throws -> ScoreNotationProjection {
        let sourceAttributeTimeline = try MusicXMLCoreMapping.attributeTimeline(sourceScore, displayStaffScopes: staves.scopes)
        let performedAttributeTimeline = try MusicXMLCoreMapping.attributeTimeline(performedScore, displayStaffScopes: staves.scopes)
        func projectedStaff(_ scope: MusicXMLScope) throws -> Int { try staves.display(scope) }
        func projectedStaff(_ part: String, _ staff: Int) throws -> Int { try staves.display(part, staff) }
        let directionLines = MusicXMLDirectionLinePairing(
            source: sourceScore.directionLineEndpoints,
            performed: performedScore.directionLineEndpoints,
            measures: performedScore.measures)
        let endings = MusicXMLEndingPairing(
            source: sourceScore.writtenBarlines.flatMap(\.endingEndpoints),
            performed: performedScore.writtenBarlines.flatMap(\.endingEndpoints),
            measures: performedScore.measures)
        let marks = try Self.marks(from: performedScore, directionLines: directionLines,
            staves: staves)
        let attributeChanges = try Self.attributeChanges(
            from: performedScore, timeline: performedAttributeTimeline,
            after: sourceNotes.map(\.writtenOnTick).min() ?? 0, staves: staves)
            + (try Self.referenceAttributeChanges(from: performedScore,
                timeline: performedAttributeTimeline, staves: staves))
        let sourceNoteIDs = Set(sourceNotes.map(\.id))
        let performedMeasures = Dictionary(grouping: performedScore.measures, by: \.partID)
            .mapValues { Dictionary(grouping: $0, by: \.measureNumber) }
        let writtenPositionsByPerformedID = Dictionary(uniqueKeysWithValues: performedScore.notes.compactMap { note in
            note.performedID.map { (MusicXMLCoreMapping.noteOccurrence($0),
                (tick: note.tick, source: MusicXMLCoreMapping.sourceLocation(note, measures: performedMeasures))) }
        })
        var occurrencesByID: [ScoreNoteOccurrenceID: PerformedOccurrence] = [:]
        for event in plan.noteEvents {
            // The plan retains both source chords. Highlight only the member struck
            // on this pulse. Tied notes still share their sustained event.
            let sounding = event.purpose == .tremolo ? [event.performedNoteID] : event.contributingPerformedNoteIDs
            for performedNoteID in sounding {
                let sourceNoteID = performedNoteID.sourceID
                guard sourceNoteIDs.contains(sourceNoteID) else { continue }
                let position = writtenPositionsByPerformedID[performedNoteID]
                let writtenOnTick = position?.tick ?? event.writtenOnTick
                if let existing = occurrencesByID[performedNoteID] {
                    let eventIDs = existing.performanceEventIDs.contains(event.id)
                        ? existing.performanceEventIDs : existing.performanceEventIDs + [event.id]
                    occurrencesByID[performedNoteID] = .init(id: existing.id, sourceNoteID: existing.sourceNoteID,
                        performanceEventIDs: eventIDs, writtenOnTick: min(existing.writtenOnTick, writtenOnTick),
                        handAssignment: existing.handAssignment, sourceLocation: existing.sourceLocation)
                } else {
                    occurrencesByID[performedNoteID] = .init(id: performedNoteID, sourceNoteID: sourceNoteID,
                        performanceEventIDs: [event.id], writtenOnTick: writtenOnTick, handAssignment: event.handAssignment,
                        sourceLocation: position?.source)
                }
            }
        }
        for note in performedScore.notes {
            guard let nativeSourceID = note.sourceID, let nativePerformedID = note.performedID else { continue }
            let sourceID = MusicXMLCoreMapping.noteID(nativeSourceID)
            let performedID = MusicXMLCoreMapping.noteOccurrence(nativePerformedID)
            guard occurrencesByID[performedID] == nil else { continue }
            occurrencesByID[performedID] = .init(id: performedID, sourceNoteID: sourceID,
                performanceEventIDs: [], writtenOnTick: note.tick, handAssignment: .unknown,
                sourceLocation: writtenPositionsByPerformedID[performedID]?.source)
        }
        let performedOccurrences = occurrencesByID.values.sorted {
            $0.writtenOnTick == $1.writtenOnTick
                ? $0.id.description < $1.id.description : $0.writtenOnTick < $1.writtenOnTick
        }
        return try ScoreNotationProjection(
            written: self, performedOccurrences: performedOccurrences, marks: marks,
            wedgeEndpoints: Self.wedgeEndpoints(from: performedScore, displayStaff: projectedStaff),
            wedgePairing: MusicXMLCoreMapping.wedgePairing(.init(events: performedScore.writtenWedgeEvents)),
            directionLinePairing: MusicXMLCoreMapping.directionLinePairing(directionLines, displayStaff: projectedStaff),
            writtenBarlines: performedScore.writtenBarlines.map {
                MusicXMLCoreMapping.barline($0, displayStaff: staves.singleDisplayStaff(in: $0.sourceMeasureID.partID))
            },
            endingPairing: MusicXMLCoreMapping.endingPairing(endings, displayStaff: projectedStaff),
            measureStyleSpans: sourceScore.resolvedMeasureStyles(performedMeasures: performedScore.measures).map {
                try MusicXMLCoreMapping.measureStyle($0, timeline: sourceAttributeTimeline, displayStaff: projectedStaff)
            },
            staffLayout: try MusicXMLCoreMapping.staffLayout(source: sourceScore, performed: performedScore,
                staves: staves),
            performedBarlineContinuations: performedScore.writtenBarlines.flatMap(\.lineContinuations).map {
                MusicXMLCoreMapping.barlineContinuation($0, displayStaff: staves.singleDisplayStaff(in: $0.sourceID.measure.partID))
            },
            attributeChanges: attributeChanges,
            measureSpans: performedScore.measures.map(MusicXMLCoreMapping.measure))
    }

    private static func wedgeEndpoints(from score: MusicXMLScore,
                                       displayStaff: (MusicXMLScope) throws -> Int) throws -> [WedgeEndpoint] {
        let measures = Dictionary(grouping: score.measures, by: \.sourceMeasureID)
        return try score.writtenWedgeEvents.map { event in
            let visits = event.sourceID.flatMap { measures[$0.measureID] } ?? []
            let owner = visits.first { $0.occurrenceIndex == event.performedOccurrenceIndex }
                ?? (visits.count == 1 ? visits.first : nil)
            return .init(source: MusicXMLCoreMapping.wedge(event), staff: try displayStaff(event.scope),
                sourceLocation: MusicXMLCoreMapping.sourceLocation(owner?.occurrenceID, event.sourceReference))
        }
    }

    private static func marks(
        from score: MusicXMLScore, directionLines: MusicXMLDirectionLinePairing,
        staves: MusicXMLDisplayStaves
    ) throws -> [Mark] {
        func projectedStaff(_ scope: MusicXMLScope) throws -> Int {
            try staves.display(scope)
        }
        let measures = Dictionary(grouping: score.measures, by: \.sourceMeasureID)
        let noteMeasures = Dictionary(grouping: score.measures, by: \.partID)
            .mapValues { Dictionary(grouping: $0, by: \.measureNumber) }
        let noteLocations = Dictionary(uniqueKeysWithValues: score.notes.compactMap { note in
            note.performedID.flatMap { id in
                MusicXMLCoreMapping.sourceLocation(note, measures: noteMeasures).map { (MusicXMLCoreMapping.noteOccurrence(id), $0) }
            }
        })
        var marks = try score.resolvedPointDirections(linePairing: directionLines).map { value in
            let event = value.declaration
            return MusicXMLCoreMapping.pointMark(value, displayStaff: try projectedStaff(event.scope),
                sourceLocation: MusicXMLCoreMapping.sourceLocation(event, measures: measures))
        }
        marks.append(contentsOf: try score.resolvedHarmonicNotations().map {
            MusicXMLCoreMapping.harmonicMark($0, displayStaff: try projectedStaff($0.scope))
        })
        marks.append(contentsOf: try score.notes.flatMap { note in
            MusicXMLCoreMapping.notePoints(note, displayStaff: try staves.display(note.partID, note.staff ?? 1))
        })
        marks.append(contentsOf: try score.writtenFermataEvents.enumerated().map { index, event in
            let attachedNoteID = event.sourceNoteID.map {
                ScoreNoteOccurrenceID(sourceID: MusicXMLCoreMapping.noteID($0), occurrenceIndex: event.performedOccurrenceIndex)
            }
            let id = attachedNoteID.map { "fermata:\($0.description):\(event.sourceElementOrdinal)" }
                ?? event.performedID.map {
                    event.sourceElementOrdinal == 0 ? $0.description : "\($0.description):fermata:\(event.sourceElementOrdinal)"
                }
                ?? "fermata-\(event.tick)-\(index)"
            return try Mark(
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
            MusicXMLCoreMapping.barlineMarks($0, displayStaff: staves.singleDisplayStaff(in: $0.sourceMeasureID.partID))
        })
        for index in marks.indices {
            if marks[index].sourceLocation == nil, let note = marks[index].attachedNoteID {
                marks[index].sourceLocation = noteLocations[note]
            }
        }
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
        staves: MusicXMLDisplayStaves
    ) throws -> [AttributeChange] {
        struct Key: Hashable {
            let tick: Int
            let partID: String
            let sourceStaff: Int
            let displayStaff: Int
            let group: ScoreSourceLocation?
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
            var source: ScoreSourceLocation?
        }
        let measures = Dictionary(grouping: score.measures, by: \.partID)
            .mapValues { Dictionary(grouping: $0, by: \.measureNumber) }
        let firstSources = Dictionary(grouping: score.notes.filter { $0.tick == initialTick }, by: \.partID)
            .mapValues { $0.compactMap { MusicXMLCoreMapping.sourceLocation($0, measures: measures) }.min { $1.isAfter($0) } }
        let written = Dictionary(grouping: score.writtenAttributes, by: \.sourceMeasureID)
        func group(_ source: ScoreSourceLocation?) -> ScoreSourceLocation? {
            source.map { .init(measure: $0.measure, elementPath: $0.elementPath.map { Array($0.dropLast()) }) }
        }
        let typedSources = score.clefEvents.compactMap {
            MusicXMLCoreMapping.sourceLocation($0.measureOccurrenceID, $0.sourceReference)
        } + score.keySignatureEvents.compactMap {
            MusicXMLCoreMapping.sourceLocation($0.measureOccurrenceID, $0.sourceReference)
        } + score.timeSignatureEvents.compactMap {
            MusicXMLCoreMapping.sourceLocation($0.measureOccurrenceID, $0.sourceReference)
        }
        var lastTypedPathByGroup: [ScoreSourceLocation: [Int]] = [:]
        for source in typedSources {
            guard let path = source.elementPath, let parent = group(source) else { continue }
            if let previous = lastTypedPathByGroup[parent], !previous.lexicographicallyPrecedes(path) { continue }
            lastTypedPathByGroup[parent] = path
        }
        func context(_ source: ScoreSourceLocation?) -> ScoreSourceLocation? {
            guard let source, let path = source.elementPath else { return source }
            let parent = Array(path.dropLast())
            let sourceID = source.measure.sourceMeasureID
            var paths = written.first { id, _ in
                id.partID == sourceID.partID && id.sourceMeasureIndex == sourceID.sourceMeasureIndex
                    && id.sourceNumberToken == sourceID.sourceNumberToken
            }?.value.compactMap(\.sourceReference).map(\.partwiseElementPath).filter {
                Array($0.dropLast()) == parent
            } ?? []
            // Clef/key/time declarations are typed events, not writtenAttributes.
            // Every child uses the actual parent end, independent of family traversal order.
            if let end = lastTypedPathByGroup[.init(measure: source.measure, elementPath: parent)] {
                paths.append(end)
            }
            return .init(measure: source.measure, elementPath: (paths + [path]).max { $0.lexicographicallyPrecedes($1) })
        }
        var changesByKey: [Key: Changes] = [:]
        func record(tick: Int, partID: String, staff: Int?, kind: ChangedKinds,
                    source: ScoreSourceLocation?, additionalClef: ScoreClef? = nil) throws {
            let source = context(source)
            let followsHeader = source.flatMap { source in
                (firstSources[partID] ?? nil).map(source.isAfter)
            } ?? false
            guard tick > initialTick || followsHeader || additionalClef != nil else { return }
            let sourceStaves = staff.map { [$0] } ?? staves.sourceStaffNumbers[partID] ?? [1]
            for sourceStaff in sourceStaves {
                let key = Key(tick: tick, partID: partID, sourceStaff: sourceStaff,
                    displayStaff: try staves.display(partID, sourceStaff), group: group(source))
                changesByKey[key, default: .init()].kinds.formUnion(kind)
                changesByKey[key, default: .init()].source = source
                if let additionalClef { changesByKey[key, default: .init()].additionalClefs.append(additionalClef) }
            }
        }
        for event in score.clefEvents {
            try record(tick: event.tick, partID: event.scope.partID,
                staff: event.scope.staff ?? event.clef.staffNumber,
                kind: event.clef.isAdditional ? [] : .clef,
                source: MusicXMLCoreMapping.sourceLocation(event.measureOccurrenceID, event.sourceReference),
                additionalClef: event.clef.isAdditional ? MusicXMLCoreMapping.clef(event.clef) : nil)
        }
        for event in score.keySignatureEvents {
            try record(tick: event.tick, partID: event.scope.partID, staff: event.scope.staff, kind: .key,
                source: MusicXMLCoreMapping.sourceLocation(event.measureOccurrenceID, event.sourceReference))
        }
        for event in score.timeSignatureEvents {
            try record(tick: event.tick, partID: event.scope.partID, staff: event.scope.staff, kind: .meter,
                source: MusicXMLCoreMapping.sourceLocation(event.measureOccurrenceID, event.sourceReference))
        }
        func legacyID(_ key: Key) -> String { "attribute-\(key.partID)-\(key.tick)-staff-\(key.displayStaff)" }
        let counts = Dictionary(grouping: changesByKey.keys, by: legacyID).mapValues(\.count)
        return changesByKey.map { key, changes in
            let kinds = changes.kinds
            let clefEvent = kinds.contains(.clef)
                ? timeline.clef(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff, atSource: changes.source) : nil
            let keyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff, atSource: changes.source) : nil
            // An explicit attributes parent precedes its child declarations.
            // A restored visit has no element path: its entering state excludes
            // that real musical position. Neutral inputs retain their tick semantics.
            let previousTick = key.group == nil && key.tick > Int.min ? key.tick - 1 : key.tick
            let includingPreviousPosition = key.group == nil || key.group?.elementPath != nil
            let previousKeyEvent = kinds.contains(.key)
                ? timeline.keySignature(atTick: previousTick, partID: key.partID,
                    staffNumber: key.sourceStaff, atSource: key.group,
                    includingPosition: includingPreviousPosition) : nil
            let precedingClef = keyEvent.flatMap { _ in
                timeline.clef(atTick: previousTick, partID: key.partID, staffNumber: key.sourceStaff,
                    atSource: key.group, includingPosition: includingPreviousPosition)
            }
            let baseID = legacyID(key)
            let suffix = key.group.map {
                "-\($0.measure.occurrenceIndex)-" + ($0.elementPath ?? []).map(String.init).joined(separator: ".")
            } ?? ""
            return .init(id: counts[baseID, default: 0] > 1 ? baseID + suffix : baseID,
                tick: key.tick, staff: key.displayStaff, clef: clefEvent?.clef, additionalClefs: changes.additionalClefs,
                precedingClef: precedingClef?.clef, keySignature: keyEvent?.signature,
                previousKeySignature: previousKeyEvent?.signature, keyCancellation: keyEvent?.cancellation,
                meter: kinds.contains(.meter)
                    ? timeline.meter(atTick: key.tick, partID: key.partID, staffNumber: key.sourceStaff, atSource: changes.source) : nil,
                sourceLocation: changes.source)
        }.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if let a = $0.sourceLocation, let b = $1.sourceLocation {
                if a.isAfter(b) { return false }
                if b.isAfter(a) { return true }
            }
            return $0.staff < $1.staff
        }
    }

    private static func referenceAttributeChanges(
        from score: MusicXMLScore, timeline: ScoreAttributeTimeline,
        staves: MusicXMLDisplayStaves
    ) throws -> [AttributeChange] {
        var changes: [AttributeChange] = []
        for reference in try score.referenceAttributeVisits() {
            let group = reference.group
            let ownerPath = (group.clefs.compactMap(\.sourceReference) + group.keys.compactMap(\.sourceReference)
                + group.meters.compactMap(\.sourceReference)).first.map { Array($0.partwiseElementPath.dropLast()) }
            let location = ScoreSourceLocation(measure: MusicXMLCoreMapping.measure(reference.measure).occurrenceID,
                elementPath: ownerPath)
            let part = group.sourceMeasureID.partID
            let defaultStaves = staves.sourceStaffNumbers[part] ?? [1]
            func sourceStaff(_ event: MusicXMLClefEvent) -> Int { event.scope.staff ?? event.clef.staffNumber }
            var staffNumbers = Set(group.clefs.map(sourceStaff))
            for event in group.keys { staffNumbers.formUnion(event.scope.staff.map { [$0] } ?? defaultStaves) }
            for event in group.meters { staffNumbers.formUnion(event.scope.staff.map { [$0] } ?? defaultStaves) }
            for staff in staffNumbers.sorted() {
                let tick = reference.tick
                let display = try staves.display(part, staff)
                let clefs = group.clefs.filter { sourceStaff($0) == staff }
                let primary = clefs.last { !$0.clef.isAdditional }?.clef
                let additional = clefs.filter { $0.clef.isAdditional }.map(\.clef)
                let key = group.keys.last { $0.scope.staff == staff } ?? group.keys.last { $0.scope.staff == nil }
                let meter = group.meters.last { $0.scope.staff == staff } ?? group.meters.last { $0.scope.staff == nil }
                changes.append(.init(
                    id: "reference-attribute-\(MusicXMLCoreMapping.measure(reference.measure).id)-\(group.sourceOrdinal)-\(display)",
                    tick: tick, staff: display, clef: primary.map(MusicXMLCoreMapping.clef),
                    additionalClefs: additional.map(MusicXMLCoreMapping.clef),
                    precedingClef: timeline.clef(atTick: tick, partID: part, staffNumber: staff, atSource: location)?.clef,
                    keySignature: key.map { MusicXMLCoreMapping.keySignature($0.signature) },
                    previousKeySignature: nil, keyCancellation: key?.cancellation.map(MusicXMLCoreMapping.keyCancellation),
                    meter: meter.map { MusicXMLCoreMapping.meter($0.meter) }, editorial: MusicXMLCoreMapping.editorial(group.editorial),
                    sourceLocation: location))
            }
        }
        return changes.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if let a = $0.sourceLocation, let b = $1.sourceLocation {
                if a.isAfter(b) { return false }
                if b.isAfter(a) { return true }
            }
            return $0.id < $1.id
        }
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
            if let unpitched = note.unpitched, unpitched.position == nil {
                result.append(.init(sourceID: source.sourceID, kind: .unpitched,
                    sourceKindToken: "display-step/display-octave", reason: .invalidUnpitchedDisplayPosition,
                    placeholderPolicy: .reserveRhythmicSpace))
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
            if note.writtenPitch != nil || (note.unpitched != nil && note.appearance.accidental.isExplicit) {
                let symbol: ScoreWrittenAccidental? = switch appearance.accidental {
                case .absent: note.writtenPitch.flatMap { .init(kind: ScoreAccidentalKind(alter: $0.alter)) }
                case let .symbol(value): value
                case .unsupported: nil
                }
                let declared = note.appearance.accidental
                if declared.hasUnsupportedToken || symbol == nil {
                    let reason: Fallback.Reason
                    if declared.hasUnsupportedToken || note.writtenPitch?.accidentalToken != nil || declared.smuflName != nil {
                        reason = .unsupportedAccidentalToken
                    } else if let pitch = note.writtenPitch, pitch.alter.isFinite && pitch.alter.rounded() != pitch.alter {
                        reason = .microtonalAccidental
                    } else { reason = .unsupportedAccidentalValue }
                    result.append(.init(sourceID: source.sourceID, kind: .accidental,
                        sourceKindToken: declared.hasUnsupportedToken ? declared.rawToken : declared.smuflName ?? note.writtenPitch?.accidentalToken,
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
            for declared in note.appearance.articulationAppearances
                where declared.writtenArticulation == nil && declared.pointContent == nil {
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
                      !hasSupportedAccidental, notation.writtenPointRuns == nil,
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
