import Foundation
import MusicCore

struct GrandStaffNotationLayoutService {
    struct Input: Equatable, Sendable {
        let projection: ScoreNotationProjection
        let measureSpans: [ScoreMeasureSpan]
        let usesWrittenPrintLayout: Bool

        init(projection: ScoreNotationProjection, measureSpans: [ScoreMeasureSpan], usesWrittenPrintLayout: Bool = false) {
            self.projection = projection
            self.measureSpans = measureSpans
            self.usesWrittenPrintLayout = usesWrittenPrintLayout
        }
    }

    struct Prepared: Sendable {
        let input: Input
        let metrics: GrandStaffEngravingMetrics
        let staffExtentSteps: [(tick: Int, staffNumber: Int, step: Int)]
        let tremoloHeadroomStaffSpaces: Double
        fileprivate let defaultTick: Double
        fileprivate let items: [GrandStaffNotationItem]
        fileprivate let chords: [GrandStaffNotationChord]
        fileprivate let beams: [GrandStaffNotationBeam]
        fileprivate let ledgerLines: [GrandStaffNotationLedgerLine]
        fileprivate let rests: [GrandStaffNotationRest]
        fileprivate let marks: [GrandStaffNotationMark]
        fileprivate let visibleAttributeChanges: [MeasuredAttributeChange]
        let writtenPointMarks: [GrandStaffNotationMark]
        /// Image decode and extent failures keyed by the original projection mark ID.
        /// The same input retains its owner, element ordinal, locator, and bytes.
        let imageFailures: [String: GrandStaffImageInk.Failure]
        /// Canonical glyph availability failures keyed by the original projection mark ID.
        /// XML/source validity remains the format adapter's responsibility.
        let symbolFailures: [String: GrandStaffSymbolInk.Failure]
        fileprivate let barlinesByTick: [Int: [GrandStaffBarlineLayout.Boundary]]
        fileprivate let spacing: GrandStaffHorizontalSpacingService.Layout
        fileprivate let spanners: [SpannerSegment]
        let wedges: [GrandStaffWedgeSegment]
        let noteLines: [GrandStaffNoteLineSegment]
        let directionLines: [GrandStaffDirectionLineSegment]
        let endings: [GrandStaffEndingSegment]
        let doubleTremolos: [GrandStaffDoubleTremoloSegment]
        let lyrics: GrandStaffLyricLayout
        let figureExtensions: GrandStaffFiguredBassLayout
        let contentExtentSteps: [(tick: Int, staffNumber: Int, step: Int)]
        fileprivate let measureStyleSymbols: [GrandStaffMeasureStyleLayout.Symbol]
        fileprivate let eventIDsByOccurrenceID: [String: [ScorePerformanceNoteEventID]]
        fileprivate let handsByEventID: [ScorePerformanceNoteEventID: ScoreHand]

        func relatedExtentTicks(overlapping range: Range<Int>) -> Set<Int> {
            let tremoloTicks = doubleTremolos.filter {
                $0.occurrence.startTick < range.upperBound && $0.occurrence.stopTick >= range.lowerBound
            }.flatMap { [$0.occurrence.startTick, $0.occurrence.stopTick] }
            let tupletTicks = spanners.filter {
                $0.kind == .tuplet && ($0.start?.tick ?? Int.min) < range.upperBound
                    && ($0.end?.tick ?? Int.max) >= range.lowerBound
            }.flatMap { [$0.start?.tick, $0.end?.tick].compactMap { $0 } }
            let lyricTicks = lyrics.connectors.filter {
                $0.ticks.lowerBound < range.upperBound && $0.ticks.upperBound >= range.lowerBound
            }.flatMap { [$0.ticks.lowerBound, $0.ticks.upperBound] }
            let figureTicks = figureExtensions.segments.filter {
                $0.ticks.lowerBound < range.upperBound && $0.ticks.upperBound >= range.lowerBound
            }.flatMap { [$0.ticks.lowerBound, $0.ticks.upperBound] }
            return Set(tremoloTicks + tupletTicks + lyricTicks + figureTicks)
        }
    }

    fileprivate struct MeasuredAttributeChange: Sendable {
        let source: ScoreNotationProjection.AttributeChange
        let clefPlacements: [GrandStaffClefInk.Placement]
        let clefsBeforeBarline: [GrandStaffClefInk.Placement]
        var meterInk: GrandStaffMeterInk.Placement?
        let keyLayout: GrandStaffKeyLayout
        var hasInline: Bool
        var leftExtent: Double
        var rightExtent: Double
        var groupMeters: [GrandStaffGroupMeterInk] = []
        var meterOrigin: Double = 0
        var inlineOffset: Double = 0
    }

    private struct ChordKey: Hashable {
        let performedSourceID: String
    }

    private struct ChordCandidate {
        let id: String
        let tick: Int
        let xPosition: Double
        let bodyItems: [GrandStaffNotationItem]
        let componentItems: [GrandStaffNotationItem]
        let noteType: ScoreNoteType

        var items: [GrandStaffNotationItem] { bodyItems + componentItems }
    }

    private struct BeamMembership: Equatable {
        let id: String
        let level: Int
        let value: ScoreBeamValue
        let fan: ScoreBeamFan?
    }

    private struct BeamChord {
        let id: String
        let tick: Int
        var memberships: [BeamMembership]
        var colorsByGroupID: [String: UInt32] = [:]
    }

    private struct NotationFacts {
        let chordID: String
        let stem: ScoreStem
        let stemStyle: ScoreWrittenStyle
        let noteARGB: UInt32?
        let meter: ScoreMeter?
        let graceSlash: Bool
        let singleTremolos: [GrandStaffSingleTremolo]
        let printsLedgerLines: Bool
        let isBodyVisible: Bool
        let dotStyles: [ScoreWrittenStyle]
    }

    private struct RestBreak {
        let tick: Int
        let staffNumber: Int
        let voice: Int
    }

    private struct AccidentalMeasureKey: Hashable {
        let partID: String
        let sourceMeasureIndex: Int
        let occurrenceIndex: Int
        let staffNumber: Int
    }

    private struct AccidentalPitchKey: Hashable {
        let step: String
        let octave: Int
    }

    fileprivate enum SpannerKind: String, Hashable {
        case tie
        case slur
        case tuplet
    }

    fileprivate struct SpannerKey: Hashable {
        let kind: SpannerKind
        let partID: String
        let voice: Int
        let groupID: String?
        let reference: Bool
    }

    fileprivate struct SpannerEndpoint {
        let id: String
        let sourceOrdinal: Int
        let occurrenceID: String
        let tick: Int
        let staffNumber: Int
        let key: SpannerKey
        let numberToken: String?
        let placement: ScorePlacement?
        let bracket: Bool?
        let tupletDisplay: GrandStaffTupletDisplay?
        let role: ScoreCurvePairing.Role?
        let tupletRole: ScoreTuplet.Role?
        let curveAppearance: ScoreCurveAppearance
        let editorial: ScoreEditorial?
        let isVisible: Bool
    }

    fileprivate struct SpannerSegment {
        let kind: SpannerKind
        let start: SpannerEndpoint?
        let end: SpannerEndpoint?
        var nestingLevel: Int = 0
        var inheritedCurveAppearances: [ScoreCurveAppearance] = []
        var preparedCurveAppearance: GrandStaffCurveAppearance? = nil
        var preparedTupletDisplay: GrandStaffTupletDisplay? = nil

        func curveAppearance(metrics: GrandStaffEngravingMetrics, inherited: [ScoreEditorial?]) -> GrandStaffCurveAppearance {
            var outgoing = start?.curveAppearance ?? .init()
            if start?.role == .continuation {
                outgoing.controlX = kind == .slur ? outgoing.secondControlX : nil
                outgoing.controlY = kind == .slur ? outgoing.secondControlY : nil
            }
            let style = GrandStaffEditorialStyle([start?.editorial, end?.editorial] + inherited, metrics: metrics)
            let endStyle = GrandStaffEditorialStyle([end?.editorial, start?.editorial] + inherited, metrics: metrics)
            let height = (kind == .tie ? 0.65 : 1.4) * style.scale
            let leading = start?.role != .continuation
                ? style.endpointEnclosure(height: height, side: .left, metrics: metrics) : .init()
            let trailing = end?.role != .continuation
                ? endStyle.endpointEnclosure(height: height, side: .right, metrics: metrics) : .init()
            return .init(start: outgoing,
                end: start?.role == .letRing ? .init() : end?.curveAppearance ?? .init(),
                inherited: inheritedCurveAppearances, editorial: style,
                leadingEnclosure: leading, trailingEnclosure: trailing)
        }

        var hasVisibleEndpoints: Bool {
            start?.isVisible != false && end?.isVisible != false
        }
    }

    private struct TupletNestingScope: Hashable {
        let partID: String
        let staffNumber: Int
        let voice: Int
        let isAbove: Bool
    }

    private struct TupletNestingInterval {
        let index: Int
        let start: SpannerEndpoint
        let end: SpannerEndpoint

        func encloses(_ other: Self) -> Bool {
            guard start.tick <= other.start.tick, end.tick >= other.end.tick else { return false }
            if start.tick < other.start.tick || end.tick > other.end.tick { return true }
            // Identical tick ranges are not evidence of nesting by themselves.
            // For the same written endpoints, reversed notation order establishes it.
            return start.occurrenceID == other.start.occurrenceID &&
                end.occurrenceID == other.end.occurrenceID &&
                start.sourceOrdinal < other.start.sourceOrdinal &&
                end.sourceOrdinal > other.end.sourceOrdinal
        }
    }

    private struct ClippedSpannerSegment {
        let segment: SpannerSegment
        let startXPosition: Double
        let endXPosition: Double
        let continuesFromPrevious: Bool
        let continuesToNext: Bool
        let retainedStartID: String?
        let retainedEndID: String?
    }

    private let visibleOverscan: Double = 0.18
    private let metrics: GrandStaffEngravingMetrics
    private let chordLayoutService: GrandStaffChordLayoutService
    private let horizontalSpacingService = GrandStaffHorizontalSpacingService()

    init() {
        self.init(metrics: .init())
    }

    private init(metrics: GrandStaffEngravingMetrics) {
        self.metrics = metrics
        self.chordLayoutService = .init(metrics: metrics)
    }

    func makeLayout(
        projection: ScoreNotationProjection,
        overlay: ScoreNotationProjection.Overlay = .empty,
        measureSpans: [ScoreMeasureSpan] = [],
        context: GrandStaffNotationContext? = nil,
        viewportWidthStaffSpaces: Double = 36,
        scrollTick: Double? = nil
    ) -> GrandStaffNotationLayout {
        makeLayout(
            prepared: prepare(input: Input(projection: projection, measureSpans: measureSpans)),
            overlay: overlay,
            context: context,
            viewportWidthStaffSpaces: viewportWidthStaffSpaces,
            scrollTick: scrollTick
        )
    }

    func prepare(input: Input) -> Prepared {
        Self(metrics: .init(printLayout: input.projection.printLayout)).prepareScore(input: input)
    }

    private func prepareScore(input: Input) -> Prepared {
        let projection = input.projection
        let measureStyles = GrandStaffMeasureStyleLayout.prepare(projection)
        let staffLayout = projection.staffLayout
        let sourceNotesByID = Dictionary(uniqueKeysWithValues: projection.sourceNotes.map { ($0.id, $0) })
        let occurrences = projection.performedOccurrences.compactMap { occurrence -> LayoutOccurrence? in
            guard !measureStyles.hiddenIDs.contains(occurrence.id.description),
                  let source = sourceNotesByID[occurrence.sourceNoteID] else { return nil }
            return LayoutOccurrence(
                performedID: occurrence.id,
                occurrenceID: occurrence.id.description,
                source: source,
                staffNumber: resolvedStaffNumber(source.staff),
                voice: source.voice,
                hand: occurrence.handAssignment.hand,
                tick: occurrence.writtenOnTick
            )
        }
        let unresolvedNotes = occurrences.compactMap { occurrence -> LayoutNote? in
            let source = occurrence.source
            guard source.isRest == false,
                  let noteType = source.writtenRhythm?.resolvedNoteType
            else {
                return nil
            }
            let dotCount = source.appearance.printsDots(isObjectVisible: source.isPrintObjectVisible)
                ? source.writtenRhythm?.dotCount ?? 0 : 0
            let printsLedgerLines = source.appearance.printsLedgerLines(isObjectVisible: source.isPrintObjectVisible)
            let definition = staffLayout.pianoDefinition(staffNumber: occurrence.staffNumber, atTick: occurrence.tick)
            let dimensions = GrandStaffStaffGeometry.Dimensions(definition)
            guard dimensions.hasStaffCoordinates, dimensions.hasInkCoordinates,
                  let pitchStep = noteStaffStep(source, staffNumber: occurrence.staffNumber,
                    lineCount: definition.lineCount) else { return nil }
            guard source.isPrintObjectVisible || dotCount > 0 || (printsLedgerLines
                && !ledgerStaffSteps(for: pitchStep, lineCount: definition.lineCount).isEmpty) else { return nil }
            let noteSize = source.appearance.effectiveSize(isGrace: source.isGrace, isCue: source.isCue)
            let style = measureStyles.rhythmicSlashes[occurrence.occurrenceID]
            let baseInk: GrandStaffNoteheadInk?
            if let style {
                let ink = GrandStaffMeasureStyleLayout.slashInk(type: noteType, attributes: .init())
                baseInk = .measuredGlyph(token: ink.token, path: ink.path)
            } else {
                baseInk = noteType.noteheadInk(written: source.appearance.notehead, filled: source.appearance.filled)
            }
            return LayoutNote(
                performedID: occurrence.performedID,
                occurrenceID: occurrence.occurrenceID,
                staffNumber: occurrence.staffNumber,
                voice: occurrence.voice,
                hand: occurrence.hand,
                tick: occurrence.tick,
                fingerings: style != nil ? [] : source.fingerings.filter { $0.appearance.isPrintObjectVisible },
                chordID: occurrence.chordOccurrenceID.description,
                stem: style != nil && source.stem == .none ? .unspecified : source.stem,
                meter: source.meter,
                noteType: noteType,
                noteheadInk: baseInk,
                appearance: source.appearance,
                durationTicks: source.writtenDurationTicks,
                writtenPitch: source.writtenPitch,
                staffStep: pitchStep,
                clef: source.clef,
                keySignature: source.keySignature,
                displayedAccidental: nil,
                isGrace: source.isGrace,
                noteSize: noteSize,
                graceSlash: source.graceSlash,
                articulations: source.writtenArticulations,
                dotCount: dotCount,
                isBodyVisible: source.isPrintObjectVisible,
                printsLedgerLines: style == nil && printsLedgerLines,
                measureStyle: style
            )
        }
        // Accidental state belongs to written notes, including those on a staff
        // omitted from printing. Suppress their visible geometry only afterwards.
        func drawsInk(_ staff: Int, _ tick: Int) -> Bool {
            let definition = staffLayout.pianoDefinition(staffNumber: staff, atTick: tick)
            let dimensions = GrandStaffStaffGeometry.Dimensions(definition)
            return definition.printsStaff && dimensions.hasStaffCoordinates
                && dimensions.hasInkCoordinates && dimensions.inkScale > 0
        }
        let layoutNotes = resolvingDisplayedAccidentals(unresolvedNotes).filter { drawsInk($0.staffNumber, $0.tick) }
        let visibleOccurrences = occurrences.filter { drawsInk($0.staffNumber, $0.tick) }
        return prepare(input: input, notes: layoutNotes, occurrences: visibleOccurrences,
            spacingOccurrences: occurrences, measureStyles: measureStyles)
    }

    private struct LayoutOccurrence {
        let performedID: ScoreNoteOccurrenceID
        let occurrenceID: String
        let source: ScoreNotationProjection.SourceNote
        let staffNumber: Int
        let voice: Int
        let hand: ScoreHand
        let tick: Int

        var chordOccurrenceID: ScoreNoteOccurrenceID {
            .init(sourceID: source.chordID, occurrenceIndex: performedID.occurrenceIndex)
        }
    }

    private struct LayoutNote {
        let performedID: ScoreNoteOccurrenceID
        let occurrenceID: String
        let staffNumber: Int
        let voice: Int
        let hand: ScoreHand
        let tick: Int
        let fingerings: [ScoreWrittenFingering]
        let chordID: String
        let stem: ScoreStem
        let meter: ScoreMeter?
        let noteType: ScoreNoteType
        let noteheadInk: GrandStaffNoteheadInk?
        let appearance: ScoreNoteAppearance
        let durationTicks: Int
        let writtenPitch: ScoreWrittenPitch?
        let staffStep: Int
        let clef: ScoreClef?
        let keySignature: ScoreKeySignature?
        var displayedAccidental: GrandStaffAccidental?
        let isGrace: Bool
        let noteSize: ScoreNoteSize
        let graceSlash: Bool
        let articulations: [ScoreArticulationAppearance]
        let dotCount: Int
        let isBodyVisible: Bool
        let printsLedgerLines: Bool
        let measureStyle: ScoreMeasureStyleSpan?
    }

    private func prepare(
        input: Input,
        notes: [LayoutNote],
        occurrences: [LayoutOccurrence],
        spacingOccurrences: [LayoutOccurrence],
        measureStyles: GrandStaffMeasureStyleLayout.Prepared
    ) -> Prepared {
        let staffLayout = input.projection.staffLayout
        func visible(_ staff: Int, _ tick: Int) -> Bool {
            staffLayout.pianoDefinition(staffNumber: staff, atTick: tick).printsStaff
        }
        let sourceMarks = input.projection.marks.filter { mark in
            mark.staff.map { visible(resolvedStaffNumber($0), mark.tick) } ?? true
        }
        let sourceAttributeChanges = input.projection.attributeChanges.filter { visible($0.staff, $0.tick) }
        let measureSpans = input.measureSpans
        let (chordBuild, beamChords, doubleTremoloVisits) = prepareChords(
            notes: notes, occurrences: occurrences, measureSpans: measureSpans, staffLayout: staffLayout,
            beamOccurrences: input.projection.beamOccurrences, doubleTremoloPairing: input.projection.doubleTremoloPairing)
        let rests = prepareRests(occurrences: occurrences, staffLayout: staffLayout,
            beamChords: beamChords, beams: chordBuild.beams, chords: chordBuild.chords)
        let (rawMarks, bodyItems, imageFailures, symbolFailures) = prepareMarks(occurrences: occurrences, sourceMarks: sourceMarks,
            items: chordBuild.items, chords: chordBuild.chords, beams: chordBuild.beams, rests: rests,
            nonArpeggiatePairing: input.projection.nonArpeggiatePairing, staffLayout: staffLayout)
        let (barlinesByTick, measuredAttributes, barlineExtents) =
            prepareBoundaries(measureSpans: measureSpans, writtenBarlines: input.projection.writtenBarlines,
                sourceMarks: sourceMarks, sourceAttributeChanges: sourceAttributeChanges, rawMarks: rawMarks,
                measureStyles: measureStyles, staffLayout: staffLayout)
        return prepareScoreLayout(input: input, occurrences: occurrences, spacingOccurrences: spacingOccurrences,
            measureStyles: measureStyles, sourceMarks: sourceMarks, sourceAttributeChanges: sourceAttributeChanges,
            chordBuild: chordBuild, beamChords: beamChords, doubleTremoloVisits: doubleTremoloVisits,
            rests: rests, rawMarks: rawMarks, bodyItems: bodyItems, imageFailures: imageFailures, symbolFailures: symbolFailures,
            barlinesByTick: barlinesByTick, measuredAttributes: measuredAttributes, barlineExtents: barlineExtents)
    }

    private func prepareScoreLayout(
        input: Input, occurrences: [LayoutOccurrence], spacingOccurrences: [LayoutOccurrence],
        measureStyles: GrandStaffMeasureStyleLayout.Prepared,
        sourceMarks: [ScoreNotationProjection.Mark], sourceAttributeChanges: [ScoreNotationProjection.AttributeChange],
        chordBuild: ChordBuild, beamChords: [String: BeamChord],
        doubleTremoloVisits: [ScoreDoubleTremoloPairing.Occurrence], rests: [GrandStaffNotationRest],
        rawMarks: [GrandStaffNotationMark], bodyItems: [GrandStaffNotationItem],
        imageFailures: [String: GrandStaffImageInk.Failure], symbolFailures: [String: GrandStaffSymbolInk.Failure],
        barlinesByTick: [Int: [GrandStaffBarlineLayout.Boundary]], measuredAttributes: [MeasuredAttributeChange],
        barlineExtents: [Int: Double]
    ) -> Prepared {
        let staffLayout = input.projection.staffLayout
        let measureSpans = input.measureSpans
        let positionedMarks = resolveHarmonicVerticalPositions(rawMarks)
        let lyricAnchors: [GrandStaffLyricLayout.Anchor] = if occurrences.contains(where: { !$0.source.appearance.lyrics.isEmpty }) {
            GrandStaffLyricLayout.measure(notes: occurrences.map {
                .init(id: $0.performedID, tick: $0.tick, staff: $0.staffNumber, voice: $0.voice, source: $0.source)
            }, items: chordBuild.items, chords: chordBuild.chords, beamedChordIDs: Set(chordBuild.beams.flatMap(\.chordIDs)),
                rests: rests, marks: positionedMarks, measures: measureSpans,
                staffLayout: staffLayout, paper: input.usesWrittenPrintLayout, metrics: metrics)
        } else { [] }
        let contentExtents = GrandStaffLyricLayout.measuredExtentSteps(lyricAnchors, metrics: metrics)
            + harmonicExtentSteps(positionedMarks)
            + GrandStaffFiguredBassLayout.measuredExtentSteps(marks: positionedMarks, staffLayout: staffLayout, metrics: metrics)
        let spanners = pairedTupletSegments(occurrences: occurrences) +
            curveSegments(pairing: input.projection.curvePairing, occurrences: occurrences)
        let staffExtents = preparedStaffExtents(occurrences: occurrences, measureStyles: measureStyles,
            rests: rests, items: chordBuild.items, chords: chordBuild.chords, spanners: spanners,
            contentExtents: contentExtents, measuredAttributes: measuredAttributes, staffLayout: staffLayout)
        let rawMarks = measureVerticalMarkBounds(positionedMarks, input: input,
            staffExtents: staffExtents, contentExtents: contentExtents)
        var measuredAttributes = measuredAttributes
        measureGroupMeters(&measuredAttributes, input: input, staffExtents: staffExtents, contentExtents: contentExtents)
        let (attributeGroups, barlineLeftExtents, barlineRightExtents) = positionAttributeColumns(&measuredAttributes, barlineExtents: barlineExtents)
        let naturalSpacing = horizontalSpacingService.makeLayout(
            rhythmicColumns: rhythmicColumns(
                items: chordBuild.items,
                chords: chordBuild.chords,
                rests: rests,
                ledgerLines: chordBuild.ledgerLines,
                marks: rawMarks, staffLayout: staffLayout
            ) + invisibleSpacingColumns(occurrences: spacingOccurrences, items: chordBuild.items, rests: rests,
                staffLayout: staffLayout) + measureStyles.columns + GrandStaffLyricLayout.columns(lyricAnchors),
            barlineTicks: Set(barlinesByTick.keys),
            attributeTicks: Set(attributeGroups.keys),
            barlineExtentsByTick: barlineRightExtents,
            barlineLeftExtentsByTick: barlineLeftExtents,
            attributeLeftExtentsByTick: attributeGroups.mapValues { $0.map(\.leftExtent).max() ?? 1.1 },
            attributeRightExtentsByTick: attributeGroups.mapValues { $0.map { $0.rightExtent + $0.inlineOffset }.max() ?? 1.1 }
        )
        let spacing = if input.usesWrittenPrintLayout {
            naturalSpacing.applyingWrittenMeasures(writtenMeasureSpacings(input))
        } else { naturalSpacing }
        let resolvedMarks = resolveHarmonicMarks(rawMarks, spacing: spacing, items: bodyItems,
            rests: rests, measureSpans: measureSpans)
        let lyrics = GrandStaffLyricLayout.prepare(lyricAnchors, spacing: spacing, metrics: metrics)
        let figureExtensions = GrandStaffFiguredBassLayout.prepare(marks: resolvedMarks, spacing: spacing, metrics: metrics)
        // Derive an extent from the complete prepared score, not the scrolling window.
        let tremoloMetrics = metrics
        let tremoloHeadroom = chordBuild.chords.lazy.filter { !$0.singleTremolos.isEmpty || $0.doubleTremoloStrokes > 0 }.map { chord in
            chord.tremoloStemLength(beamed: false, metrics: tremoloMetrics)
                * chord.glyphScale(metrics: tremoloMetrics)
        }.max() ?? 0
        let noteLineAnchors = input.projection.noteLinePairing.occurrences.isEmpty ? [:] :
            Dictionary(uniqueKeysWithValues: occurrences.compactMap { occurrence -> (ScoreNoteOccurrenceID, GrandStaffNoteLineLayout.Anchor)? in
                guard let step = measureStyles.rhythmicSlashes[occurrence.occurrenceID] != nil
                        ? staffCenter(occurrence.staffNumber, occurrence.tick, staffLayout: staffLayout)
                        : noteStaffStep(occurrence.source, staffNumber: occurrence.staffNumber,
                            lineCount: staffLayout.pianoDefinition(staffNumber: occurrence.staffNumber, atTick: occurrence.tick).lineCount) else { return nil }
                return (occurrence.performedID, .init(tick: occurrence.tick, staff: occurrence.staffNumber, staffStep: step))
            })
        return Prepared(
            input: input, metrics: metrics,
            staffExtentSteps: staffExtents,
            tremoloHeadroomStaffSpaces: tremoloHeadroom,
            defaultTick: Double([occurrences.first?.tick, measureStyles.symbols.map(\.startTick).min()]
                .compactMap { $0 }.min() ?? sourceMarks.first?.tick ?? sourceAttributeChanges.first?.tick ?? 0),
            items: chordBuild.items,
            chords: chordBuild.chords,
            beams: preparedBeamFans(chordBuild.beams, beamChords: beamChords, spacing: spacing),
            ledgerLines: chordBuild.ledgerLines,
            rests: rests,
            marks: resolvedMarks,
            visibleAttributeChanges: measuredAttributes,
            writtenPointMarks: resolvedMarks.filter { $0.hasWrittenPointGeometry(metrics: metrics) || $0.verticalMarkHorizontalBounds != nil },
            imageFailures: imageFailures, symbolFailures: symbolFailures,
            barlinesByTick: barlinesByTick,
            spacing: spacing,
            spanners: spanners,
            wedges: GrandStaffWedgeLayout.prepare(
                endpoints: input.projection.wedgeEndpoints, pairing: input.projection.wedgePairing, measures: measureSpans, spacing: spacing, staffLayout: staffLayout, metrics: metrics
            ),
            noteLines: GrandStaffNoteLineLayout.prepare(pairing: input.projection.noteLinePairing,
                anchors: noteLineAnchors, items: bodyItems, marks: resolvedMarks, spacing: spacing,
                writtenBarlines: input.projection.writtenBarlines, staffLayout: staffLayout, metrics: metrics),
            directionLines: GrandStaffDirectionLineLayout.prepare(
                pairing: input.projection.directionLinePairing, marks: resolvedMarks, spacing: spacing, staffLayout: staffLayout, metrics: metrics),
            endings: GrandStaffEndingLayout.prepare(pairing: input.projection.endingPairing,
                marks: resolvedMarks, spacing: spacing, metrics: metrics),
            doubleTremolos: GrandStaffDoubleTremoloLayout.prepare(occurrences: doubleTremoloVisits,
                chords: chordBuild.chords, items: bodyItems, spacing: spacing, staffLayout: staffLayout, metrics: metrics),
            lyrics: lyrics, figureExtensions: figureExtensions, contentExtentSteps: contentExtents,
            measureStyleSymbols: measureStyles.symbols,
            eventIDsByOccurrenceID: Dictionary(uniqueKeysWithValues: input.projection.performedOccurrences.map {
                let id = $0.id.description
                let events = measureStyles.extraEvents[id].map { Array($0).sorted { $0.description < $1.description } }
                    ?? $0.performanceEventIDs
                return (id, events)
            }),
            handsByEventID: Dictionary(input.projection.performedOccurrences.flatMap { occurrence in
                occurrence.performanceEventIDs.map { ($0, occurrence.handAssignment.hand) }
            }, uniquingKeysWith: { a, b in a == b ? a : .unknown })
        )
    }

    private func resolveHarmonicVerticalPositions(_ marks: [GrandStaffNotationMark]) -> [GrandStaffNotationMark] {
        marks.compactMap { mark in
            guard let ink = mark.pointInk, let geometry = ink.harmonicGeometry else { return mark }
            let baseline = mark.pointBaselineFromStaffBottom(metrics: metrics)
            guard let resolved = geometry.resolve(source: ink.source, metrics: metrics,
                staffTopY: mark.dimensions.height + baseline, baseline: baseline) else { return nil }
            return copy(mark: mark, xPosition: mark.xPosition, pointInk: resolved)
        }
    }

    private func harmonicExtentSteps(_ marks: [GrandStaffNotationMark]) -> [(tick: Int, staffNumber: Int, step: Int)] {
        marks.flatMap { mark in
            guard let ink = mark.pointInk, ink.harmonicGeometry != nil else { return [(Int, Int, Int)]() }
            let baseline = mark.pointBaselineFromStaffBottom(metrics: metrics)
            return mark.dimensions.staffSteps(lower: ink.bounds.minY - baseline, upper: ink.bounds.maxY - baseline)
                .map { (mark.tick, mark.staffNumber, $0) }
        }
    }

    private func resolveHarmonicMarks(_ marks: [GrandStaffNotationMark],
        spacing: GrandStaffHorizontalSpacingService.Layout, items: [GrandStaffNotationItem],
        rests: [GrandStaffNotationRest], measureSpans: [ScoreMeasureSpan]) -> [GrandStaffNotationMark] {
        func musical(_ tick: Int) -> Double {
            spacing.rhythmicPositionsByTick[tick] ?? spacing.position(at: Double(tick))
        }
        return marks.compactMap { mark in
            guard let ink = mark.pointInk, let geometry = ink.harmonicGeometry else { return mark }
            let source = ink.source
            let column: Double
            if mark.writtenPosition?.defaultX != nil {
                column = spacing.barlinePositionsByTick[source.horizontalOriginTick]
                    ?? spacing.position(at: Double(source.horizontalOriginTick))
            } else if let rest = rests.first(where: { $0.id == mark.attachedRestID && $0.tick == mark.tick }),
                      rest.isMeasureRest, let measure = measureSpans.first(where: { $0.startTick <= rest.tick && rest.tick < $0.endTick }) {
                column = ((spacing.barlinePositionsByTick[measure.startTick] ?? musical(measure.startTick))
                    + (spacing.barlinePositionsByTick[measure.endTick] ?? musical(measure.endTick))) / 2
            } else { column = musical(mark.tick) }
            let x = column + (mark.writtenXOffset ?? mark.rightOffsetStaffSpaces ?? 0)
            let musicalTick = source.musicalOriginTick ?? mark.tick
            var musicalX = musical(musicalTick)
            var noteRightX = musicalX
            if let item = items.first(where: { $0.id == mark.attachedItemID && $0.tick == musicalTick }) {
                let bounds = item.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
                let scale = item.glyphScale(metrics: metrics) * mark.dimensions.inkScale
                noteRightX = musicalX + (item.noteheadXOffset * metrics.noteheadColumnWidth + bounds.maxX) * scale
                musicalX += (item.noteheadXOffset * metrics.noteheadColumnWidth + bounds.minX) * scale
            } else if let rest = rests.first(where: { $0.id == mark.attachedRestID && $0.tick == musicalTick }),
                      let bounds = rest.glyphToken.flatMap(metrics.bounds) {
                let scale = rest.glyphScale(metrics: metrics) * mark.dimensions.inkScale
                noteRightX = musicalX + bounds.maxX * scale
                musicalX += bounds.minX * scale
            }
            let baseline = mark.pointBaselineFromStaffBottom(metrics: metrics)
            guard let resolved = geometry.resolve(source: source, metrics: metrics,
                anchor: .init(originX: x, musicalX: musicalX, noteRightX: noteRightX),
                staffTopY: mark.dimensions.height + baseline, baseline: baseline) else { return nil }
            return copy(mark: mark, xPosition: mark.xPosition, pointInk: resolved)
        }
    }

    private typealias ChordBuild = (
        items: [GrandStaffNotationItem], chords: [GrandStaffNotationChord],
        beams: [GrandStaffNotationBeam], ledgerLines: [GrandStaffNotationLedgerLine]
    )

    private func prepareChords(
        notes: [LayoutNote], occurrences: [LayoutOccurrence], measureSpans: [ScoreMeasureSpan],
        staffLayout: ScoreStaffLayout, beamOccurrences: ScoreBeamOccurrences,
        doubleTremoloPairing: ScoreDoubleTremoloPairing
    ) -> (build: ChordBuild, beamChords: [String: BeamChord], tremolos: [ScoreDoubleTremoloPairing.Occurrence]) {
        let notationFactsByOccurrenceID = prepareNotationFacts(notes: notes, occurrences: occurrences)
        let rawItems = prepareRawItems(notes: notes, staffLayout: staffLayout)

        let restBreaks = occurrences.compactMap { occurrence -> RestBreak? in
            guard occurrence.source.isRest else { return nil }
            return RestBreak(
                tick: occurrence.tick,
                staffNumber: occurrence.staffNumber,
                voice: occurrence.voice
            )
        }
        let beamChords = beamChords(occurrences: occurrences, association: beamOccurrences)
        var chordBuild = buildChordsAndBeams(
            items: rawItems,
            textRunsByOccurrenceID: Dictionary(uniqueKeysWithValues: notes.compactMap { note in
                note.measureStyle != nil || note.appearance.noteheadTextRuns.isEmpty ? nil : (note.occurrenceID, note.appearance.noteheadTextRuns)
            }),
            notationFactsByOccurrenceID: notationFactsByOccurrenceID,
            beamChords: beamChords,
            measureSpans: measureSpans,
            restBreaks: restBreaks,
            staffLayout: staffLayout
        )
        let doubleTremoloVisits = GrandStaffDoubleTremoloLayout.visibleOccurrences(
            doubleTremoloPairing, chords: chordBuild.chords)
        if !doubleTremoloVisits.isEmpty {
            var strokesByChordID: [String: Int] = [:]
            var stylesByChordID: [String: GrandStaffEditorialStyle] = [:]
            for visit in doubleTremoloVisits {
                let style = GrandStaffEditorialStyle((visit.span.startEndpoints + visit.span.stopEndpoints).map { $0.notation.editorial },
                    metrics: metrics)
                for id in [visit.startChordID, visit.stopChordID] {
                    let key = "chord-\(id.description)"
                    strokesByChordID[key] = visit.span.strokes
                    stylesByChordID[key] = style
                }
            }
            for index in chordBuild.chords.indices {
                chordBuild.chords[index].doubleTremoloStrokes = strokesByChordID[chordBuild.chords[index].id] ?? 0
                chordBuild.chords[index].doubleTremoloEditorial = stylesByChordID[chordBuild.chords[index].id] ?? .init()
            }
        }
        return (chordBuild, beamChords, doubleTremoloVisits)
    }

    private func prepareNotationFacts(
        notes: [LayoutNote], occurrences: [LayoutOccurrence]
    ) -> [String: NotationFacts] {
        let tremolosByOccurrenceID: [String: [GrandStaffSingleTremolo]] = Dictionary(uniqueKeysWithValues: occurrences.compactMap { occurrence in
            let signs = occurrence.source.performanceNotations.compactMap { GrandStaffSingleTremolo(notation: $0, metrics: metrics) }
            return signs.isEmpty ? nil : (occurrence.occurrenceID, signs)
        })
        let notationFactsByOccurrenceID = Dictionary(uniqueKeysWithValues: notes.map { note in
            var stemStyle = note.appearance.stemStyle
            if note.measureStyle != nil {
                stemStyle.color = nil
                stemStyle.declaredFields.remove(.color)
            }
            return (
                note.occurrenceID,
                NotationFacts(
                    chordID: note.chordID,
                    stem: note.stem,
                    stemStyle: stemStyle,
                    noteARGB: note.measureStyle?.style.color
                        ?? note.appearance.noteStyle.color,
                    meter: note.meter,
                    graceSlash: note.graceSlash,
                    singleTremolos: tremolosByOccurrenceID[note.occurrenceID] ?? [],
                    printsLedgerLines: note.printsLedgerLines,
                    isBodyVisible: note.isBodyVisible,
                    dotStyles: note.appearance.dotStyles
                )
            )
        })
        return notationFactsByOccurrenceID
    }

    private func prepareRawItems(
        notes: [LayoutNote], staffLayout: ScoreStaffLayout
    ) -> [GrandStaffNotationItem] {
        let rawItems = notes.compactMap { note -> GrandStaffNotationItem? in
            let step = note.measureStyle != nil
                ? staffCenter(note.staffNumber, note.tick, staffLayout: staffLayout) : note.staffStep
            return GrandStaffNotationItem(
                occurrenceID: note.occurrenceID,
                staffNumber: note.staffNumber,
                voice: note.voice,
                hand: note.hand,
                tick: note.tick,
                xPosition: 0,
                staffStep: step,
                displayedAccidental: note.displayedAccidental,
                highlightedHands: [],
                fingerings: note.fingerings,
                noteType: note.noteType,
                noteheadInk: note.noteheadInk,
                noteheadParenthesized: note.measureStyle == nil && note.appearance.noteheadParenthesized,
                noteheadBracketed: note.measureStyle == nil && note.appearance.noteheadBracketed,
                noteheadARGB: note.measureStyle?.style.color
                    ?? note.appearance.noteheadStyle.color
                    ?? note.appearance.noteStyle.color,
                chordID: nil,
                noteheadXOffset: 0,
                accidentalLayout: nil,
                augmentationDots: [],
                beamID: nil,
                durationTicks: note.durationTicks,
                isGrace: note.isGrace,
                noteSize: note.noteSize,
                musicSize: note.measureStyle.map { style in
                    .init(note: metrics.explicitMusicSizeRatio(style.style.fontSize))
                } ?? .init(note.appearance, metrics: metrics),
                articulations: note.articulations,
                dotCount: note.dotCount
            )
        }
        .sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.staffNumber != rhs.staffNumber { return lhs.staffNumber < rhs.staffNumber }
            if lhs.voice != rhs.voice { return lhs.voice < rhs.voice }
            if lhs.staffStep != rhs.staffStep { return lhs.staffStep < rhs.staffStep }
            return lhs.occurrenceID < rhs.occurrenceID
        }
        return rawItems
    }

    private func prepareRests(
        occurrences: [LayoutOccurrence], staffLayout: ScoreStaffLayout,
        beamChords: [String: BeamChord], beams: [GrandStaffNotationBeam], chords: [GrandStaffNotationChord]
    ) -> [GrandStaffNotationRest] {
        let beamByID = Dictionary(uniqueKeysWithValues: beams.map { ($0.id, $0) })
        let chordByID = Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) })
        let rests = occurrences.compactMap { occurrence -> GrandStaffNotationRest? in
            let source = occurrence.source
            guard source.isRest else { return nil }
            let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(
                staffNumber: occurrence.staffNumber, atTick: occurrence.tick))
            guard dimensions.hasStaffCoordinates, dimensions.hasInkCoordinates else { return nil }
            let dotCount = !source.isMeasureRest && source.appearance.printsDots(isObjectVisible: source.isPrintObjectVisible)
                ? source.writtenRhythm?.dotCount ?? 0 : 0
            guard source.isPrintObjectVisible || dotCount > 0 else { return nil }
            let noteType: ScoreNoteType
            if source.isMeasureRest {
                noteType = .whole
            } else if let sourceType = source.writtenRhythm?.resolvedNoteType {
                noteType = sourceType
            } else {
                return nil
            }
            let restStaffStep: Int
            if let position = source.appearance.restDisplayPosition,
               let step = position.step, let octave = position.octave {
                guard let value = displayStaffStep(step: step, octave: octave, staffNumber: occurrence.staffNumber, clef: source.clef,
                    lineCount: dimensions.lineCount) else { return nil }
                restStaffStep = value
            } else {
                let middle = staffCenter(occurrence.staffNumber, occurrence.tick, staffLayout: staffLayout)
                restStaffStep = noteType == .whole || noteType == .breve
                    ? min(middle * 2, (middle / 2 + 1) * 2) : middle
            }
            let noteSize = source.appearance.effectiveSize(isGrace: source.isGrace, isCue: source.isCue)
            let musicSize = metrics.explicitMusicSizeRatio(source.appearance.noteStyle.fontSize)
            let scale = metrics.glyphScale(size: noteSize, musicSizeRatio: musicSize)
            let enclosures = GrandStaffGlyphEnclosure.editorial(source.appearance.editorial)
            let token = GrandStaffNotationRest.anchorGlyphToken(noteType: noteType, staffStep: restStaffStep,
                lineCount: dimensions.lineCount)
            let bounds = metrics.bounds(for: token, enclosures: enclosures)
                ?? metrics.noteheadViewportBounds
            let noteARGB = source.appearance.noteStyle.color
            let dots = GrandStaffAugmentationDot.layout(
                count: dotCount, attributes: source.appearance.dotStyles, staffStep: restStaffStep,
                automaticStep: restStaffStep.isMultiple(of: 2) ? restStaffStep + 1 : restStaffStep,
                referenceLeft: bounds.minX * scale, referenceRight: bounds.maxX * scale,
                noteScale: scale, metrics: metrics, inheritedMusicSize: musicSize, inheritedARGB: noteARGB,
                dimensions: dimensions
            )
            let directions: [GrandStaffStemDirection]
            if source.isPrintObjectVisible && !source.isMeasureRest {
                switch source.stem {
                case .up: directions = [.up]
                case .down: directions = [.down]
                case .double: directions = [.up, .down]
                default: directions = []
                }
            } else {
                directions = []
            }
            let beamID = beamChords["chord-\(occurrence.chordOccurrenceID.description)"]?.memberships
                .first(where: { $0.level == 1 })?.id
            let beam = beamID.flatMap { beamByID[$0] }
            let beamDirection = beam?.chordIDs.first.flatMap { chordByID[$0]?.stem.direction }
            let stemAttributes = source.stem == .double
                ? ScoreWrittenStyle(color: source.appearance.stemStyle.color,
                    declaredFields: source.appearance.stemStyle.declaredFields.intersection([.color])) : source.appearance.stemStyle
            let written = directions.isEmpty ? nil : GrandStaffWrittenStem(
                attributes: stemAttributes, staffNumber: occurrence.staffNumber, noteheadLeft: bounds.minX * scale, noteARGB: noteARGB)
            let stemlets = directions.map { direction in
                GrandStaffRestStemlet(direction: direction,
                    beamID: beamDirection == direction ? beam?.id : nil,
                    written: written, glyphBounds: bounds, scale: scale)
            }
            return GrandStaffNotationRest(
                id: occurrence.occurrenceID,
                staffNumber: occurrence.staffNumber,
                voice: occurrence.voice,
                tick: occurrence.tick,
                xPosition: 0,
                noteType: noteType,
                anchorGlyphToken: token,
                durationTicks: source.writtenDurationTicks,
                augmentationDots: dots,
                isMeasureRest: source.isMeasureRest,
                isHighlighted: false,
                staffStep: restStaffStep,
                noteSize: noteSize,
                musicSizeRatio: musicSize,
                enclosures: enclosures,
                isBodyVisible: source.isPrintObjectVisible,
                stemlets: stemlets,
                argb: source.isPrintObjectVisible ? noteARGB : nil
            )
        }
        return rests
    }

    private func prepareMarks(
        occurrences: [LayoutOccurrence], sourceMarks: [ScoreNotationProjection.Mark],
        items: [GrandStaffNotationItem], chords: [GrandStaffNotationChord], beams: [GrandStaffNotationBeam],
        rests: [GrandStaffNotationRest], nonArpeggiatePairing: ScoreNonArpeggiatePairing, staffLayout: ScoreStaffLayout
    ) -> (marks: [GrandStaffNotationMark], bodyItems: [GrandStaffNotationItem],
          imageFailures: [String: GrandStaffImageInk.Failure], symbolFailures: [String: GrandStaffSymbolInk.Failure]) {
        let ornamentsByOccurrenceID = Dictionary(uniqueKeysWithValues: occurrences.compactMap { occurrence in
            let ornaments = occurrence.source.performanceNotations.filter {
                $0.isPrintObjectVisible && $0.writtenOrnament != nil
            }
            return ornaments.isEmpty ? nil : (occurrence.occurrenceID, ornaments)
        })
        let accidentalMetrics = metrics
        let accidentalsByOccurrenceID = Dictionary(uniqueKeysWithValues: occurrences.compactMap { occurrence in
            let inks = occurrence.source.performanceNotations.compactMap { notation in
                notation.writtenAccidentalMark.flatMap { GrandStaffAccidentalMarkInk($0, metrics: accidentalMetrics,
                    dimensions: .init(staffLayout.pianoDefinition(staffNumber: occurrence.staffNumber, atTick: occurrence.tick))) }
            }
            return inks.isEmpty ? nil : (occurrence.occurrenceID, inks)
        })
        let restArticulations = Dictionary(uniqueKeysWithValues: occurrences.compactMap { occurrence in
            let appearances = occurrence.source.writtenArticulations
            return occurrence.source.isRest && !appearances.isEmpty ? (occurrence.occurrenceID, appearances) : nil
        })
        let bodyItems = items.filter { $0.chordID != nil }
        let fingeringSources: [String: FingeringSource] = Dictionary(uniqueKeysWithValues: occurrences.compactMap { occurrence in
            guard !occurrence.source.fingerings.isEmpty else { return nil }
            return (occurrence.occurrenceID, FingeringSource(performedID: occurrence.performedID,
                editorialByOrdinal: occurrence.source.appearance.notationEditorial))
        })
        let bodyRests = rests.filter(\.isBodyVisible)
        var imageFailures: [String: GrandStaffImageInk.Failure] = [:]
        var symbolFailures: [String: GrandStaffSymbolInk.Failure] = [:]
        let assembledMarks = notationMarks(
                                     writtenMarks: writtenPointMarks(sourceMarks, items: bodyItems, rests: bodyRests,
                                         staffLayout: staffLayout, imageFailures: &imageFailures, symbolFailures: &symbolFailures),
                                     items: bodyItems,
                                     fingeringSources: fingeringSources,
                                     rests: bodyRests,
                                     restArticulations: restArticulations,
                                     ornamentsByOccurrenceID: ornamentsByOccurrenceID,
                                     accidentalsByOccurrenceID: accidentalsByOccurrenceID,
                                     arpeggioMarks: arpeggioMarks(occurrences: occurrences, items: bodyItems, staffLayout: staffLayout),
                                     nonArpeggiateMarks: nonArpeggiateMarks(nonArpeggiatePairing,
                                         occurrences: occurrences, items: bodyItems, staffLayout: staffLayout), staffLayout: staffLayout)
        let rawMarks = positionMarks(assembledMarks, items: bodyItems, chords: chords,
            beamedChordIDs: Set(beams.flatMap(\.chordIDs)), rests: bodyRests)
        return (rawMarks, bodyItems, imageFailures, symbolFailures)
    }

    private func prepareBoundaries(
        measureSpans: [ScoreMeasureSpan], writtenBarlines: [ScoreWrittenBarline],
        sourceMarks: [ScoreNotationProjection.Mark], sourceAttributeChanges: [ScoreNotationProjection.AttributeChange],
        rawMarks: [GrandStaffNotationMark], measureStyles: GrandStaffMeasureStyleLayout.Prepared,
        staffLayout: ScoreStaffLayout
    ) -> (barlines: [Int: [GrandStaffBarlineLayout.Boundary]], attributes: [MeasuredAttributeChange], extents: [Int: Double]) {
        let (barlinesByTick, barlineExtents) = prepareBarlines(measureSpans: measureSpans,
            writtenBarlines: writtenBarlines, sourceMarks: sourceMarks, rawMarks: rawMarks,
            measureStyles: measureStyles, staffLayout: staffLayout)
        let measuredAttributes = measureAttributeChanges(sourceAttributeChanges, barlineExtents: barlineExtents,
            measureStartTicks: Set(measureSpans.map(\.startTick)), staffLayout: staffLayout)
        return (barlinesByTick, measuredAttributes, barlineExtents)
    }

    private func prepareBarlines(
        measureSpans: [ScoreMeasureSpan], writtenBarlines: [ScoreWrittenBarline],
        sourceMarks: [ScoreNotationProjection.Mark], rawMarks: [GrandStaffNotationMark],
        measureStyles: GrandStaffMeasureStyleLayout.Prepared, staffLayout: ScoreStaffLayout
    ) -> (barlines: [Int: [GrandStaffBarlineLayout.Boundary]], extents: [Int: Double]) {
        let structuralMarkTicks = Set(rawMarks.compactMap { mark in
            isBarlineMark(mark.kind) ? mark.tick : nil
        })
        var barlinesByTick = GrandStaffBarlineLayout.prepare(
            implicitTicks: makeBarlineTicks(measureSpans: measureSpans).union(structuralMarkTicks),
            written: writtenBarlines, marks: sourceMarks, metrics: metrics, staffLayout: staffLayout)
        // A multimeasure rest owns the internal barlines only on its own staff.
        // Explicit structural boundaries still belong to their source declarations.
        let protectedTicks = structuralMarkTicks.union(writtenBarlines.compactMap {
            $0.repeatDirection != nil || ($0.hasExplicitStyle && $0.style != .regular) ? $0.tick : nil
        })
        for (tick, hiddenStaves) in measureStyles.hiddenBarlineStaffs where !protectedTicks.contains(tick) {
            let remaining = (barlinesByTick[tick] ?? []).flatMap { boundary -> [GrandStaffBarlineLayout.Boundary] in
                let anchors = boundary.staffAnchors.filter { !hiddenStaves.contains($0.staff) }
                return anchors.isEmpty ? [] : [.init(staffAnchors: anchors, appearance: boundary.appearance,
                    connection: boundary.connection, xOffset: boundary.xOffset)]
            }
            barlinesByTick[tick] = remaining.isEmpty ? nil : remaining
        }
        var barlineExtents = barlinesByTick.mapValues { boundaries in
            max(0.12, boundaries.map { $0.appearance.horizontalExtent + abs($0.xOffset) }.max() ?? 0)
        }
        let pointMetrics = metrics
        for mark in rawMarks where mark.pointInk?.source.owner.isBarline == true {
            let extents = markHorizontalExtents(mark, metrics: pointMetrics)
            barlineExtents[mark.tick] = max(barlineExtents[mark.tick] ?? 0, max(extents.left, extents.right))
        }
        barlineExtents.merge(Dictionary(uniqueKeysWithValues: structuralMarkTicks.map { ($0, 0.8) }), uniquingKeysWith: max)
        return (barlinesByTick, barlineExtents)
    }

    private func positionAttributeColumns(
        _ measuredAttributes: inout [MeasuredAttributeChange], barlineExtents: [Int: Double]
    ) -> (groups: [Int: [MeasuredAttributeChange]], left: [Int: Double], right: [Int: Double]) {
        // The effective attribute group and original reference groups may
        // share a tick and staff. Their inline ink must occupy distinct columns.
        let byTick = Dictionary(grouping: measuredAttributes.indices.filter { measuredAttributes[$0].hasInline },
            by: { measuredAttributes[$0].source.tick })
        for indices in byTick.values {
            let byStaff = Dictionary(grouping: indices, by: { measuredAttributes[$0].source.staff })
            for local in byStaff.values {
                guard local.count > 1, local.contains(where: { measuredAttributes[$0].source.editorial?.isReference == true }) else { continue }
                var right: Double?
                for index in local.sorted(by: {
                    let lhs = measuredAttributes[$0].source.editorial?.isReference == true
                    let rhs = measuredAttributes[$1].source.editorial?.isReference == true
                    return lhs == rhs ? $0 < $1 : !lhs
                }) {
                    let offset = right.map { $0 + 0.3 + measuredAttributes[index].leftExtent } ?? 0
                    measuredAttributes[index].inlineOffset = offset
                    right = offset + measuredAttributes[index].rightExtent
                }
            }
        }
        let attributeGroups = Dictionary(grouping: measuredAttributes.filter(\.hasInline), by: { $0.source.tick })
        var barlineLeftExtents = barlineExtents
        var barlineRightExtents = barlineExtents
        for change in measuredAttributes {
            let tick = change.source.tick
            if let run = change.keyLayout.beforeBarline {
                let bounds = run.horizontalBounds(scale: 0.82)
                barlineLeftExtents[tick] = max(barlineLeftExtents[tick] ?? 0, -bounds.lowerBound + 0.1)
                barlineRightExtents[tick] = max(barlineRightExtents[tick] ?? 0, bounds.upperBound + 0.1)
            }
            for clef in change.clefsBeforeBarline {
                barlineLeftExtents[tick] = max(barlineLeftExtents[tick] ?? 0, -clef.minX + 0.1)
                barlineRightExtents[tick] = max(barlineRightExtents[tick] ?? 0, clef.maxX + 0.1)
            }
        }
        return (attributeGroups, barlineLeftExtents, barlineRightExtents)
    }

    private func preparedStaffExtents(
        occurrences: [LayoutOccurrence], measureStyles: GrandStaffMeasureStyleLayout.Prepared,
        rests: [GrandStaffNotationRest], items: [GrandStaffNotationItem], chords: [GrandStaffNotationChord],
        spanners: [SpannerSegment], contentExtents: [(tick: Int, staffNumber: Int, step: Int)],
        measuredAttributes: [MeasuredAttributeChange], staffLayout: ScoreStaffLayout
    ) -> [(tick: Int, staffNumber: Int, step: Int)] {
        let tremoloMetrics = metrics
        let explicitCurveExtents = writtenCurveStaffExtents(segments: spanners, items: items)
        let tupletExtents = tupletStaffExtents(segments: spanners, items: items, staffLayout: staffLayout)
        return occurrences.compactMap { occurrence in
                guard let step = measureStyles.rhythmicSlashes[occurrence.occurrenceID] != nil
                        ? staffCenter(occurrence.staffNumber, occurrence.tick, staffLayout: staffLayout)
                        : noteStaffStep(occurrence.source, staffNumber: occurrence.staffNumber,
                            lineCount: staffLayout.pianoDefinition(staffNumber: occurrence.staffNumber, atTick: occurrence.tick).lineCount) else { return nil }
                return (occurrence.tick, occurrence.staffNumber, step)
            } + measureStyles.staffExtents + rests.map { ($0.tick, $0.staffNumber, $0.staffStep) }
                + items.flatMap { item in
                    let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick))
                    return (item.measuredHeadStaffSteps(metrics: tremoloMetrics, dimensions: dimensions)
                        + (item.accidentalLayout?.writtenInkStaffSteps(dimensions: dimensions) ?? [])
                        + item.augmentationDots.flatMap { $0.writtenInkStaffSteps(metrics: tremoloMetrics, dimensions: dimensions) })
                        .map { (item.tick, item.staffNumber, $0) }
                } + rests.flatMap { rest in
                    let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: rest.staffNumber, atTick: rest.tick))
                    return (rest.measuredBodyStaffSteps(metrics: tremoloMetrics, dimensions: dimensions)
                        + rest.augmentationDots.flatMap { $0.writtenInkStaffSteps(metrics: tremoloMetrics, dimensions: dimensions) })
                        .map { (rest.tick, rest.staffNumber, $0) }
                } + writtenStemStaffExtents(chords: chords, items: items, metrics: tremoloMetrics)
                + rests.flatMap { rest in
                    rest.stemlets.flatMap { stemlet -> [(Int, Int, Int)] in
                        let geometry = stemlet.standaloneGeometry(center: CGPoint(x: 0, y: -Double(rest.staffStep) / 2),
                            staffTopY: -4, lineSpacing: 1, metrics: tremoloMetrics)
                        return [ceil(-geometry.end.y * 2), floor(-geometry.end.y * 2)]
                            .compactMap { Int(exactly: $0) }.map { (rest.tick, rest.staffNumber, $0) }
                    }
                } + explicitCurveExtents + tupletExtents + contentExtents + measuredAttributes.flatMap { measured -> [(Int, Int, Int)] in
                    let runs = measured.keyLayout.inline + [measured.keyLayout.beforeBarline].compactMap { $0 }
                    let keySteps = runs.flatMap { $0.additionalInkStaffSteps(scale: 0.82) }
                    let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(
                        staffNumber: measured.source.staff, atTick: measured.source.tick))
                    let meterSteps = measured.meterInk.map { ink in
                        dimensions.staffSteps(lower: dimensions.height / 2 + ink.bounds.minY,
                                              upper: dimensions.height / 2 + ink.bounds.maxY)
                    } ?? []
                    let clefSteps = (measured.clefPlacements + measured.clefsBeforeBarline).flatMap(\.staffSteps)
                    return (keySteps + meterSteps + clefSteps).map { (measured.source.tick, measured.source.staff, $0) }
                }
    }

    private func staffCenter(_ staff: Int, _ tick: Int, staffLayout: ScoreStaffLayout) -> Int {
        GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: staff, atTick: tick)).centerStep
    }

    private func tupletStaffExtents(segments: [SpannerSegment], items: [GrandStaffNotationItem],
                                   staffLayout: ScoreStaffLayout) -> [(tick: Int, staffNumber: Int, step: Int)] {
        let tuplets = segments.filter { $0.kind == .tuplet }
        guard !tuplets.isEmpty else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return tuplets.flatMap { segment -> [(Int, Int, Int)] in
            guard let owner = segment.start ?? segment.end, let display = segment.preparedTupletDisplay, display.isVisible,
                  !display.isEmpty || (segment.start?.bracket ?? segment.end?.bracket) != false else { return [] }
            let above = GrandStaffNotationPlacement.vertical(placement: segment.start?.placement ?? segment.end?.placement,
                voice: owner.key.voice) == .above
            let padding = max(0.45 * display.editorial.scale, display.outwardLabelExtent)
                + Double(1 + segment.nestingLevel) * display.editorial.scale
                + metrics.lineWidth(.tupletBracket, fallback: 0.10) / 2 * display.editorial.scale
            return [segment.start, segment.end].compactMap { $0 }.compactMap { endpoint in
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(
                    staffNumber: endpoint.staffNumber, atTick: endpoint.tick))
                let step = byID[endpoint.occurrenceID]?.staffStep
                    ?? (above ? dimensions.centerStep * 2 : 0)
                let baseline = dimensions.baseline(step)
                let extent = baseline + (above ? 1 : -1) * (padding + 0.45 * dimensions.inkScale)
                let steps = dimensions.staffSteps(lower: min(baseline, extent), upper: max(baseline, extent))
                guard let outer = above ? steps.max() : steps.min() else { return nil }
                return (endpoint.tick, endpoint.staffNumber, outer)
            }
        }
    }

    // Explicit source geometry can extend beyond the note's own staff extent.
    // Use its control hull; ordinary unpositioned curves retain their existing layout.
    private func writtenCurveStaffExtents(
        segments: [SpannerSegment], items: [GrandStaffNotationItem]
    ) -> [(tick: Int, staffNumber: Int, step: Int)] {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return segments.flatMap { segment -> [(Int, Int, Int)] in
            guard segment.kind != .tuplet, let owner = segment.start ?? segment.end else { return [] }
            guard let appearance = segment.preparedCurveAppearance else { return [] }
            let middleRole: ScoreEngravingDefaults.LineRole = segment.kind == .tie ? .tieMiddle : .slurMiddle
            let tipRole: ScoreEngravingDefaults.LineRole = segment.kind == .tie ? .tieTip : .slurTip
            let hasWidth = metrics.defaults.lineWidths[middleRole] != nil || metrics.defaults.lineWidths[tipRole] != nil
            let enclosurePadding = [appearance.leadingEnclosure, appearance.trailingEnclosure]
                .filter { !$0.isEmpty }.map { Double($0.boundingRect.height) / 2 }.max() ?? 0
            guard hasWidth || appearance.editorialScale != 1 || enclosurePadding > 0
                || appearance.start.hasWrittenVerticalGeometry || appearance.end.hasWrittenVerticalGeometry else { return [] }
            let padding = max(0.2, enclosurePadding, metrics.lineWidth(middleRole, fallback: 0.1) / 2 * appearance.editorialScale,
                              metrics.lineWidth(tipRole, fallback: 0.1) / 2 * appearance.editorialScale)
            let side = appearance.anchorIsAbove(voice: owner.key.voice) ? 0.45 : -0.45
            let bulge = (segment.kind == .tie ? 0.65 : 1.4) * appearance.editorialScale
                * (appearance.curveIsAbove(voice: owner.key.voice) ? 1 : -1)
            return [(segment.start, appearance.start), (segment.end, appearance.end)].flatMap {
                declaration, endpoint -> [(Int, Int, Int)] in
                guard let declaration, let item = byID[declaration.occurrenceID] else { return [] }
                let y = endpoint.staffY(automatic: Double(item.staffStep) / 2 + side)
                let c = y + (endpoint.controlY ?? bulge)
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([y, c, padding]) else { return [] }
                return [floor(2 * (min(y, c) - padding)), ceil(2 * (max(y, c) + padding))]
                    .compactMap { Int(exactly: $0) }.map { (item.tick, item.staffNumber, $0) }
            }
        }
    }

    private func writtenStemStaffExtents(
        chords: [GrandStaffNotationChord], items: [GrandStaffNotationItem], metrics: GrandStaffEngravingMetrics
    ) -> [(tick: Int, staffNumber: Int, step: Int)] {
        let positionedChords = chords.filter { chord in
            guard chord.stem.isVisible else { return false }
            if chord.glyphScale(metrics: metrics) != metrics.noteSizeRatio(chord.noteSize) { return true }
            guard let position = chord.stem.written?.position else { return false }
            return position.defaultY != nil || position.relativeY != nil
        }
        let doubleChords = chords.filter { $0.oppositeStem != nil }
        guard !positionedChords.isEmpty || !doubleChords.isEmpty else { return [] }
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let doubleExtents = doubleChords.flatMap { chord -> [(Int, Int, Int)] in
            ([chord.stem] + [chord.oppositeStem].compactMap { $0 }).compactMap { stem in
                guard let end = itemsByID[stem.endItemID] else { return nil }
                let sign = stem.direction == .up ? 1.0 : -1.0
                let length = stem.direction == chord.stem.direction
                    ? chord.tremoloStemLength(beamed: false, metrics: metrics) : metrics.defaultStemLength
                let tip = Double(end.staffStep) / 2 + sign * length * chord.glyphScale(metrics: metrics)
                return Int(exactly: sign > 0 ? ceil(tip * 2) : floor(tip * 2))
                    .map { (chord.tick, end.staffNumber, $0) }
            }
        }
        return doubleExtents + positionedChords.flatMap { chord -> [(Int, Int, Int)] in
            guard let end = itemsByID[chord.stem.endItemID] else { return [] }
            let sign = chord.stem.direction == .up ? 1.0 : -1.0
            let center = Double(end.staffStep) / 2
            let automatic = center + sign * chord.tremoloStemLength(beamed: false, metrics: metrics)
                * chord.glyphScale(metrics: metrics)
            guard let written = chord.stem.written, let position = written.position,
                  position.defaultY != nil || position.relativeY != nil else {
                return Int(exactly: sign > 0 ? ceil(automatic * 2) : floor(automatic * 2))
                    .map { [(chord.tick, end.staffNumber, $0)] } ?? []
            }
            if written.staffNumber == end.staffNumber || position.defaultY == nil {
                let tip = written.tipY(automatic: automatic, noteCenter: center, staffTop: 4, direction: chord.stem.direction)
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([tip]) else { return [] }
                return Int(exactly: sign > 0 ? ceil(tip * 2) : floor(tip * 2))
                    .map { [(chord.tick, end.staffNumber, $0)] } ?? []
            }
            // Cross-staff absolute tips use the source owner's staff. Reserve both
            // the requested endpoint and normal extension before staff separation.
            let tip = 4 + (position.defaultY ?? 0) + (position.relativeY ?? 0) * sign
            return [(written.staffNumber, tip), (end.staffNumber, automatic)].compactMap { staff, y in
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([y]) else { return nil }
                return Int(exactly: sign > 0 ? ceil(y * 2) : floor(y * 2)).map { (chord.tick, staff, $0) }
            }
        }
    }

    func staffState(prepared: Prepared, overlay: ScoreNotationProjection.Overlay,
                    scrollTick: Double?) -> GrandStaffStaffGeometry.State {
        let tick = overlay.activeTickRange?.lowerBound ?? Int((scrollTick ?? prepared.defaultTick).rounded(.down))
        return .init(prepared.input.projection.staffLayout, at: tick)
    }

    func makeLayout(
        prepared: Prepared,
        overlay: ScoreNotationProjection.Overlay = .empty,
        context: GrandStaffNotationContext? = nil,
        viewportWidthStaffSpaces: Double = 36,
        scrollTick: Double? = nil
    ) -> GrandStaffNotationLayout {
        let spacing = prepared.spacing
        let activeTickRange = overlay.activeTickRange
        let currentTick = scrollTick ?? prepared.defaultTick
        func activeHands(_ occurrenceID: String) -> Set<ScoreHand> {
            Set((prepared.eventIDsByOccurrenceID[occurrenceID] ?? []).compactMap { eventID in
                overlay.activeEventIDs.contains(eventID) ? prepared.handsByEventID[eventID] ?? .unknown : nil
            })
        }
        func isHighlighted(_ occurrenceID: String) -> Bool { !activeHands(occurrenceID).isEmpty }
        let safeViewportWidth = max(1, viewportWidthStaffSpaces)
        let scrollPosition = spacing.position(at: currentTick)
        func normalized(_ position: Double) -> Double {
            0.5 + (position - scrollPosition) / safeViewportWidth
        }
        func normalizedTick(_ tick: Int) -> Double {
            normalized(spacing.rhythmicPositionsByTick[tick] ?? spacing.position(at: Double(tick)))
        }

        let dotMetrics = prepared.metrics
        let stemBoundsByChordID = Dictionary(uniqueKeysWithValues: prepared.chords.compactMap { chord in
            chord.writtenStemHorizontalBounds(metrics: dotMetrics).map { (chord.id, $0) }
        })
        func isVisible(x: Double, dots: [GrandStaffAugmentationDot], stemBounds: ClosedRange<Double>? = nil,
                       accidental: GrandStaffAccidentalLayout? = nil,
                       bodyExtents: (left: Double, right: Double)? = nil) -> Bool {
            if x >= -visibleOverscan && x <= 1 + visibleOverscan { return true }
            if let bodyExtents,
               x + bodyExtents.right / safeViewportWidth >= -visibleOverscan,
               x - bodyExtents.left / safeViewportWidth <= 1 + visibleOverscan { return true }
            if let accidental, accidental.hasWrittenGeometry,
               x + accidental.bounds.maxX / safeViewportWidth >= -visibleOverscan,
               x + accidental.bounds.minX / safeViewportWidth <= 1 + visibleOverscan { return true }
            if let bounds = stemBounds,
               x + bounds.upperBound / safeViewportWidth >= -visibleOverscan,
               x + bounds.lowerBound / safeViewportWidth <= 1 + visibleOverscan { return true }
            return dots.contains { dot in
                guard dot.hasWrittenGeometry, let bounds = dot.inkBounds(metrics: dotMetrics) else { return false }
                return x + bounds.maxX / safeViewportWidth >= -visibleOverscan
                    && x + bounds.minX / safeViewportWidth <= 1 + visibleOverscan
            }
        }
        let allPositionedItems = prepared.items.filter { activeTickRange?.contains($0.tick) ?? true }.map { item in
            copy(item: item, xPosition: normalizedTick(item.tick), highlightedHands: activeHands(item.id))
        }
        let positionedItems = allPositionedItems.filter {
            isVisible(x: $0.xPosition, dots: $0.augmentationDots,
                          stemBounds: $0.chordID.flatMap { stemBoundsByChordID[$0] }, accidental: $0.accidentalLayout,
                          bodyExtents: dotMetrics.musicSizeRatio != 1 || $0.musicSize.headOverride != nil
                            ? $0.horizontalInkExtents(metrics: dotMetrics) : nil)
        }
        let visibleItemIDs = Set(positionedItems.map(\.id))
        let visibleChordIDs = Set(positionedItems.compactMap(\.chordID))
        let allPositionedChords = prepared.chords.compactMap { chord -> GrandStaffNotationChord? in
            guard activeTickRange?.contains(chord.tick) ?? true else { return nil }
            return GrandStaffNotationChord(
                id: chord.id,
                tick: chord.tick,
                xPosition: normalizedTick(chord.tick),
                itemIDs: chord.itemIDs,
                stem: chord.stem,
                noteType: chord.noteType,
                noteSize: chord.noteSize,
                musicSizeRatio: chord.musicSizeRatio,
                hasGraceSlash: chord.hasGraceSlash,
                singleTremolos: chord.singleTremolos,
                doubleTremoloStrokes: chord.doubleTremoloStrokes,
                doubleTremoloEditorial: chord.doubleTremoloEditorial,
                oppositeStem: chord.oppositeStem
            )
        }
        let positionedChords = allPositionedChords.filter { visibleChordIDs.contains($0.id) }
        let allPositionedRests = prepared.rests.map { rest in
            let position: Double
            if rest.isMeasureRest,
               let measure = prepared.input.measureSpans.first(where: {
                   $0.startTick <= rest.tick && rest.tick < $0.endTick
               })
            {
                let startPosition = spacing.barlinePositionsByTick[measure.startTick]
                    ?? spacing.rhythmicPositionsByTick[measure.startTick]
                    ?? spacing.position(at: Double(measure.startTick))
                let endPosition = spacing.barlinePositionsByTick[measure.endTick]
                    ?? spacing.position(at: Double(measure.endTick))
                position = normalized((startPosition + endPosition) / 2)
            } else {
                position = normalizedTick(rest.tick)
            }
            return GrandStaffNotationRest(
                id: rest.id,
                staffNumber: rest.staffNumber,
                voice: rest.voice,
                tick: rest.tick,
                xPosition: position,
                noteType: rest.noteType,
                anchorGlyphToken: rest.anchorGlyphToken,
                durationTicks: rest.durationTicks,
                augmentationDots: rest.augmentationDots,
                isMeasureRest: rest.isMeasureRest,
                isHighlighted: isHighlighted(rest.id),
                staffStep: rest.staffStep,
                noteSize: rest.noteSize,
                musicSizeRatio: rest.musicSizeRatio,
                enclosures: rest.enclosures,
                isBodyVisible: rest.isBodyVisible,
                stemlets: rest.stemlets,
                argb: rest.argb
            )
        }
        let positionedRests = allPositionedRests.filter {
            (activeTickRange?.contains($0.tick) ?? true) &&
                isVisible(x: $0.xPosition, dots: $0.augmentationDots,
                    stemBounds: $0.stemlets.isEmpty ? nil : $0.stemlets.reduce(0.0...0.0) { range, stemlet in
                        let bounds = stemlet.horizontalBounds(metrics: dotMetrics)
                        return min(range.lowerBound, bounds.lowerBound)...max(range.upperBound, bounds.upperBound)
                    }, bodyExtents: dotMetrics.musicSizeRatio != 1 || $0.musicSizeRatio != nil
                        ? $0.horizontalInkExtents(metrics: dotMetrics) : nil)
        }
        let positionedLedgerLines = prepared.ledgerLines.map { ledgerLine in
            GrandStaffNotationLedgerLine(
                id: ledgerLine.id,
                tick: ledgerLine.tick,
                xPosition: normalizedTick(ledgerLine.tick),
                staffNumber: ledgerLine.staffNumber,
                staffStep: ledgerLine.staffStep,
                minXOffsetStaffSpaces: ledgerLine.minXOffsetStaffSpaces,
                maxXOffsetStaffSpaces: ledgerLine.maxXOffsetStaffSpaces
            )
        }.filter { $0.xPosition >= -visibleOverscan && $0.xPosition <= 1 + visibleOverscan }
        let positionedBarlines = prepared.barlinesByTick.keys.sorted().flatMap { tick -> [GrandStaffNotationBarline] in
            guard let position = spacing.barlinePositionsByTick[tick] else { return [] }
            return (prepared.barlinesByTick[tick] ?? []).enumerated().compactMap { index, boundary in
                let xPosition = normalized(position + boundary.xOffset)
                let appearance = boundary.appearance
                let extent = appearance.horizontalExtent / safeViewportWidth
                guard appearance.isVisible,
                      xPosition + extent >= -visibleOverscan,
                      xPosition - extent <= 1 + visibleOverscan else { return nil }
                let id = "barline-\(tick)-" + boundary.staffNumbers.map(String.init).joined(separator: "-")
                return .init(id: boundary.xOffset == 0 ? id : "\(id)-editorial-\(index)", tick: tick, xPosition: xPosition,
                             staffAnchors: boundary.staffAnchors, appearance: appearance, connection: boundary.connection)
            }
        }
        let restPositionsByID = Dictionary(uniqueKeysWithValues: allPositionedRests.map { ($0.id, $0.xPosition) })
        let visibleRestIDs = Set(positionedRests.map(\.id))
        let markMetrics = prepared.metrics
        let positionedMarks = prepared.marks.compactMap { mark -> GrandStaffNotationMark? in
            let xPosition: Double
            if let restID = mark.attachedRestID,
               !(mark.pointInk?.harmonicGeometry != nil && (mark.writtenPosition?.defaultX != nil
                    || prepared.rests.first(where: { $0.id == restID })?.tick != mark.tick)),
               mark.ornamentInk?.timing != .delayed || mark.writtenPosition?.defaultX != nil {
                guard let restPosition = restPositionsByID[restID],
                      mark.hasWrittenPointGeometry(metrics: markMetrics) || visibleRestIDs.contains(restID) else { return nil }
                xPosition = restPosition
            } else {
                let position: Double?
                if mark.pointInk?.source.owner.isBarline == true {
                    position = spacing.barlinePositionsByTick[mark.tick]
                } else if let source = mark.pointInk?.source, mark.writtenPosition?.defaultX != nil {
                    switch source.horizontalOrigin {
                    case .musicalPosition:
                        position = spacing.rhythmicPositionsByTick[source.horizontalOriginTick]
                            ?? spacing.position(at: Double(source.horizontalOriginTick))
                    case .measureBoundary:
                        position = spacing.barlinePositionsByTick[source.horizontalOriginTick]
                            ?? spacing.position(at: Double(source.horizontalOriginTick))
                    }
                } else {
                    position = isBarlineMark(mark.kind)
                        ? spacing.barlinePositionsByTick[mark.tick]
                        : spacing.rhythmicPositionsByTick[mark.tick] ?? spacing.position(at: Double(mark.tick))
                }
                guard let position else { return nil }
                xPosition = normalized(position)
            }
            let positioned = copy(mark: mark, xPosition: xPosition + (mark.writtenXOffset ?? 0) / safeViewportWidth)
            guard activeTickRange?.contains(positioned.tick) ?? true else { return nil }
            if let bounds = positioned.verticalMarkHorizontalBounds {
                let left = positioned.xPosition + bounds.lowerBound / safeViewportWidth
                let right = positioned.xPosition + bounds.upperBound / safeViewportWidth
                guard right >= -visibleOverscan, left <= 1 + visibleOverscan else { return nil }
            } else if positioned.hasWrittenPointGeometry(metrics: markMetrics), let bounds = positioned.pointInkBounds(metrics: markMetrics) {
                let automaticOffset = positioned.writtenXOffset == nil ? (positioned.rightOffsetStaffSpaces ?? 0) : 0
                let left = positioned.xPosition + (automaticOffset + bounds.minX) / safeViewportWidth
                let right = positioned.xPosition + (automaticOffset + bounds.maxX) / safeViewportWidth
                guard right >= -visibleOverscan, left <= 1 + visibleOverscan else { return nil }
            } else {
                guard positioned.xPosition >= -visibleOverscan,
                      positioned.xPosition <= 1 + visibleOverscan else { return nil }
            }
            return positioned
        }
        let positionedAttributeChanges = prepared.visibleAttributeChanges.compactMap { measured -> GrandStaffNotationAttributeChange? in
            let change = measured.source
            let barlinePosition = spacing.barlinePositionsByTick[change.tick]
            guard let position = spacing.attributePositionsByTick[change.tick] ?? barlinePosition else { return nil }
            let inlinePosition = position + measured.inlineOffset
            let xPosition = normalized(inlinePosition)
            let barlineX = barlinePosition.map(normalized)
            func visible(origin: Double, left: Double, right: Double) -> Bool {
                origin + right / safeViewportWidth >= -visibleOverscan
                    && origin + left / safeViewportWidth <= 1 + visibleOverscan
            }
            let anchorVisible = measured.hasInline && visible(origin: xPosition, left: 0, right: 0)
            let meterVisible = measured.meterInk.map {
                visible(origin: xPosition, left: $0.bounds.minX, right: $0.bounds.maxX)
            } ?? false
            let groupMeterVisible = !measured.groupMeters.isEmpty &&
                visible(origin: xPosition, left: -measured.leftExtent, right: measured.rightExtent)
            let keyVisible = measured.keyLayout.inline.contains {
                let bounds = $0.horizontalBounds(scale: 0.82)
                return visible(origin: xPosition, left: bounds.lowerBound, right: bounds.upperBound)
            }
            let cancellationVisible = measured.keyLayout.beforeBarline.flatMap { run in
                let bounds = run.horizontalBounds(scale: 0.82)
                return barlineX.map { visible(origin: $0, left: bounds.lowerBound, right: bounds.upperBound) }
            } ?? false
            let precedingClefs = barlinePosition.map { barline in
                measured.clefsBeforeBarline.map { $0.translatedX(by: barline - inlinePosition) }
            } ?? []
            let clefs = precedingClefs + measured.clefPlacements
            let clefVisible = clefs.contains {
                visible(origin: xPosition, left: $0.minX, right: $0.maxX)
            }
            guard anchorVisible || clefVisible || meterVisible || groupMeterVisible || keyVisible || cancellationVisible else { return nil }
            return GrandStaffNotationAttributeChange(
                id: change.id,
                tick: change.tick,
                xPosition: xPosition,
                staffNumber: change.staff,
                clefPlacements: clefs,
                keySignature: change.keySignature,
                keyLayout: measured.keyLayout,
                barlineXPosition: barlineX,
                meter: change.meter,
                meterInk: measured.meterInk, groupMeters: measured.groupMeters
            )
        }
        let spanners = clippedSpannerSegments(
            segments: prepared.spanners,
            activeTickRange: activeTickRange,
            spacing: spacing,
            scrollPosition: scrollPosition,
            viewportWidthStaffSpaces: safeViewportWidth
        )

        let activeChordIDs = Set(allPositionedChords.map(\.id))
        let activeBeams = activeTickRange == nil ? prepared.beams
            : clippedBeams(prepared.beams, visibleChordIDs: activeChordIDs)
        let chordsByID = Dictionary(uniqueKeysWithValues: allPositionedChords.map { ($0.id, $0) })
        let positionedBeams = activeBeams.filter { beam in
            let positions = beam.chordIDs.compactMap { chordsByID[$0]?.xPosition }
            guard let first = positions.min(), let last = positions.max() else { return false }
            return first <= 1 + visibleOverscan && last >= -visibleOverscan
        }
        let beamIDs = Set(positionedBeams.map(\.id))
        let geometryChordIDs = visibleChordIDs.union(positionedBeams.flatMap(\.chordIDs))
        var geometryItemIDs = Set(allPositionedChords.filter { geometryChordIDs.contains($0.id) }.flatMap(\.itemIDs))
        for spanner in spanners where spanner.segment.kind == .tie || spanner.segment.kind == .slur {
            if let id = spanner.retainedStartID { geometryItemIDs.insert(id) }
            if let id = spanner.retainedEndID { geometryItemIDs.insert(id) }
        }

        return GrandStaffNotationLayout(
            items: positionedItems,
            chords: positionedChords,
            rests: positionedRests,
            ties: spanners.compactMap(makeTie),
            slurs: spanners.compactMap(makeSlur),
            tuplets: makeTuplets(spanners),
            barlines: positionedBarlines,
            beams: positionedBeams,
            ledgerLines: positionedLedgerLines,
            marks: positionedMarks,
            wedges: GrandStaffWedgeLayout.visible(
                prepared.wedges, spacing: spacing, scrollPosition: scrollPosition,
                viewportWidth: safeViewportWidth, activeTickRange: activeTickRange
            ),
            attributeChanges: positionedAttributeChanges,
            context: context,
            doubleTremolos: GrandStaffDoubleTremoloLayout.visible(prepared.doubleTremolos,
                spacing: spacing, scrollPosition: scrollPosition, viewportWidth: safeViewportWidth,
                activeTickRange: activeTickRange, visibleChordIDs: visibleChordIDs),
            noteLines: GrandStaffNoteLineLayout.visible(prepared.noteLines, spacing: spacing,
                scrollPosition: scrollPosition, viewportWidth: safeViewportWidth, activeTickRange: activeTickRange),
            directionLines: GrandStaffDirectionLineLayout.visible(prepared.directionLines, spacing: spacing,
                scrollPosition: scrollPosition, viewportWidth: safeViewportWidth, activeTickRange: activeTickRange),
            endings: GrandStaffEndingLayout.visible(prepared.endings, spacing: spacing,
                scrollPosition: scrollPosition, viewportWidth: safeViewportWidth, activeTickRange: activeTickRange),
            measureStyles: GrandStaffMeasureStyleLayout.visible(prepared.measureStyleSymbols, spacing: spacing,
                scrollPosition: scrollPosition, capacity: safeViewportWidth, overlay: overlay),
            staffRegions: GrandStaffStaffGeometry.regions(prepared.input.projection.staffLayout, activeRange: activeTickRange) { tick in
                normalized(spacing.barlinePositionsByTick[tick] ?? spacing.rhythmicPositionsByTick[tick]
                           ?? spacing.position(at: Double(tick)))
            },
            lyrics: prepared.lyrics.visible(spacing: spacing, scrollPosition: scrollPosition,
                viewportWidth: safeViewportWidth, activeRange: activeTickRange),
            figureExtensions: prepared.figureExtensions.visible(spacing: spacing, scrollPosition: scrollPosition,
                viewportWidth: safeViewportWidth, activeRange: activeTickRange),
            offscreenItems: allPositionedItems.filter { geometryItemIDs.contains($0.id) && !visibleItemIDs.contains($0.id) },
            offscreenChords: allPositionedChords.filter { geometryChordIDs.contains($0.id) && !visibleChordIDs.contains($0.id) },
            offscreenRests: allPositionedRests.filter { rest in
                !visibleRestIDs.contains(rest.id) && (activeTickRange?.contains(rest.tick) ?? true)
                    && rest.stemlets.contains { $0.beamID.map(beamIDs.contains) ?? false }
            }
        )
    }

    private func clippedSpannerSegments(
        segments: [SpannerSegment],
        activeTickRange: Range<Int>?,
        spacing: GrandStaffHorizontalSpacingService.Layout,
        scrollPosition: Double,
        viewportWidthStaffSpaces: Double
    ) -> [ClippedSpannerSegment] {
        let viewportLower = scrollPosition + (-visibleOverscan - 0.5) * viewportWidthStaffSpaces
        let viewportUpper = scrollPosition + (1 + visibleOverscan - 0.5) * viewportWidthStaffSpaces
        let lowerPosition = max(
            viewportLower,
            activeTickRange.map { spacing.position(at: Double($0.lowerBound)) } ?? viewportLower
        )
        let upperPosition = min(
            viewportUpper,
            activeTickRange.map { spacing.position(at: Double($0.upperBound)) } ?? viewportUpper
        )
        guard lowerPosition < upperPosition else { return [] }

        return segments.compactMap { segment in
            let startTick = segment.start?.tick
            let endTick = segment.end?.tick
            if let activeTickRange {
                guard (startTick ?? Int.min) < activeTickRange.upperBound,
                      (endTick ?? Int.max) >= activeTickRange.lowerBound
                else { return nil }
            }
            let startPosition = segment.start.map { spacing.position(at: Double($0.tick)) }
            let endPosition = segment.end.map { spacing.position(at: Double($0.tick)) }
            guard (startPosition ?? -.infinity) < upperPosition,
                  (endPosition ?? .infinity) >= lowerPosition
            else {
                return nil
            }
            let continuesFromPrevious = startPosition == nil || startPosition! < viewportLower ||
                activeTickRange.map { (startTick ?? Int.min) < $0.lowerBound } == true
            let continuesToNext = endPosition == nil || endPosition! >= viewportUpper ||
                activeTickRange.map { (endTick ?? Int.max) >= $0.upperBound } == true
            let clippedStart = max(startPosition ?? lowerPosition, lowerPosition)
            let clippedEnd = min(endPosition ?? upperPosition, upperPosition)
            guard clippedStart <= clippedEnd else { return nil }
            return ClippedSpannerSegment(
                segment: segment,
                startXPosition: 0.5 + (clippedStart - scrollPosition) / viewportWidthStaffSpaces,
                endXPosition: 0.5 + (clippedEnd - scrollPosition) / viewportWidthStaffSpaces,
                continuesFromPrevious: continuesFromPrevious,
                continuesToNext: continuesToNext,
                retainedStartID: segment.start.flatMap { (activeTickRange?.contains($0.tick) ?? true) ? $0.occurrenceID : nil },
                retainedEndID: segment.end.flatMap { (activeTickRange?.contains($0.tick) ?? true) ? $0.occurrenceID : nil }
            )
        }
    }

    private func pairedTupletSegments(occurrences: [LayoutOccurrence]) -> [SpannerSegment] {
        let endpoints = occurrences.flatMap(tupletEndpoints).sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.occurrenceID != rhs.occurrenceID { return lhs.occurrenceID < rhs.occurrenceID }
            if lhs.sourceOrdinal != rhs.sourceOrdinal { return lhs.sourceOrdinal < rhs.sourceOrdinal }
            return lhs.id < rhs.id
        }
        var activeByKey: [SpannerKey: [SpannerEndpoint]] = [:]
        var segments: [SpannerSegment] = []

        for endpoint in endpoints {
            switch endpoint.tupletRole {
            case .start:
                activeByKey[endpoint.key, default: []].append(endpoint)
            case .stop:
                let start = activeByKey[endpoint.key]?.popLast()
                if activeByKey[endpoint.key]?.isEmpty == true {
                    activeByKey.removeValue(forKey: endpoint.key)
                }
                segments.append(SpannerSegment(kind: endpoint.key.kind, start: start, end: endpoint))
            case .continuation:
                continue
            case nil:
                continue
            }
        }
        for endpoints in activeByKey.values {
            segments.append(contentsOf: endpoints.map {
                SpannerSegment(kind: $0.key.kind, start: $0, end: nil)
            })
        }
        let styled = segments.map { value in
            var segment = value
            let declarations = [segment.start?.editorial, segment.end?.editorial]
            let style = GrandStaffEditorialStyle(declarations, metrics: metrics)
            let endStyle = GrandStaffEditorialStyle(Array(declarations.reversed()), metrics: metrics)
            segment.preparedTupletDisplay = (segment.start ?? segment.end)?.tupletDisplay?
                .styled(style, end: endStyle, metrics: metrics)
            return segment
        }
        return resolvingTupletNesting(styled).sorted { lhs, rhs in
            let lhsTick = lhs.start?.tick ?? lhs.end?.tick ?? Int.min
            let rhsTick = rhs.start?.tick ?? rhs.end?.tick ?? Int.min
            if lhsTick != rhsTick { return lhsTick < rhsTick }
            return spannerID(lhs) < spannerID(rhs)
        }
    }

    /// Assign the outermost graphical layer from complete intervals, not clipped
    /// viewport coordinates. Independent siblings contribute maximum depth, not a count.
    private func resolvingTupletNesting(_ segments: [SpannerSegment]) -> [SpannerSegment] {
        var groups: [TupletNestingScope: [TupletNestingInterval]] = [:]
        for (index, segment) in segments.enumerated() {
            guard segment.kind == .tuplet, let start = segment.start, let end = segment.end,
                  start.tick < end.tick, let display = start.tupletDisplay, display.isVisible,
                  !display.isEmpty || (start.bracket ?? end.bracket) != false
            else { continue }
            let placement = GrandStaffNotationPlacement.vertical(
                placement: start.placement ?? end.placement, voice: start.key.voice
            )
            let scope = TupletNestingScope(partID: start.key.partID, staffNumber: start.staffNumber,
                voice: start.key.voice, isAbove: placement == .above)
            groups[scope, default: []].append(.init(index: index, start: start, end: end))
        }
        var result = segments
        for intervals in groups.values {
            let ordered = intervals.sorted { lhs, rhs in
                if lhs.start.tick != rhs.start.tick { return lhs.start.tick < rhs.start.tick }
                if lhs.end.tick != rhs.end.tick { return lhs.end.tick > rhs.end.tick }
                if lhs.start.sourceOrdinal != rhs.start.sourceOrdinal {
                    return lhs.start.sourceOrdinal < rhs.start.sourceOrdinal
                }
                return lhs.index < rhs.index
            }
            var active: [TupletNestingInterval] = []
            var parents: [Int: [Int]] = [:]
            for interval in ordered {
                active.removeAll { $0.end.tick <= interval.start.tick }
                for candidate in active where candidate.encloses(interval) {
                    parents[interval.index, default: []].append(candidate.index)
                }
                active.append(interval)
            }
            for interval in ordered.reversed() {
                for parent in parents[interval.index] ?? [] {
                    result[parent].nestingLevel = max(result[parent].nestingLevel,
                        result[interval.index].nestingLevel + 1)
                }
            }
        }
        return result
    }

    private func tupletEndpoints(for occurrence: LayoutOccurrence) -> [SpannerEndpoint] {
        let source = occurrence.source
        return source.tuplets.enumerated().map { ordinal, tuplet in
            spannerEndpoint(kind: .tuplet, sourceID: tuplet.sourceID,
                fallbackOrdinal: ordinal, role: nil, numberToken: tuplet.numberToken,
                placement: tuplet.placement, bracket: tuplet.bracket,
                tupletDisplay: GrandStaffTupletDisplay(tuplet: tuplet, rhythm: source.writtenRhythm, metrics: metrics),
                occurrence: occurrence, groupID: tuplet.groupID, tupletRole: tuplet.role)
        }
    }

    private func curveSegments(pairing: ScoreCurvePairing,
                               occurrences: [LayoutOccurrence]) -> [SpannerSegment] {
        let byID = Dictionary(uniqueKeysWithValues: occurrences.map { ($0.performedID, $0) })
        return pairing.occurrences.flatMap { curve -> [SpannerSegment] in
            let kind: SpannerKind = curve.span.kind == .tie ? .tie : .slur
            let endpoints = zip(curve.span.endpoints, curve.visits).compactMap { endpoint, visit -> SpannerEndpoint? in
                guard let occurrence = byID[visit.noteID] else { return nil }
                return spannerEndpoint(kind: kind, sourceID: endpoint.sourceID,
                    fallbackOrdinal: endpoint.ordinal, role: endpoint.role,
                    numberToken: endpoint.numberToken, placement: endpoint.appearance.line.style.placement,
                    bracket: nil, tupletDisplay: nil, occurrence: occurrence,
                    curveAppearance: endpoint.appearance, editorial: endpoint.editorial, isVisible: endpoint.isVisible)
            }
            guard endpoints.count == curve.span.endpoints.count, let first = endpoints.first else { return [] }
            if endpoints.count == 1 {
                guard first.isVisible else { return [] }
                var segment = SpannerSegment(kind: kind, start: first, end: first)
                segment.preparedCurveAppearance = segment.curveAppearance(metrics: metrics, inherited: [])
                return [segment]
            }
            return (0..<endpoints.count - 1).compactMap { index in
                var segment = SpannerSegment(kind: kind, start: endpoints[index], end: endpoints[index + 1],
                    inheritedCurveAppearances: endpoints[..<index].reversed().map(\.curveAppearance))
                guard segment.hasVisibleEndpoints else { return nil }
                segment.preparedCurveAppearance = segment.curveAppearance(metrics: metrics,
                    inherited: endpoints[..<index].reversed().map(\.editorial))
                return segment
            }
        }.sorted {
            let a = $0.start?.tick ?? Int.min, b = $1.start?.tick ?? Int.min
            return a != b ? a < b : spannerID($0) < spannerID($1)
        }
    }

    private func spannerEndpoint(
        kind: SpannerKind,
        sourceID: ScoreNotationSourceID?,
        fallbackOrdinal: Int,
        role: ScoreCurvePairing.Role?,
        numberToken: String?,
        placement: ScorePlacement?,
        bracket: Bool?,
        tupletDisplay: GrandStaffTupletDisplay?,
        occurrence: LayoutOccurrence,
        groupID: String? = nil,
        tupletRole: ScoreTuplet.Role? = nil,
        curveAppearance: ScoreCurveAppearance = .init(),
        editorial: ScoreEditorial? = nil,
        isVisible: Bool = true
    ) -> SpannerEndpoint {
        let localID = sourceID?.description ?? "\(kind.rawValue):\(fallbackOrdinal)"
        return SpannerEndpoint(
            id: "\(occurrence.occurrenceID):\(localID)",
            sourceOrdinal: sourceID?.sourceOrdinal ?? fallbackOrdinal,
            occurrenceID: occurrence.occurrenceID,
            tick: occurrence.tick,
            staffNumber: occurrence.staffNumber,
            key: SpannerKey(
                kind: kind,
                partID: occurrence.performedID.sourceID.partID,
                voice: occurrence.voice,
                groupID: groupID,
                reference: occurrence.source.appearance.isReferenceNotation(sourceID?.sourceOrdinal)
            ),
            numberToken: numberToken,
            placement: placement,
            bracket: bracket,
            tupletDisplay: tupletDisplay,
            role: role,
            tupletRole: tupletRole,
            curveAppearance: curveAppearance,
            editorial: editorial ?? sourceID.flatMap { occurrence.source.appearance.notationEditorial[$0.sourceOrdinal] },
            isVisible: isVisible
        )
    }

    private func makeTie(_ clipped: ClippedSpannerSegment) -> GrandStaffNotationTie? {
        guard clipped.segment.kind == .tie, let endpoint = clipped.segment.start ?? clipped.segment.end,
              let appearance = clipped.segment.preparedCurveAppearance else { return nil }
        return GrandStaffNotationTie(
            id: spannerID(clipped.segment),
            staffNumber: endpoint.staffNumber,
            voice: endpoint.key.voice,
            numberToken: clipped.segment.start?.numberToken ?? clipped.segment.end?.numberToken,
            appearance: appearance,
            startOccurrenceID: clipped.retainedStartID,
            endOccurrenceID: clipped.retainedEndID,
            startXPosition: clipped.startXPosition,
            endXPosition: clipped.endXPosition,
            continuesFromPrevious: clipped.continuesFromPrevious,
            continuesToNext: clipped.continuesToNext
        )
    }

    private func makeSlur(_ clipped: ClippedSpannerSegment) -> GrandStaffNotationSlur? {
        guard clipped.segment.kind == .slur, let endpoint = clipped.segment.start ?? clipped.segment.end,
              let appearance = clipped.segment.preparedCurveAppearance else { return nil }
        return GrandStaffNotationSlur(
            id: spannerID(clipped.segment),
            staffNumber: endpoint.staffNumber,
            voice: endpoint.key.voice,
            numberToken: clipped.segment.start?.numberToken ?? clipped.segment.end?.numberToken,
            appearance: appearance,
            startOccurrenceID: clipped.retainedStartID,
            endOccurrenceID: clipped.retainedEndID,
            startXPosition: clipped.startXPosition,
            endXPosition: clipped.endXPosition,
            continuesFromPrevious: clipped.continuesFromPrevious,
            continuesToNext: clipped.continuesToNext
        )
    }

    private func makeTuplet(_ clipped: ClippedSpannerSegment) -> GrandStaffNotationTuplet? {
        guard clipped.segment.kind == .tuplet, let endpoint = clipped.segment.start ?? clipped.segment.end,
              let display = clipped.segment.preparedTupletDisplay, display.isVisible else { return nil }
        return GrandStaffNotationTuplet(
            id: spannerID(clipped.segment),
            staffNumber: endpoint.staffNumber,
            voice: endpoint.key.voice,
            numberToken: clipped.segment.start?.numberToken ?? clipped.segment.end?.numberToken,
            display: display,
            bracket: clipped.segment.start?.bracket ?? clipped.segment.end?.bracket,
            placement: clipped.segment.start?.placement ?? clipped.segment.end?.placement,
            startOccurrenceID: clipped.continuesFromPrevious ? nil : clipped.segment.start?.occurrenceID,
            endOccurrenceID: clipped.continuesToNext ? nil : clipped.segment.end?.occurrenceID,
            startXPosition: clipped.startXPosition,
            endXPosition: clipped.endXPosition,
            continuesFromPrevious: clipped.continuesFromPrevious,
            continuesToNext: clipped.continuesToNext,
            nestingLevel: clipped.segment.nestingLevel
        )
    }

    private func makeTuplets(_ spanners: [ClippedSpannerSegment]) -> [GrandStaffNotationTuplet] {
        spanners.compactMap(makeTuplet).sorted {
            if $0.startXPosition != $1.startXPosition { return $0.startXPosition < $1.startXPosition }
            if $0.endXPosition != $1.endXPosition { return $0.endXPosition > $1.endXPosition }
            return $0.id < $1.id
        }
    }

    private func spannerID(_ segment: SpannerSegment) -> String {
        "\(segment.kind.rawValue):\(segment.start?.id ?? "boundary"):\(segment.end?.id ?? "boundary")"
    }

    private func noteStaffStep(_ source: ScoreNotationProjection.SourceNote,
                               staffNumber: Int, lineCount: Int) -> Int? {
        guard !source.isRest else { return nil }
        if let unpitched = source.unpitched {
            switch unpitched {
            case .staffMiddle: return max(1, lineCount) - 1
            case let .display(step, octave):
                return displayStaffStep(step: step, octave: octave, staffNumber: staffNumber,
                    clef: source.clef, lineCount: lineCount)
            case .unsupported: return nil
            }
        }
        return source.writtenPitch.flatMap {
            staffStep(for: $0, staffNumber: staffNumber, clef: source.clef, lineCount: lineCount)
        }
    }

    /// Display coordinates share the current clef; percussion uses G4 on line 2.
    /// This calculation supplies geometry only, never a pitched note.
    private func displayStaffStep(step: String, octave: Int, staffNumber: Int,
                                  clef: ScoreClef?, lineCount: Int) -> Int? {
        guard ["C", "D", "E", "F", "G", "A", "B"].contains(step) else { return nil }
        if clef?.signToken == "percussion" {
            return GrandStaffClefPlacement(signToken: "G", line: 2, staffNumber: staffNumber,
                lineCount: lineCount)?.staffStep(step: step, octave: octave)
        }
        return staffStep(step: step, octave: octave, staffNumber: staffNumber, clef: clef, lineCount: lineCount)
    }

    func staffStep(
        for writtenPitch: ScoreWrittenPitch,
        staffNumber: Int,
        clef: ScoreClef?, lineCount: Int = 5
    ) -> Int? {
        return staffStep(step: writtenPitch.step, octave: writtenPitch.octave, staffNumber: staffNumber, clef: clef, lineCount: lineCount)
    }

    private func staffStep(
        step: String,
        octave: Int,
        staffNumber: Int,
        clef: ScoreClef?, lineCount: Int
    ) -> Int? {
        GrandStaffClefPlacement(signToken: clef?.signToken, line: clef?.line, staffNumber: staffNumber,
            octaveChange: clef?.octaveChange, lineCount: lineCount)?
            .staffStep(step: step, octave: octave)
    }

    private func resolvingDisplayedAccidentals(_ notes: [LayoutNote]) -> [LayoutNote] {
        var accidentalState: [AccidentalMeasureKey: [AccidentalPitchKey: Double]] = [:]
        var activeKeys: [AccidentalMeasureKey: ScoreKeySignature] = [:]
        return notes.sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.staffNumber != rhs.staffNumber { return lhs.staffNumber < rhs.staffNumber }
            if lhs.voice != rhs.voice { return lhs.voice < rhs.voice }
            return lhs.occurrenceID < rhs.occurrenceID
        }.map { note in
            guard note.isBodyVisible, note.measureStyle == nil else { return note }
            guard let writtenPitch = note.writtenPitch else {
                var resolved = note
                resolved.displayedAccidental = accidental(alter: nil, sourceToken: nil, appearance: note.appearance)
                return resolved
            }
            let performedID = note.performedID
            let measureKey = AccidentalMeasureKey(
                partID: performedID.sourceID.partID,
                sourceMeasureIndex: performedID.sourceID.sourceMeasureIndex,
                occurrenceIndex: performedID.occurrenceIndex,
                staffNumber: note.staffNumber
            )
            if activeKeys[measureKey] != note.keySignature {
                activeKeys[measureKey] = note.keySignature
                accidentalState.removeValue(forKey: measureKey)
            }
            let pitchKey = AccidentalPitchKey(step: writtenPitch.step, octave: writtenPitch.octave)
            let keyAlter: Double? = if let signature = note.keySignature {
                signature.alteration(forStep: writtenPitch.step)
            } else { 0 }
            let expectedAlter = accidentalState[measureKey]?[pitchKey] ?? keyAlter
            var resolved = note
            if note.appearance.accidental != .absent || writtenPitch.alter != expectedAlter {
                resolved.displayedAccidental = accidental(
                    alter: writtenPitch.alter,
                    sourceToken: writtenPitch.accidentalToken,
                    appearance: note.appearance
                )
            }
            accidentalState[measureKey, default: [:]][pitchKey] = writtenPitch.alter
            return resolved
        }
    }

    private func accidental(
        alter: Double?, sourceToken: String?, appearance: ScoreNoteAppearance
    ) -> GrandStaffAccidental? {
        let written: ScoreWrittenAccidental?
        switch appearance.accidental {
        case .absent: written = alter.flatMap { .init(kind: .init(alter: $0)) }
        case let .symbol(symbol): written = symbol
        case .unsupported: written = nil
        }
        guard let written else { return nil }
        var enclosures: [GrandStaffGlyphEnclosure] = []
        if appearance.accidentalParenthesized { enclosures.append(.accidentalParentheses) }
        if appearance.accidentalBracketed { enclosures.append(.accidentalBrackets) }
        guard let ink = GrandStaffAccidentalInk(written, enclosures: enclosures, metrics: metrics) else { return nil }
        return GrandStaffAccidental(
            written: written,
            sourceToken: sourceToken,
            alter: alter,
            ink: ink,
            argb: appearance.accidentalStyle.color
                ?? appearance.noteStyle.color,
            style: .init(attributes: appearance.accidentalStyle, metrics: metrics)
        )
    }

    private func ledgerStaffSteps(for staffStep: Int, lineCount: Int = 5) -> [Int] {
        guard lineCount > 0, let topStep = Int(exactly: 2 * Double(lineCount - 1)) else { return [] }
        guard staffStep < 0 || staffStep > topStep else { return [] }

        var steps: [Int] = []
        if staffStep < 0 {
            var cursor = staffStep
            while cursor < 0 {
                if cursor % 2 == 0 { steps.append(cursor) }
                cursor += 1
            }
        } else {
            var cursor = staffStep
            while cursor > topStep {
                if cursor % 2 == 0 { steps.append(cursor) }
                cursor -= 1
            }
        }
        return steps
    }

    private func makeBarlineTicks(measureSpans: [ScoreMeasureSpan]) -> Set<Int> {
        guard let headerStartTick = measureSpans.map(\.startTick).min() else { return [] }
        var ticks = Set(measureSpans.flatMap { [$0.startTick, $0.endTick] })
        // ponytail: the fixed clef/key/meter header owns the first measure start; pagination can add system-start rules later.
        ticks.remove(headerStartTick)
        return ticks
    }

    private struct FingeringSource {
        let performedID: ScoreNoteOccurrenceID
        let editorialByOrdinal: [Int: ScoreEditorial]
    }

    /// Measure source-authored point ink before assembling note attachments.
    /// The later collision pass consumes both groups in the original order.
    private func writtenPointMarks(_ sourceMarks: [ScoreNotationProjection.Mark],
                                   items: [GrandStaffNotationItem],
                                   rests: [GrandStaffNotationRest], staffLayout: ScoreStaffLayout,
                                   imageFailures: inout [String: GrandStaffImageInk.Failure],
                                   symbolFailures: inout [String: GrandStaffSymbolInk.Failure]) -> [GrandStaffNotationMark] {
        let restsByID = Dictionary(uniqueKeysWithValues: rests.map { ($0.id, $0) })
        return sourceMarks.compactMap { source -> GrandStaffNotationMark? in
            guard source.kind != .pedalContinue,
                  source.fermataAppearance?.isRenderable != false,
                  source.fermataAppearance?.isPrintObjectVisible != false else { return nil }
            let kind: GrandStaffNotationMark.Kind = switch source.kind {
            case .dynamic: .dynamic
            case .tempo: .tempo
            case .text: .text
            case .rehearsal: .rehearsal
            case .harmony: .harmony
            case .figuredBass: .figuredBass
            case .symbol: .symbol
            case .pedalStart: .pedalStart
            case .pedalStop: .pedalStop
            case .pedalChange: .pedalChange
            case .pedalContinue: .pedalContinue
            case .fermata: .fermata
            case .repeatForward: .repeatForward
            case .repeatBackward: .repeatBackward
            case .endingStart: .endingStart
            case .endingStop: .endingStop
            case .endingDiscontinue: .endingDiscontinue
            }
            let voice = source.voice ?? 1
            let matchingItems = items.filter {
                $0.tick == source.tick &&
                    (source.staff == nil || $0.staffNumber == resolvedStaffNumber(source.staff)) &&
                    (source.voice == nil || $0.voice == source.voice)
            }
            let attachedItem = source.attachedNoteID.flatMap { id in
                matchingItems.first { $0.occurrenceID == id.description }
            }
            let attachedRest = source.attachedNoteID.flatMap { restsByID[$0.description] }
            let staffNumber = attachedItem?.staffNumber ?? attachedRest?.staffNumber
                ?? source.staff.map(resolvedStaffNumber)
                ?? matchingItems.first?.staffNumber
                ?? (kind == .pedalStart || kind == .pedalStop || kind == .pedalChange ? 2 : 1)
            let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: staffNumber, atTick: source.tick))
            let imageResolution: Result<GrandStaffImageInk, GrandStaffImageInk.Failure>?
            if case let .image(image) = source.writtenPoint?.runs.first {
                let result = GrandStaffImageInk.resolve(image, metrics: metrics, editorial: source.writtenPoint?.editorial)
                imageResolution = result
                if case let .failure(reason) = result { imageFailures[source.id] = reason }
            } else {
                imageResolution = nil
            }
            var symbolFailure: GrandStaffSymbolInk.Failure?
            let pointInk = source.writtenPoint.flatMap { GrandStaffPointInk.make(source: $0, kind: kind,
                fermataAppearance: source.fermataAppearance, metrics: metrics, dimensions: dimensions,
                imageResolution: imageResolution, onSymbolFailure: { symbolFailure = $0 }) }
            if let symbolFailure { symbolFailures[source.id] = symbolFailure }
            guard source.writtenPoint == nil || pointInk != nil else { return nil }
            let placement: GrandStaffNotationPlacement
            if source.placement == .above {
                placement = .above
            } else if source.placement == .below {
                placement = .below
            } else if let appearance = source.fermataAppearance, let orientation = appearance.orientation {
                placement = orientation == .upright ? .above : .below
            } else {
                placement = resolvedMarkPlacement(placement: source.placement, kind: kind, voice: voice)
            }
            let barlineAttached = source.writtenPoint?.owner.isBarline == true
            let noteOwnedSymbol: Bool
            if kind == .symbol, case .note = source.writtenPoint?.owner {
                noteOwnedSymbol = true
            } else {
                noteOwnedSymbol = false
            }
            let anchorsToNote = (kind == .fermata && !barlineAttached) || noteOwnedSymbol
            let anchorsToStaff = kind == .harmony || kind == .figuredBass
            // A note-owned symbol follows its actual owner, not another chord member.
            let anchors: [GrandStaffNotationItem] = if noteOwnedSymbol {
                attachedItem.map { [$0] } ?? []
            } else if let attachedItem {
                matchingItems.filter { $0.staffNumber == staffNumber && $0.chordID == attachedItem.chordID }
            } else {
                matchingItems
            }
            return GrandStaffNotationMark(
                id: source.id,
                tick: source.tick,
                xPosition: 0,
                staffNumber: staffNumber,
                voice: voice,
                kind: kind,
                text: source.text,
                placement: placement,
                collisionLevel: 0,
                minimumStaffStep: barlineAttached || anchorsToStaff ? 0 : anchorsToNote ? (attachedRest?.staffStep ?? anchors.map(\.staffStep).min()) : nil,
                maximumStaffStep: barlineAttached || anchorsToStaff ? dimensions.centerStep * 2 : anchorsToNote ? (attachedRest?.staffStep ?? anchors.map(\.staffStep).max()) : nil,
                minimumStaffNumber: anchorsToNote || barlineAttached || anchorsToStaff ? staffNumber : nil,
                maximumStaffNumber: anchorsToNote || barlineAttached || anchorsToStaff ? staffNumber : nil,
                fermataAppearance: source.fermataAppearance,
                attachedRestID: attachedRest?.id,
                attachedItemID: attachedItem?.id,
                pointInk: pointInk, dimensions: dimensions
            )
        }
    }

    private func notationMarks(
        writtenMarks: [GrandStaffNotationMark],
        items: [GrandStaffNotationItem],
        fingeringSources: [String: FingeringSource],
        rests: [GrandStaffNotationRest],
        restArticulations: [String: [ScoreArticulationAppearance]],
        ornamentsByOccurrenceID: [String: [ScorePerformanceNotation]],
        accidentalsByOccurrenceID: [String: [GrandStaffAccidentalMarkInk]],
        arpeggioMarks: [GrandStaffNotationMark],
        nonArpeggiateMarks: [GrandStaffNotationMark],
        staffLayout: ScoreStaffLayout
    ) -> [GrandStaffNotationMark] {
        var marks = writtenMarks

        func ornamentMarks(occurrenceID: String, tick: Int, durationTicks: Int, staff: Int, voice: Int,
                           staffStep: Int, restID: String? = nil) -> [GrandStaffNotationMark] {
            var result: [GrandStaffNotationMark] = []
            let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: staff, atTick: tick))
            let accidentalInks = accidentalsByOccurrenceID[occurrenceID] ?? []
            var byOrnamentID: [ScoreNotationSourceID: [GrandStaffAccidentalMarkInk]] = [:]
            for (index, ink) in accidentalInks.enumerated() {
                switch ink.appearance.attachment {
                case .note:
                    if let mark = ink.standaloneMark(occurrenceID: occurrenceID, index: index,
                        tick: tick, staff: staff, voice: voice, staffStep: staffStep, restID: restID, dimensions: dimensions) {
                        result.append(mark)
                    }
                case let .ornament(id?):
                    byOrnamentID[id, default: []].append(ink)
                case .ornament(nil):
                    break
                }
            }
            for (index, notation) in (ornamentsByOccurrenceID[occurrenceID] ?? []).enumerated() {
                guard let ornament = notation.writtenOrnament else { continue }
                let attached = notation.sourceID.flatMap { byOrnamentID[$0] } ?? []
                let position = GrandStaffWrittenPosition(notation.style)
                guard let ink = GrandStaffOrnamentInk(ornament, accidentals: attached, metrics: metrics,
                    argb: notation.style.color, writtenPosition: position,
                    fontSizeRatio: metrics.musicFontRatio(notation.style.fontSize), editorial: notation.editorial,
                    dimensions: dimensions) else { continue }
                let kind = GrandStaffNotationMark.Kind.ornament(ink)
                // A delayed turn belongs to this written note but is engraved in its time interval.
                let displayTick = tick + (ornament.timing == .delayed && position?.defaultX == nil ? max(0, durationTicks) / 2 : 0)
                result.append(GrandStaffNotationMark(
                    id: "\(occurrenceID):ornament:\(notation.sourceID?.sourceOrdinal ?? index)",
                    tick: displayTick, xPosition: 0, staffNumber: staff, voice: voice, kind: kind, text: nil,
                    placement: resolvedMarkPlacement(placement: notation.style.placement, kind: kind, voice: voice),
                    collisionLevel: 0, minimumStaffStep: staffStep, maximumStaffStep: staffStep,
                    minimumStaffNumber: staff, maximumStaffNumber: staff,
                    attachedRestID: restID, attachedItemID: restID == nil ? occurrenceID : nil, dimensions: dimensions
                ))
            }
            return result
        }

        for item in items {
            marks.append(contentsOf: ornamentMarks(occurrenceID: item.occurrenceID, tick: item.tick, durationTicks: item.durationTicks,
                staff: item.staffNumber, voice: item.voice, staffStep: item.staffStep))
            for (index, appearance) in item.articulations.enumerated() {
                if let mark = appearance.notationMark(
                    occurrenceID: item.id, index: index, tick: item.tick, staffNumber: item.staffNumber,
                    voice: item.voice, minimumStaffStep: item.staffStep, maximumStaffStep: item.staffStep,
                    rightInkExtent: item.horizontalInkExtents(metrics: metrics).right,
                    leftInkExtent: item.horizontalInkExtents(metrics: metrics).left, metrics: metrics,
                    dimensions: .init(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick))
                ) {
                    marks.append(mark)
                }
            }
            guard let occurrence = fingeringSources[item.occurrenceID] else { continue }
            let editorialByOrdinal = occurrence.editorialByOrdinal
            for (index, display) in GrandStaffFingeringDisplay.clusters(item.fingerings,
                editorialByOrdinal: editorialByOrdinal).enumerated() {
                let written = display.writtenPoint(owner: occurrence.performedID, tick: item.tick,
                    ordinal: display.fingerings.first?.fingering.sourceID?.sourceOrdinal ?? index,
                    editorialByOrdinal: editorialByOrdinal)
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick))
                guard let ink = GrandStaffPointInk.make(source: written, kind: .fingering, metrics: metrics, dimensions: dimensions) else { continue }
                let placement = resolvedMarkPlacement(
                    placement: display.placement,
                    kind: .fingering,
                    voice: item.voice
                )
                marks.append(GrandStaffNotationMark(
                    id: display.fingerings.first?.fingering.sourceID.map { "\($0.description)@\(item.id)" } ?? "\(item.id):fingering:\(index)",
                    tick: item.tick,
                    xPosition: 0,
                    staffNumber: item.staffNumber,
                    voice: item.voice,
                    kind: .fingering,
                    text: display.text,
                    placement: placement,
                    collisionLevel: 0,
                    minimumStaffStep: item.staffStep,
                    maximumStaffStep: item.staffStep,
                    minimumStaffNumber: item.staffNumber,
                    maximumStaffNumber: item.staffNumber,
                    attachedItemID: item.id,
                    pointInk: ink, dimensions: dimensions
                ))
            }
        }

        for rest in rests {
            marks.append(contentsOf: ornamentMarks(occurrenceID: rest.id, tick: rest.tick, durationTicks: rest.durationTicks,
                staff: rest.staffNumber, voice: rest.voice, staffStep: rest.staffStep, restID: rest.id))
            let rightExtent = rest.horizontalInkExtents(metrics: metrics).right
            for (index, appearance) in (restArticulations[rest.id] ?? []).enumerated() {
                if let mark = appearance.notationMark(
                    occurrenceID: rest.id, index: index, tick: rest.tick, staffNumber: rest.staffNumber,
                    voice: rest.voice, minimumStaffStep: rest.staffStep, maximumStaffStep: rest.staffStep,
                    rightInkExtent: rightExtent, leftInkExtent: rest.horizontalInkExtents(metrics: metrics).left,
                    attachedRestID: rest.id, metrics: metrics,
                    dimensions: .init(staffLayout.pianoDefinition(staffNumber: rest.staffNumber, atTick: rest.tick))
                ) {
                    marks.append(mark)
                }
            }
        }

        marks.append(contentsOf: arpeggioMarks)
        marks.append(contentsOf: nonArpeggiateMarks)
        return marks
    }

    private func positionMarks(_ marks: [GrandStaffNotationMark],
                               items: [GrandStaffNotationItem], chords: [GrandStaffNotationChord],
                               beamedChordIDs: Set<String>, rests: [GrandStaffNotationRest]) -> [GrandStaffNotationMark] {
        let restsByID = Dictionary(uniqueKeysWithValues: rests.map { ($0.id, $0) })
        let chordByID = Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) })
        let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var nextLevelByCollisionKey: [String: Int] = [:]
        var directionLane: [String: (right: Double, level: Int)] = [:]
        return marks.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if $0.staffNumber != $1.staffNumber { return $0.staffNumber < $1.staffNumber }
            if let a = $0.pointInk?.source, let b = $1.pointInk?.source,
               a.owner == b.owner {
                return a.sourceElementOrdinal < b.sourceElementOrdinal
            }
            return $0.id < $1.id
        }.compactMap { mark -> GrandStaffNotationMark? in
            let key = "\(mark.tick):\(mark.staffNumber):\(mark.placement)"
            // An explicit x origin is the actual written head/rest left edge,
            // including chord displacement and cue-size scaling.
            let dim = mark.dimensions
            let referenceLeft: Double
            if mark.pointInk?.harmonicGeometry != nil {
                referenceLeft = 0
            } else if let item = mark.attachedItemID.flatMap({ itemByID[$0] }) {
                let bounds = item.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
                referenceLeft = (item.noteheadXOffset * metrics.noteheadColumnWidth + bounds.minX)
                    * item.glyphScale(metrics: metrics) * dim.inkScale
            } else if let rest = mark.attachedRestID.flatMap({ restsByID[$0] }) {
                let bounds = rest.glyphToken.flatMap(metrics.bounds) ?? metrics.noteheadViewportBounds
                referenceLeft = bounds.minX * rest.glyphScale(metrics: metrics) * dim.inkScale
            } else {
                referenceLeft = 0
            }
            let laneKey = mark.pointInk.flatMap { ink -> String? in
                guard case let .direction(occurrence) = ink.source.owner,
                      mark.writtenPosition?.defaultX == nil else { return nil }
                return "\(occurrence.description):\(key)"
            }
            let previous = laneKey.flatMap { directionLane[$0] }
            let automaticOffset = if let previous, let ink = mark.pointInk {
                previous.right + dim.globalInk(0.2) - ink.bounds.minX
            } else {
                mark.rightOffsetStaffSpaces
            }
            let horizontalOffset = mark.writtenPosition?.x(automatic: automaticOffset ?? 0,
                origin: referenceLeft) ?? (automaticOffset ?? 0)
            let usesLane = !mark.followsNotePitch && mark.writtenPosition?.defaultY == nil
            var level = usesLane ? (previous?.level ?? nextLevelByCollisionKey[key, default: 0]) : 0
            // Measured ornament and accidental ink clears its actual note/rest boundary and stem tip.
            if let ink = mark.measuredInkBounds ?? (dim.staffScale == 0 ? mark.pointInkBounds(metrics: metrics) : nil), usesLane {
                let outward: Double = mark.placement == .below ? -1 : 1
                var clearance = dim.globalInk(metrics.markNoteGap)
                if let rest = mark.attachedRestID.flatMap({ restsByID[$0] }),
                   let bounds = rest.glyphToken.flatMap(metrics.bounds) {
                    let edge = mark.placement == .below ? -bounds.minY : bounds.maxY
                    clearance = max(clearance, dim.globalInk(edge * rest.glyphScale(metrics: metrics) + 0.25))
                }
                if let item = mark.attachedItemID.flatMap({ itemByID[$0] }) {
                    if let bounds = item.noteheadBounds(metrics: metrics) {
                        let edge = mark.placement == .below ? -bounds.minY : bounds.maxY
                        clearance = max(clearance, dim.globalInk(edge * item.glyphScale(metrics: metrics) + 0.25))
                    }
                    let chord = item.chordID.flatMap { chordByID[$0] }
                    if let end = chord?.stem(on: mark.placement).flatMap({ itemByID[$0.endItemID] }),
                       let tip = metrics.stemTipClearance(
                            inkMinX: ink.minX + horizontalOffset, inkMaxX: ink.maxX + horizontalOffset, placement: mark.placement,
                            item: item, chord: chord, stemEndItem: end,
                            isBeamed: item.chordID.map(beamedChordIDs.contains) ?? false, dimensions: dim) {
                        clearance = max(clearance, tip + outward * dim.baseline(end.staffStep - item.staffStep))
                    }
                }
                let needed = (max(0, clearance - dim.globalInk(metrics.markNoteGap)) / dim.globalInk(metrics.markCollisionStride)).rounded(.up)
                guard let minimumLevel = Int(exactly: needed) else { return nil }
                level = max(level, minimumLevel)
            }
            // Measured marks occupy their actual height, not just one ordinary lane.
            if usesLane {
                let needed = mark.measuredInkBounds.map {
                    max(1, ((dim.localInk($0.height) + 0.25) / metrics.markCollisionStride).rounded(.up))
                } ?? 1
                guard let occupiedLevels = Int(exactly: needed) else { return nil }
                let (nextLevel, overflow) = level.addingReportingOverflow(occupiedLevels)
                guard !overflow else { return nil }
                nextLevelByCollisionKey[key] = max(nextLevelByCollisionKey[key, default: 0], nextLevel)
            }
            if let laneKey, let ink = mark.pointInk {
                directionLane[laneKey] = (right: horizontalOffset + ink.bounds.maxX, level: level)
            }
            let anchorRange: ClosedRange<Int>?
            if let appearance = mark.articulationAppearance,
               let item = mark.attachedItemID.flatMap({ itemByID[$0] }) {
                let chord = item.chordID.flatMap { chordByID[$0] }
                guard let range = appearance.staffStepRange(item: item, chord: chord,
                    stemEndItem: chord?.stem(on: appearance.resolvedPlacement(voice: item.voice)).flatMap { itemByID[$0.endItemID] },
                    isBeamed: item.chordID.map(beamedChordIDs.contains) ?? false,
                    collisionLevel: level, horizontalOffset: horizontalOffset, metrics: metrics, dimensions: dim) else { return nil }
                anchorRange = range
            } else {
                anchorRange = nil
            }
            let positioned = GrandStaffNotationMark(
                id: mark.id,
                tick: mark.tick,
                xPosition: mark.xPosition,
                staffNumber: mark.staffNumber,
                voice: mark.voice,
                kind: mark.kind,
                text: mark.text,
                placement: mark.placement,
                collisionLevel: level,
                minimumStaffStep: anchorRange?.lowerBound ?? mark.minimumStaffStep,
                maximumStaffStep: anchorRange?.upperBound ?? mark.maximumStaffStep,
                minimumStaffNumber: mark.minimumStaffNumber,
                maximumStaffNumber: mark.maximumStaffNumber,
                fermataAppearance: mark.fermataAppearance,
                attachedRestID: mark.attachedRestID,
                articulationAppearance: mark.articulationAppearance,
                rightOffsetStaffSpaces: automaticOffset,
                attachedItemID: mark.attachedItemID,
                pointReferenceLeft: referenceLeft, arpeggioInk: mark.arpeggioInk,
                nonArpeggiateInk: mark.nonArpeggiateInk, pointInk: mark.pointInk, dimensions: mark.dimensions
            )
            return positioned.hasRepresentablePointGeometry(metrics: metrics) ? positioned : nil
        }
    }

    private func arpeggioMarks(
        occurrences: [LayoutOccurrence], items: [GrandStaffNotationItem], staffLayout: ScoreStaffLayout
    ) -> [GrandStaffNotationMark] {
        struct Key: Hashable {
            let part: String
            let measure: Int
            let sourceTick: Int
            let tick: Int
            let occurrenceIndex: Int
            let number: String
            let reference: Bool
        }
        struct Member {
            let item: GrandStaffNotationItem
            let fact: ScoreArpeggiate
            let editorial: ScoreEditorial?
        }
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var groups: [Key: [Member]] = [:]
        for occurrence in occurrences {
            guard let item = itemsByID[occurrence.occurrenceID] else { continue }
            for fact in occurrence.source.arpeggiates where fact.isPrintObjectVisible
                && fact.hasSupportedDirection {
                let key = Key(part: occurrence.source.id.partID, measure: occurrence.source.id.sourceMeasureIndex,
                    sourceTick: occurrence.source.writtenOnTick, tick: occurrence.tick,
                    occurrenceIndex: occurrence.performedID.occurrenceIndex, number: fact.groupID,
                    reference: occurrence.source.appearance.isReferenceNotation(fact.sourceID?.sourceOrdinal))
                groups[key, default: []].append(Member(item: item, fact: fact,
                    editorial: fact.sourceID.flatMap { occurrence.source.appearance.notationEditorial[$0.sourceOrdinal] }))
            }
        }

        func sortedMembers(_ members: [Member]) -> [Member] {
            members.sorted {
                if $0.item.staffNumber != $1.item.staffNumber { return $0.item.staffNumber < $1.item.staffNumber }
                if $0.item.staffStep != $1.item.staffStep { return $0.item.staffStep > $1.item.staffStep }
                if $0.item.id != $1.item.id { return $0.item.id < $1.item.id }
                return ($0.fact.sourceID?.sourceOrdinal ?? 0) < ($1.fact.sourceID?.sourceOrdinal ?? 0)
            }
        }
        func horizontalOwner(_ members: [Member]) -> (Member, GrandStaffWrittenPosition)? {
            for member in members {
                if let position = GrandStaffWrittenPosition(member.fact.style), position.hasHorizontal {
                    return (member, position)
                }
            }
            return nil
        }
        let orderedGroups = groups.map { (key: $0.key, members: sortedMembers($0.value)) }.sorted {
            if $0.key.tick != $1.key.tick { return $0.key.tick < $1.key.tick }
            // Reserve explicitly positioned signs before automatically positioned ones.
            let a = horizontalOwner($0.members)?.1.defaultX != nil
            let b = horizontalOwner($1.members)?.1.defaultX != nil
            if a != b { return a }
            if $0.key.part != $1.key.part { return $0.key.part < $1.key.part }
            if $0.key.measure != $1.key.measure { return $0.key.measure < $1.key.measure }
            if $0.key.sourceTick != $1.key.sourceTick { return $0.key.sourceTick < $1.key.sourceTick }
            if $0.key.occurrenceIndex != $1.key.occurrenceIndex { return $0.key.occurrenceIndex < $1.key.occurrenceIndex }
            if $0.key.number != $1.key.number { return $0.key.number < $1.key.number }
            return !$0.key.reference && $1.key.reference
        }
        func dimensions(_ item: GrandStaffNotationItem) -> GrandStaffStaffGeometry.Dimensions {
            .init(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick))
        }
        let rightEdgesByTick = Dictionary(grouping: items, by: \.tick).mapValues { members in
            -(members.map { dimensions($0).globalInk($0.horizontalInkExtents(metrics: metrics).left) }.max() ?? 0) - 0.35
        }

        return orderedGroups.enumerated().compactMap { order, group in
            let (key, members) = group
            guard let top = members.first, let bottom = members.last else { return nil }
            let direction = Set(members.compactMap { $0.fact.direction })
                .sorted { $0.rawValue < $1.rawValue }.first
            let token: GrandStaffGlyphToken = switch direction {
            case .up: .arpeggiatoUp
            case .down: .arpeggiatoDown
            case nil: .arpeggiato
            }
            guard let bounds = metrics.bounds(for: token) else { return nil }
            let topDimensions = dimensions(top.item), bottomDimensions = dimensions(bottom.item)
            let automaticUpper = topDimensions.baseline(top.item.staffStep)
                + topDimensions.globalInk(top.item.glyphScale(metrics: metrics) * 0.5)
            let automaticLower = bottomDimensions.baseline(bottom.item.staffStep)
                - bottomDimensions.globalInk(bottom.item.glyphScale(metrics: metrics) * 0.5)
            let upper = GrandStaffWrittenPosition(top.fact.style)?.y(
                automatic: automaticUpper, origin: topDimensions.height) ?? automaticUpper
            let lower = GrandStaffWrittenPosition(bottom.fact.style)?.y(
                automatic: automaticLower, origin: bottomDimensions.height) ?? automaticLower
            let horizontal = horizontalOwner(members)
            let absoluteX = horizontal.flatMap { member, position -> Double? in
                guard let x = position.defaultX else { return nil }
                let head = member.item.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
                let scale = dimensions(member.item).globalInk(member.item.glyphScale(metrics: metrics))
                return (member.item.noteheadXOffset * metrics.noteheadColumnWidth + head.minX) * scale + x
            }
            let ink = GrandStaffArpeggioInk(
                upper: .init(staffNumber: top.item.staffNumber, yStaffSpaces: upper),
                lower: .init(staffNumber: bottom.item.staffNumber, yStaffSpaces: lower),
                glyphBounds: bounds, automaticRight: rightEdgesByTick[key.tick] ?? -0.35,
                absoluteX: absoluteX, relativeX: horizontal?.1.relativeX ?? 0,
                argb: members.lazy.compactMap { $0.fact.style.color }.first,
                editorial: .init(members.map(\.editorial), metrics: metrics), inkScale: topDimensions.inkScale,
                layoutOrder: order)
            return GrandStaffNotationMark(
                id: "arpeggio-\(key.part):\(key.measure):\(key.sourceTick):\(key.occurrenceIndex):\(key.tick):\(key.number)" + (key.reference ? ":reference" : ""),
                tick: key.tick, xPosition: 0, staffNumber: top.item.staffNumber, voice: top.item.voice,
                kind: .arpeggio(token), text: nil, placement: .left, collisionLevel: 0,
                minimumStaffStep: bottom.item.staffStep, maximumStaffStep: top.item.staffStep,
                minimumStaffNumber: bottom.item.staffNumber, maximumStaffNumber: top.item.staffNumber,
                arpeggioInk: ink, dimensions: topDimensions
            )
        }
    }

    private func measureVerticalMarkBounds(
        _ marks: [GrandStaffNotationMark], input: Input,
        staffExtents: [(tick: Int, staffNumber: Int, step: Int)],
        contentExtents: [(tick: Int, staffNumber: Int, step: Int)]
    ) -> [GrandStaffNotationMark] {
        guard marks.contains(where: { $0.arpeggioInk != nil || $0.nonArpeggiateInk != nil }) else { return marks }
        let staffLayout = input.projection.staffLayout
        let states = GrandStaffStaffGeometry.allStates(staffLayout, range: nil)
        let bounds = GrandStaffNotationViewportLayoutService.StaffStepBounds.resolve(
            staffLayout: staffLayout, extents: staffExtents)
        let contentStaffNumbers = Set(contentExtents.map(\.staffNumber))
        var gaps = GrandStaffStaffGeometry.gaps(states: states, ranges: bounds.ranges,
            contentStaffNumbers: contentStaffNumbers, writtenStaffDistances: [:])
        var writtenDistances: [Int: Double] = [:]
        var minimumGaps: [Int: Double] = [:]
        let sourceDistances = [input.projection.printLayout.system.staffDistances]
            + input.projection.printLayout.measures.values.map { $0.system.staffDistances }
        for distances in sourceDistances {
            writtenDistances.merge(distances, uniquingKeysWith: max)
            for (staff, distance) in distances {
                minimumGaps[staff] = min(minimumGaps[staff] ?? GrandStaffStaffGeometry.minimumGap,
                    max(GrandStaffStaffGeometry.minimumClearance, distance))
            }
        }
        // Full-score extents and source distances bound every scrolling/paper
        // slice. Non-arpeggiate endpoints can invert: abs(bottom - top) is
        // convex, so its widest enclosure is at either gap-range endpoint.
        let paperGaps = GrandStaffStaffGeometry.gaps(states: states, ranges: bounds.ranges,
            contentStaffNumbers: contentStaffNumbers, writtenStaffDistances: writtenDistances)
        gaps.merge(paperGaps, uniquingKeysWith: max)
        func makeFrame(_ tick: Int, gaps: [Int: Double]) -> GrandStaffStaffGeometry.Frame {
            .init(state: .init(staffLayout, at: tick), origin: 0,
                gap: GrandStaffStaffGeometry.minimumGap, unit: 1, gaps: gaps.mapValues { CGFloat($0) })
        }
        var result = marks
        var rightEdges: [Int: Double] = [:]
        let arpeggios = result.indices.filter { result[$0].arpeggioInk != nil }.sorted {
            (result[$0].arpeggioInk?.layoutOrder ?? 0) < (result[$1].arpeggioInk?.layoutOrder ?? 0)
        }
        for index in arpeggios {
            guard var ink = result[index].arpeggioInk else { continue }
            let frame = makeFrame(result[index].tick, gaps: gaps)
            guard frame.isRepresentable else { continue }
            ink.automaticRight = rightEdges[result[index].tick] ?? ink.automaticRight
            if let geometry = ink.geometry(staffBottom: { Double(frame.staff($0).bottom) }) {
                ink.horizontalBounds = geometry.bounds.minX...geometry.bounds.maxX
                rightEdges[result[index].tick] = min(ink.automaticRight, geometry.bounds.minX - 0.25)
            }
            result[index].arpeggioInk = ink
        }
        for index in result.indices {
            guard var ink = result[index].nonArpeggiateInk else { continue }
            let frame = makeFrame(result[index].tick, gaps: gaps)
            let minimumFrame = makeFrame(result[index].tick, gaps: minimumGaps)
            let bounds = [minimumFrame, frame].filter(\.isRepresentable).compactMap { value in
                ink.geometry(staffBottom: { Double(value.staff($0).bottom) },
                    collisionLevel: result[index].collisionLevel)?.bounds
            }
            if let left = bounds.map(\.minX).min(), let right = bounds.map(\.maxX).max() {
                ink.horizontalBounds = left...right
            }
            result[index].nonArpeggiateInk = ink
        }
        return result.filter {
            ($0.arpeggioInk == nil && $0.nonArpeggiateInk == nil) || $0.verticalMarkHorizontalBounds != nil
        }
    }

    private func nonArpeggiateMarks(
        _ pairing: ScoreNonArpeggiatePairing, occurrences: [LayoutOccurrence],
        items: [GrandStaffNotationItem], staffLayout: ScoreStaffLayout
    ) -> [GrandStaffNotationMark] {
        let occurrencesBySourceID = Dictionary(grouping: occurrences, by: { $0.source.id })
        let itemsByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let itemsByTick = Dictionary(grouping: items, by: \.tick)
        return pairing.spans.flatMap { span -> [GrandStaffNotationMark] in
            guard span.top.isPrintObjectVisible, span.bottom.isPrintObjectVisible else { return [] }
            let tops = occurrencesBySourceID[span.top.sourceID.sourceNoteID] ?? []
            let bottoms = occurrencesBySourceID[span.bottom.sourceID.sourceNoteID] ?? []
            let bottomsByTick = Dictionary(grouping: bottoms, by: \.tick)
            return tops.compactMap { occurrence in
                guard let top = itemsByID[occurrence.occurrenceID],
                      let candidates = bottomsByTick[occurrence.tick], candidates.count == 1,
                      let bottom = itemsByID[candidates[0].occurrenceID],
                      top.staffNumber < bottom.staffNumber ||
                          (top.staffNumber == bottom.staffNumber && top.staffStep >= bottom.staffStep)
                else { return nil }
                func dimensions(_ item: GrandStaffNotationItem) -> GrandStaffStaffGeometry.Dimensions {
                    .init(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick))
                }
                let topDimensions = dimensions(top), bottomDimensions = dimensions(bottom)
                let leftExtent = (itemsByTick[top.tick] ?? [top])
                    .map { dimensions($0).globalInk($0.horizontalInkExtents(metrics: metrics).left) }.max() ?? 0
                let automaticX = -leftExtent - 0.8
                let topPosition = GrandStaffWrittenPosition(span.top.style)
                let bottomPosition = GrandStaffWrittenPosition(span.bottom.style)
                func writtenX(_ position: GrandStaffWrittenPosition?, item: GrandStaffNotationItem)
                    -> (x: Double, isAbsolute: Bool)? {
                    guard let position, position.hasHorizontal else { return nil }
                    let head = item.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
                    let left = (item.noteheadXOffset * metrics.noteheadColumnWidth + head.minX)
                        * dimensions(item).globalInk(item.glyphScale(metrics: metrics))
                    return (position.x(automatic: automaticX, origin: left), position.defaultX != nil)
                }
                let topX = writtenX(topPosition, item: top)
                let bottomX = writtenX(bottomPosition, item: bottom)
                let a = topX ?? bottomX ?? (automaticX, false)
                let b = bottomX ?? topX ?? (automaticX, false)
                let automaticUpper = topDimensions.baseline(top.staffStep)
                    + topDimensions.globalInk(top.glyphScale(metrics: metrics) * 0.45)
                let automaticLower = bottomDimensions.baseline(bottom.staffStep)
                    - bottomDimensions.globalInk(bottom.glyphScale(metrics: metrics) * 0.45)
                let ink = GrandStaffNonArpeggiateInk(
                    upper: .init(staffNumber: top.staffNumber,
                        yStaffSpaces: topPosition?.y(automatic: automaticUpper, origin: topDimensions.height) ?? automaticUpper,
                        x: a.x, isAbsoluteX: a.isAbsolute),
                    lower: .init(staffNumber: bottom.staffNumber,
                        yStaffSpaces: bottomPosition?.y(automatic: automaticLower, origin: bottomDimensions.height) ?? automaticLower,
                        x: b.x, isAbsoluteX: b.isAbsolute),
                    argb: span.top.style.color
                        ?? span.bottom.style.color,
                    editorial: .init([occurrence.source.appearance.notationEditorial[span.top.sourceID.sourceOrdinal],
                        candidates[0].source.appearance.notationEditorial[span.bottom.sourceID.sourceOrdinal]], metrics: metrics),
                    inkScale: topDimensions.inkScale)
                return GrandStaffNotationMark(
                    id: "\(top.id):non-arpeggiate:\(span.top.sourceID.sourceOrdinal):\(bottom.id)",
                    tick: top.tick, xPosition: 0, staffNumber: top.staffNumber, voice: top.voice,
                    kind: .nonArpeggiate, text: nil, placement: .left, collisionLevel: 0,
                    minimumStaffStep: bottom.staffStep, maximumStaffStep: top.staffStep,
                    minimumStaffNumber: bottom.staffNumber, maximumStaffNumber: top.staffNumber,
                    nonArpeggiateInk: ink, dimensions: topDimensions
                )
            }
        }
    }

    private func resolvedMarkPlacement(
        placement: ScorePlacement?,
        kind: GrandStaffNotationMark.Kind,
        voice: Int
    ) -> GrandStaffNotationPlacement {
        switch placement {
        case .above: return .above
        case .below: return .below
        default: break
        }
        return switch kind {
        case .tempo, .text, .rehearsal, .harmony, .symbol, .ornament, .accidentalMark, .endingStart, .endingStop, .endingDiscontinue: .above
        case .dynamic, .figuredBass, .pedalStart, .pedalStop, .pedalChange, .pedalContinue: .below
        case .repeatForward, .repeatBackward, .arpeggio, .nonArpeggiate: .left
        case .fermata, .articulation, .pitchGesture, .fingering: voice.isMultiple(of: 2) ? .below : .above
        }
    }

    private func isBarlineMark(_ kind: GrandStaffNotationMark.Kind) -> Bool {
        switch kind {
        case .repeatForward, .repeatBackward, .endingStart, .endingStop, .endingDiscontinue: true
        default: false
        }
    }

    private func writtenMeasureSpacings(_ input: Input) -> [GrandStaffHorizontalSpacingService.WrittenMeasureSpacing] {
        let measures = Dictionary(grouping: input.measureSpans, by: \.startTick).values.compactMap { group in
            group.sorted {
                if $0.endTick != $1.endTick { return $0.endTick > $1.endTick }
                return $0.partID < $1.partID
            }.first
        }.sorted { $0.startTick < $1.startTick }
        return measures.enumerated().map { index, measure in
            let print = input.projection.printLayout.measure(measure.sourceMeasureID)
            let distance = index == 0 || print.newSystem == true || print.newPage == true
                ? 0 : min(4096, print.distance ?? 0)
            return .init(startTick: measure.startTick, endTick: measure.endTick,
                minimumWidth: print.width.map { min(4096, $0) }, leadingDistance: distance)
        }
    }

    private func measureAttributeChanges(
        _ changes: [ScoreNotationProjection.AttributeChange],
        barlineExtents: [Int: Double], measureStartTicks: Set<Int>, staffLayout: ScoreStaffLayout
    ) -> [MeasuredAttributeChange] {
        changes.compactMap { change in
            let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: change.staff, atTick: change.tick))
            let boundaryExtent = measureStartTicks.contains(change.tick) ? barlineExtents[change.tick] : nil
            let (clefPlacements, origin) = measureInlineClefs(change, boundaryExtent: boundaryExtent, dimensions: dimensions)
            let key = measureAttributeKey(change, origin: origin, barlineExtent: barlineExtents[change.tick], dimensions: dimensions)
            let automaticX = max(origin + key.advance, key.inlineMaxX.map { $0 + 0.4 } ?? origin)
            let placed = measureAttributeMeter(change.meter, automaticX: automaticX, dimensions: dimensions)
            let clefsBeforeBarline = measurePrecedingClefs(change, boundaryExtent: boundaryExtent, key: key, dimensions: dimensions)
            let hasInline = !clefPlacements.isEmpty || !key.inline.isEmpty || placed != nil
            guard hasInline || !clefsBeforeBarline.isEmpty || key.beforeBarline != nil else { return nil }
            let precedingWidth = max(origin + 1, (key.inlineMaxX ?? origin) + 1)
            let meterExtent = placed.map { max(0, $0.bounds.maxX - automaticX) } ?? 0
            return .init(source: change, clefPlacements: clefPlacements, clefsBeforeBarline: clefsBeforeBarline,
                meterInk: placed, keyLayout: key, hasInline: hasInline,
                leftExtent: max(1.1, -(placed?.bounds.minX ?? 0) + 0.1,
                    -(clefPlacements.map(\.minX).min() ?? 0) + 0.1,
                    -(key.inlineMinX ?? 0) + 0.1),
                rightExtent: max(1.1, precedingWidth + meterExtent + 0.8,
                    (clefPlacements.map(\.maxX).max() ?? 0) + 0.1, (placed?.bounds.maxX ?? 0) + 0.1),
                meterOrigin: automaticX)
        }
    }

    private func measureGroupMeters(_ measured: inout [MeasuredAttributeChange], input: Input,
                                    staffExtents: [(tick: Int, staffNumber: Int, step: Int)],
                                    contentExtents: [(tick: Int, staffNumber: Int, step: Int)]) {
        let staffLayout = input.projection.staffLayout
        guard staffLayout.groupSpans.contains(where: \.hasGroupTime) else { return }
        let states = GrandStaffStaffGeometry.allStates(staffLayout, range: nil)
        let bounds = GrandStaffNotationViewportLayoutService.StaffStepBounds.resolve(
            staffLayout: staffLayout, extents: staffExtents)
        var distances = input.projection.printLayout.system.staffDistances
        for measure in input.projection.printLayout.measures.values {
            distances.merge(measure.system.staffDistances, uniquingKeysWith: max)
        }
        let gaps = GrandStaffStaffGeometry.gaps(states: states, ranges: bounds.ranges,
            contentStaffNumbers: Set(contentExtents.map(\.staffNumber)), writtenStaffDistances: distances)
        let byTick = Dictionary(grouping: measured.indices, by: { measured[$0].source.tick })
        for (tick, indices) in byTick {
            let frame = GrandStaffStaffGeometry.Frame(state: .init(staffLayout, at: tick), origin: 0,
                gap: GrandStaffStaffGeometry.minimumGap, unit: 1, gaps: gaps.mapValues { CGFloat($0) })
            let declarations = indices.compactMap { index -> GrandStaffGroupMeterInk.Declaration? in
                let value = measured[index]
                guard let meter = value.source.meter, value.meterInk != nil else { return nil }
                return .init(id: value.source.id, staff: value.source.staff, meter: meter, automaticX: value.meterOrigin)
            }
            let groupMeters = GrandStaffGroupMeterInk.make(declarations, frame: frame, metrics: metrics)
            let consumed = Set(groupMeters.flatMap(\.sourceIDs))
            for index in indices where consumed.contains(measured[index].source.id) {
                measured[index].meterInk = nil
                measured[index].hasInline = !measured[index].clefPlacements.isEmpty || !measured[index].keyLayout.inline.isEmpty
            }
            for value in groupMeters {
                guard let first = value.sourceIDs.first,
                      let index = indices.first(where: { measured[$0].source.id == first }),
                      let placement = value.placed(in: frame, metrics: metrics) else { continue }
                measured[index].groupMeters.append(value)
                measured[index].hasInline = true
                measured[index].leftExtent = max(measured[index].leftExtent, -placement.ink.bounds.minX + 0.1)
                measured[index].rightExtent = max(measured[index].rightExtent, placement.ink.bounds.maxX + 0.8)
            }
        }
    }

    private func isBeforeBarline(_ clef: ScoreClef, editorial: ScoreEditorial?, boundaryExtent: Double?) -> Bool {
        editorial?.isReference != true && boundaryExtent != nil && !clef.isAfterBarline
    }

    private func measureInlineClefs(
        _ change: ScoreNotationProjection.AttributeChange, boundaryExtent: Double?,
        dimensions: GrandStaffStaffGeometry.Dimensions
    ) -> (placements: [GrandStaffClefInk.Placement], origin: Double) {
        let primary = change.clef.flatMap {
            isBeforeBarline($0, editorial: change.editorial, boundaryExtent: boundaryExtent) ? nil : GrandStaffClefInk.Placement($0, x: -1, dimensions: dimensions, metrics: metrics)
        }
        var clefPlacements = [primary].compactMap { $0 }
        var origin = max(GrandStaffMeterInk.inlineStart(clef: primary?.source.signToken), primary?.nextX ?? -1)
        for auxiliary in change.additionalClefs where !isBeforeBarline(auxiliary, editorial: change.editorial, boundaryExtent: boundaryExtent) {
            guard let placement = GrandStaffClefInk.Placement(auxiliary, x: origin, dimensions: dimensions, metrics: metrics) else { continue }
            clefPlacements.append(placement)
            origin = max(origin, placement.nextX)
        }
        return (clefPlacements, origin)
    }

    private func measureAttributeKey(
        _ change: ScoreNotationProjection.AttributeChange, origin: Double, barlineExtent: Double?,
        dimensions: GrandStaffStaffGeometry.Dimensions
    ) -> GrandStaffKeyLayout {
        let effectiveClef = change.clef ?? change.precedingClef
        let clef = GrandStaffClefPlacement(signToken: effectiveClef?.signToken,
            line: effectiveClef?.line, staffNumber: change.staff, octaveChange: effectiveClef?.octaveChange, lineCount: dimensions.lineCount)
        let precedingClef = GrandStaffClefPlacement(signToken: change.precedingClef?.signToken,
            line: change.precedingClef?.line, staffNumber: change.staff, octaveChange: change.precedingClef?.octaveChange, lineCount: dimensions.lineCount)
        let key = GrandStaffKeyLayout.make(signature: change.keySignature,
            previous: change.previousKeySignature, cancellation: change.keyCancellation,
            clef: clef, precedingClef: precedingClef, origin: origin, barlineExtent: barlineExtent, dimensions: dimensions, metrics: metrics)
        return key
    }

    private func measureAttributeMeter(
        _ meter: ScoreMeter?, automaticX: Double, dimensions: GrandStaffStaffGeometry.Dimensions
    ) -> GrandStaffMeterInk.Placement? {
        let ink = meter.flatMap { GrandStaffMeterInk.make($0, metrics: metrics) }
        let placed = ink.flatMap {
            $0.placed(meter?.style ?? .init(), automaticX: automaticX,
                scale: GrandStaffMeterInk.inlineScale, dimensions: dimensions)
        }
        return placed
    }

    private func measurePrecedingClefs(
        _ change: ScoreNotationProjection.AttributeChange, boundaryExtent: Double?, key: GrandStaffKeyLayout,
        dimensions: GrandStaffStaffGeometry.Dimensions
    ) -> [GrandStaffClefInk.Placement] {
        var clefsBeforeBarline: [GrandStaffClefInk.Placement] = []
        if let extent = boundaryExtent {
            // Reserve the earlier side of the boundary independently of the
            // following attribute column, including explicit key cancellation.
            var right = min(-extent - 0.3, key.beforeBarline.map { $0.horizontalBounds(scale: 0.82).lowerBound - 0.3 } ?? .infinity)
            let written = [change.clef].compactMap { $0 } + change.additionalClefs
            for clef in written.reversed() where isBeforeBarline(clef, editorial: change.editorial, boundaryExtent: boundaryExtent) {
                guard let run = GrandStaffClefInk.Placement(clef, x: right, beforeBarline: true, dimensions: dimensions, metrics: metrics) else { continue }
                clefsBeforeBarline.append(run)
                right = min(right, run.minX) - 0.2
            }
            clefsBeforeBarline.reverse()
        }
        return clefsBeforeBarline
    }

    /// A hidden rhythmic object may reserve width without producing any ink
    /// or taking part in a visible chord's stem and collision geometry.
    private func invisibleSpacingColumns(
        occurrences: [LayoutOccurrence], items: [GrandStaffNotationItem], rests: [GrandStaffNotationRest],
        staffLayout: ScoreStaffLayout
    ) -> [GrandStaffHorizontalSpacingService.RhythmicColumn] {
        let visibleIDs = Set(items.map(\.id)).union(rests.map(\.id))
        return occurrences.compactMap { occurrence in
            let source = occurrence.source
            let definition = staffLayout.pianoDefinition(staffNumber: occurrence.staffNumber, atTick: occurrence.tick)
            let reserve = definition.printsStaff
                ? !source.isPrintObjectVisible && source.appearance.reservesInvisibleSpacing
                : definition.occupiesSpace
            guard reserve,
                  !visibleIDs.contains(occurrence.occurrenceID),
                  let type = source.isMeasureRest ? ScoreNoteType.whole : source.writtenRhythm?.resolvedNoteType
            else { return nil }
            let dimensions = GrandStaffStaffGeometry.Dimensions(definition)
            guard dimensions.hasInkCoordinates else { return nil }
            let size = source.appearance.effectiveSize(isGrace: source.isGrace, isCue: source.isCue)
            let typography = GrandStaffNoteMusicSize(source.appearance, metrics: metrics)
            let scale = (source.isRest ? typography.bodyScale(size: size, metrics: metrics)
                : typography.headScale(size: size, metrics: metrics)) * dimensions.inkScale
            let token = source.isRest ? type.grandStaffRestGlyphToken : type.grandStaffNoteheadGlyphToken
            let bounds = metrics.bounds(for: token) ?? metrics.noteheadViewportBounds
            return .init(tick: occurrence.tick, durationTicks: source.writtenDurationTicks,
                         leftExtent: max(0, -bounds.minX * scale), rightExtent: max(0, bounds.maxX * scale))
        }
    }

    private func rhythmicColumns(
        items: [GrandStaffNotationItem],
        chords: [GrandStaffNotationChord],
        rests: [GrandStaffNotationRest],
        ledgerLines: [GrandStaffNotationLedgerLine],
        marks: [GrandStaffNotationMark],
        staffLayout: ScoreStaffLayout
    ) -> [GrandStaffHorizontalSpacingService.RhythmicColumn] {
        var columns: [GrandStaffHorizontalSpacingService.RhythmicColumn] = []
        func scale(_ staff: Int, _ tick: Int) -> Double {
            let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: staff, atTick: tick))
            return dimensions.hasInkCoordinates ? dimensions.inkScale : 0
        }
        let doubleTremoloChordIDs = Set(chords.filter { $0.doubleTremoloStrokes > 0 }.map(\.id))
        let styledTremoloExtents = Dictionary(uniqueKeysWithValues: chords.compactMap { chord -> (String, Double)? in
            let scale = chord.glyphScale(metrics: metrics)
            let single = chord.singleTremolos.contains(where: { $0.editorial != GrandStaffEditorialStyle() })
                ? GrandStaffSingleTremoloEngraving(signs: chord.singleTremolos, metrics: metrics).horizontalExtent * scale : 0
            let style = chord.doubleTremoloEditorial
            let height = GrandStaffDoubleTremoloLayout.stackHeight(strokes: chord.doubleTremoloStrokes, metrics: metrics)
                * scale * style.scale
            let leading = style.endpointEnclosure(height: height, side: .left, metrics: metrics)
            let trailing = style.endpointEnclosure(height: height, side: .right, metrics: metrics)
            let double = max(leading.isEmpty ? 0 : -Double(leading.boundingRect.minX),
                             trailing.isEmpty ? 0 : Double(trailing.boundingRect.maxX))
            let margin = max(single, double > 0 ? 0.75 * scale + double : 0)
            return margin > 0 ? (chord.id, margin) : nil
        })
        let stemBoundsByChordID = Dictionary(uniqueKeysWithValues: chords.compactMap { chord in
            chord.writtenStemHorizontalBounds(metrics: metrics).map { (chord.id, $0) }
        })
        for item in items {
            let extents = item.horizontalInkExtents(metrics: metrics)
            let tremoloMargin = max(styledTremoloExtents[item.chordID ?? ""] ?? 0,
                doubleTremoloChordIDs.contains(item.chordID ?? "") ? 0.75 * item.glyphScale(metrics: metrics) : 0)
            columns.append(.init(
                tick: item.tick,
                durationTicks: item.durationTicks,
                leftExtent: (max(extents.left, -(item.chordID.flatMap { stemBoundsByChordID[$0]?.lowerBound } ?? 0)) + tremoloMargin) * scale(item.staffNumber, item.tick),
                rightExtent: (max(extents.right, item.chordID.flatMap { stemBoundsByChordID[$0]?.upperBound } ?? 0) + tremoloMargin) * scale(item.staffNumber, item.tick)
            ))
        }
        for chord in chords {
            guard let token = chord.graceSlashGlyphToken, let bounds = metrics.bounds(for: token) else { continue }
            let scale = chord.glyphScale(metrics: metrics)
            let stemX = chord.stem.xOffset * metrics.noteheadColumnWidth * scale
            columns.append(.init(
                tick: chord.tick,
                durationTicks: 0,
                leftExtent: max(0, -(stemX + bounds.minX * scale)),
                rightExtent: max(0, stemX + bounds.maxX * scale)
            ))
        }
        for rest in rests {
            let bounds = metrics.bounds(for: rest.anchorGlyphToken) ?? metrics.noteheadViewportBounds
            let glyphScale = rest.glyphScale(metrics: metrics)
            let dottedRight = bounds.maxX * glyphScale + metrics.dotNoteheadGap
                + Double(rest.dotCount) * metrics.dotSpacing
            let extents = rest.horizontalInkExtents(metrics: metrics)
            columns.append(.init(
                tick: rest.tick,
                durationTicks: rest.durationTicks,
                leftExtent: extents.left * scale(rest.staffNumber, rest.tick),
                rightExtent: max(extents.right, dottedRight) * scale(rest.staffNumber, rest.tick)
            ))
        }
        for ledgerLine in ledgerLines {
            columns.append(.init(
                tick: ledgerLine.tick,
                durationTicks: items.first { $0.tick == ledgerLine.tick }?.durationTicks ?? ScoreTimebase.ticksPerQuarter,
                leftExtent: max(0, -ledgerLine.minXOffsetStaffSpaces) * scale(ledgerLine.staffNumber, ledgerLine.tick),
                rightExtent: max(0, ledgerLine.maxXOffsetStaffSpaces) * scale(ledgerLine.staffNumber, ledgerLine.tick)
            ))
        }
        for mark in marks where isBarlineMark(mark.kind) == false {
            if mark.pointInk?.source.owner.isBarline == true { continue }
            if mark.pointInk?.source.horizontalOrigin == .measureBoundary,
               mark.writtenPosition?.defaultX != nil { continue }
            let ownerDuration = if mark.ornamentInk?.timing == .delayed && mark.writtenPosition?.defaultX == nil {
                items.first { $0.id == mark.attachedItemID }?.durationTicks
                    ?? rests.first { $0.id == mark.attachedRestID }?.durationTicks
            } else { nil as Int? }
            let duration = items.first { $0.tick == mark.tick }?.durationTicks
                ?? ownerDuration.map { max(1, $0 - $0 / 2) }
                ?? ScoreTimebase.ticksPerQuarter
            let extents = markHorizontalExtents(mark, metrics: metrics)
            columns.append(.init(
                tick: mark.tick,
                durationTicks: duration,
                leftExtent: extents.left,
                rightExtent: extents.right
            ))
        }
        return columns
    }

    private func markHorizontalExtents(
        _ mark: GrandStaffNotationMark,
        metrics: GrandStaffEngravingMetrics
    ) -> (left: Double, right: Double) {
        if mark.hasWrittenPointGeometry(metrics: metrics), let bounds = mark.pointInkBounds(metrics: metrics) {
            let offset = mark.writtenXOffset ?? mark.rightOffsetStaffSpaces ?? 0
            return (max(0, -(bounds.minX + offset)) + 0.15, max(0, bounds.maxX + offset) + 0.15)
        }
        if let bounds = mark.measuredInkBounds {
            return (max(0, -bounds.minX) + 0.15, max(0, bounds.maxX) + 0.15)
        }
        if let bounds = mark.verticalMarkHorizontalBounds {
            if mark.nonArpeggiateInk != nil {
                return (left: max(0, -bounds.lowerBound + 0.05),
                        right: max(0, bounds.upperBound + 0.05))
            }
            return (left: max(0, -bounds.lowerBound) + 0.15,
                    right: max(0, bounds.upperBound) + 0.15)
        }
        if let token = mark.glyphToken, let bounds = metrics.bounds(for: token) {
            if let offset = mark.rightOffsetStaffSpaces {
                return (0, offset + bounds.maxX * metrics.ordinaryMarkScale + 0.15)
            }
            return switch mark.kind {
            case .pedalChange:
                (0.15, bounds.width * 0.75 + (metrics.bounds(for: .keyboardPedalPed)?.width ?? 4.1) * 0.75 + 1.75)
            case .pedalStart, .pedalStop: (0.15, bounds.width + 0.15)
            default: (bounds.width / 2 + 0.15, bounds.width / 2 + 0.15)
            }
        }
        let textWidth = max(0.8, Double(mark.text?.count ?? 0) * 0.55)
        return switch mark.kind {
        case .tempo, .text: (0.15, textWidth + 0.15)
        default: (textWidth / 2 + 0.15, textWidth / 2 + 0.15)
        }
    }

    private func copy(item: GrandStaffNotationItem, xPosition: Double, highlightedHands: Set<ScoreHand>) -> GrandStaffNotationItem {
        GrandStaffNotationItem(
            occurrenceID: item.occurrenceID,
            staffNumber: item.staffNumber,
            voice: item.voice,
            hand: item.hand,
            tick: item.tick,
            xPosition: xPosition,
            staffStep: item.staffStep,
            displayedAccidental: item.displayedAccidental,
            highlightedHands: highlightedHands,
            fingerings: item.fingerings,
            noteType: item.noteType,
            noteheadInk: item.noteheadInk,
            noteheadParenthesized: item.noteheadParenthesized,
            noteheadBracketed: item.noteheadBracketed,
            noteheadARGB: item.noteheadARGB,
            chordID: item.chordID,
            noteheadXOffset: item.noteheadXOffset,
            accidentalLayout: item.accidentalLayout,
            augmentationDots: item.augmentationDots,
            beamID: item.beamID,
            durationTicks: item.durationTicks,
            isGrace: item.isGrace,
            noteSize: item.noteSize,
            musicSize: item.musicSize,
            articulations: item.articulations,
            dotCount: item.dotCount
        )
    }

    private func copy(mark: GrandStaffNotationMark, xPosition: Double,
                      pointInk: GrandStaffPointInk? = nil) -> GrandStaffNotationMark {
        GrandStaffNotationMark(
            id: mark.id,
            tick: mark.tick,
            xPosition: xPosition,
            staffNumber: mark.staffNumber,
            voice: mark.voice,
            kind: mark.kind,
            text: mark.text,
            placement: mark.placement,
            collisionLevel: mark.collisionLevel,
            minimumStaffStep: mark.minimumStaffStep,
            maximumStaffStep: mark.maximumStaffStep,
            minimumStaffNumber: mark.minimumStaffNumber,
            maximumStaffNumber: mark.maximumStaffNumber,
            fermataAppearance: mark.fermataAppearance,
            attachedRestID: mark.attachedRestID,
            articulationAppearance: mark.articulationAppearance,
            rightOffsetStaffSpaces: mark.rightOffsetStaffSpaces,
            attachedItemID: mark.attachedItemID,
            pointReferenceLeft: mark.pointReferenceLeft, arpeggioInk: mark.arpeggioInk,
            nonArpeggiateInk: mark.nonArpeggiateInk, pointInk: pointInk ?? mark.pointInk, dimensions: mark.dimensions
        )
    }

    private func beamChords(occurrences: [LayoutOccurrence], association: ScoreBeamOccurrences) -> [String: BeamChord] {
        var result: [String: BeamChord] = [:]
        for occurrence in occurrences where !occurrence.source.beams.isEmpty {
            let chordID = occurrence.chordOccurrenceID
            let id = "chord-\(chordID.description)"
            for fact in occurrence.source.beams {
                guard let group = association[chordID, fact.groupID] else { continue }
                let membership = BeamMembership(id: group.description,
                    level: max(1, fact.level ?? 1), value: fact.value,
                    fan: (fact.value == .begin || fact.value == .continue)
                        ? fact.fan : nil)
                if let argb = fact.color,
                   result[id]?.colorsByGroupID[group.description] == nil {
                    result[id, default: BeamChord(id: id, tick: occurrence.tick, memberships: [])]
                        .colorsByGroupID[group.description] = argb
                }
                if result[id]?.memberships.contains(membership) == true { continue }
                result[id, default: BeamChord(id: id, tick: occurrence.tick, memberships: [])]
                    .memberships.append(membership)
            }
        }
        return result
    }

    private func preparedBeamFans(
        _ beams: [GrandStaffNotationBeam],
        beamChords: [String: BeamChord],
        spacing: GrandStaffHorizontalSpacingService.Layout
    ) -> [GrandStaffNotationBeam] {
        guard beamChords.values.contains(where: { $0.memberships.contains { $0.fan != nil } })
        else { return beams }
        var groups: [String: [BeamChord]] = [:]
        for chord in beamChords.values {
            for groupID in Set(chord.memberships.filter { $0.level == 1 }.map(\.id)) {
                groups[groupID, default: []].append(chord)
            }
        }
        return beams.map { beam in
            // Include hidden members before resolving the profile; draw only visible stems.
            guard beam.segments.contains(where: { $0.level > 1 }) else { return beam }
            let group = (groups[beam.id] ?? []).sorted {
                $0.tick == $1.tick ? $0.id < $1.id : $0.tick < $1.tick
            }
            var changes: [Int: ScoreBeamFan] = [:]
            for (index, chord) in group.enumerated() {
                let distinct = Set(chord.memberships.compactMap(\.fan))
                if distinct.count == 1 { changes[index] = distinct.first }
            }
            guard !changes.isEmpty else { return beam }
            let positions = group.map { spacing.rhythmicPositionsByTick[$0.tick] ?? spacing.position(at: Double($0.tick)) }
            let factors = GrandStaffBeamFanProfile.spacingFactors(positions: positions, changes: changes)
            guard !factors.isEmpty else { return beam }
            var result = beam
            let visible = Set(beam.chordIDs)
            result.fanSpacingByChordID = Dictionary(uniqueKeysWithValues:
                zip(group.map(\.id), factors).filter { visible.contains($0.0) })
            return result
        }
    }

    private func clippedBeams(
        _ beams: [GrandStaffNotationBeam],
        visibleChordIDs: Set<String>
    ) -> [GrandStaffNotationBeam] {
        beams.compactMap { beam in
            let indexByChordID = Dictionary(uniqueKeysWithValues: beam.chordIDs.enumerated().map { ($0.element, $0.offset) })
            let segments = beam.segments.compactMap { segment -> GrandStaffNotationBeamSegment? in
                if let hookDirection = segment.hookDirection {
                    guard visibleChordIDs.contains(segment.startChordID) else { return nil }
                    return .init(
                        level: segment.level,
                        startChordID: segment.startChordID,
                        endChordID: segment.endChordID,
                        hookDirection: hookDirection,
                        argb: segment.argb
                    )
                }
                guard let startIndex = indexByChordID[segment.startChordID],
                      let endIndex = indexByChordID[segment.endChordID]
                else { return nil }
                let visible = beam.chordIDs[min(startIndex, endIndex) ... max(startIndex, endIndex)]
                    .filter { visibleChordIDs.contains($0) }
                guard let first = visible.first, let last = visible.last, first != last else { return nil }
                return .init(
                    level: segment.level,
                    startChordID: first,
                    endChordID: last,
                    hookDirection: nil,
                    argb: segment.argb
                )
            }
            guard segments.isEmpty == false else { return nil }
            let chordIDs = beam.chordIDs.filter { visibleChordIDs.contains($0) }
            return GrandStaffNotationBeam(id: beam.id, chordIDs: chordIDs, segments: segments,
                fanSpacingByChordID: beam.fanSpacingByChordID)
        }
    }

    private func resolvedStaffNumber(_ staff: Int?) -> Int {
        guard let staff else { return 1 }
        return staff
    }

    private func buildChordsAndBeams(
        items: [GrandStaffNotationItem],
        textRunsByOccurrenceID: [String: [ScoreNoteheadTextRun]],
        notationFactsByOccurrenceID: [String: NotationFacts],
        beamChords: [String: BeamChord],
        measureSpans: [ScoreMeasureSpan],
        restBreaks: [RestBreak],
        staffLayout: ScoreStaffLayout
    ) -> (
        items: [GrandStaffNotationItem],
        chords: [GrandStaffNotationChord],
        beams: [GrandStaffNotationBeam],
        ledgerLines: [GrandStaffNotationLedgerLine]
    ) {
        guard items.isEmpty == false else { return (items, [], [], []) }

        let grouped = Dictionary(
            grouping: items,
            by: { item in
                ChordKey(performedSourceID: notationFactsByOccurrenceID[item.occurrenceID]?.chordID ?? item.occurrenceID)
            }
        )
        let sortedKeys = grouped.keys.sorted { lhs, rhs in
            let lhsTick = grouped[lhs]?.map(\.tick).min() ?? 0
            let rhsTick = grouped[rhs]?.map(\.tick).min() ?? 0
            if lhsTick != rhsTick { return lhsTick < rhsTick }
            return lhs.performedSourceID < rhs.performedSourceID
        }

        let candidates = sortedKeys.compactMap { key -> ChordCandidate? in
            guard let chordItems = grouped[key] else { return nil }
            let bodyItems = chordItems.filter { notationFactsByOccurrenceID[$0.id]?.isBodyVisible != false }
            let componentItems = chordItems.filter { notationFactsByOccurrenceID[$0.id]?.isBodyVisible == false }
            guard let noteType = resolvedChordNoteType(items: bodyItems.isEmpty ? componentItems : bodyItems)
            else { return nil }
            return ChordCandidate(
                id: "chord-\(key.performedSourceID)",
                tick: chordItems.map(\.tick).min() ?? 0,
                xPosition: chordItems.map(\.xPosition).reduce(0.0, +) / Double(chordItems.count),
                bodyItems: GrandStaffClusterLayout.resolving(bodyItems, textRunsByOccurrenceID: textRunsByOccurrenceID, metrics: metrics),
                componentItems: componentItems,
                noteType: noteType
            )
        }
        let chordGeometry = chordLayoutService.makeLayout(chords: candidates.map { candidate in
            GrandStaffChordLayoutService.Chord(
                id: candidate.id,
                tick: candidate.tick,
                xPosition: candidate.xPosition,
                notes: candidate.items.map { item in
                    GrandStaffChordLayoutService.Note(
                        id: item.occurrenceID,
                        staffNumber: item.staffNumber,
                        staffStep: item.staffStep,
                        voice: item.voice,
                        sourceStem: notationFactsByOccurrenceID[item.occurrenceID]?.stem ?? .unspecified,
                        noteTypeHasStem: candidate.noteType.grandStaffHasStem,
                        noteheadInk: item.noteheadInk,
                        noteheadEnclosures: item.noteheadEnclosures,
                        accidentalBounds: item.displayedAccidental?.ink.bounds,
                        accidentalStyle: item.displayedAccidental?.style ?? .init(),
                        dotCount: item.dotCount,
                        dotAttributes: notationFactsByOccurrenceID[item.occurrenceID]?.dotStyles ?? [],
                        inheritedDotARGB: notationFactsByOccurrenceID[item.occurrenceID]?.noteARGB,
                        noteSize: item.noteSize,
                        musicSize: item.musicSize,
                        ledgerStaffSteps: notationFactsByOccurrenceID[item.occurrenceID]?.printsLedgerLines == false
                            ? [] : ledgerStaffSteps(for: item.staffStep, lineCount: staffLayout.pianoDefinition(
                                staffNumber: item.staffNumber, atTick: item.tick).lineCount),
                        isBodyVisible: notationFactsByOccurrenceID[item.occurrenceID]?.isBodyVisible != false,
                        dimensions: .init(staffLayout.pianoDefinition(staffNumber: item.staffNumber, atTick: item.tick))
                    )
                }
            )
        })
        let chordLayoutByID = Dictionary(uniqueKeysWithValues: chordGeometry.chords.map { ($0.chordID, $0) })
        var chords: [GrandStaffNotationChord] = []
        var updatedItemsByOccurrenceID: [String: GrandStaffNotationItem] = [:]
        updatedItemsByOccurrenceID.reserveCapacity(items.count)

        for candidate in candidates {
            guard let chordLayout = chordLayoutByID[candidate.id] else { continue }
            func writtenStem(direction: GrandStaffStemDirection) -> GrandStaffWrittenStem? {
                guard chordLayout.isStemVisible else { return nil }
                let sourceDirection: ScoreStem = direction == .up ? .up : .down
                let owners = candidate.bodyItems.sorted { $0.id < $1.id }
                func resolved(_ item: GrandStaffNotationItem, attributes: ScoreWrittenStyle,
                              inherited: UInt32?) -> GrandStaffWrittenStem? {
                    let scale = item.glyphScale(metrics: metrics)
                    let center = (chordLayout.noteheadXOffsets[item.id] ?? 0) * metrics.noteheadColumnWidth * scale
                    let left = center + (item.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds).minX * scale
                    return GrandStaffWrittenStem(attributes: attributes, staffNumber: item.staffNumber,
                                                 noteheadLeft: left, noteARGB: inherited)
                }
                // Explicit shaft geometry/color takes precedence over an inherited
                // color on a different chord member. Hidden members are excluded.
                let explicit = owners.lazy.compactMap { item -> GrandStaffWrittenStem? in
                    guard let facts = notationFactsByOccurrenceID[item.id],
                          facts.stem == sourceDirection || facts.stem == .double,
                          !facts.stemStyle.isEmpty else { return nil }
                    let attributes = facts.stem == .double
                        ? ScoreWrittenStyle(color: facts.stemStyle.color,
                            declaredFields: facts.stemStyle.declaredFields.intersection([.color])) : facts.stemStyle
                    guard GrandStaffWrittenPosition(attributes) != nil ||
                        attributes.color != nil else { return nil }
                    return resolved(item, attributes: attributes, inherited: facts.noteARGB)
                }.first
                return explicit ?? owners.lazy.compactMap { item in
                    guard let argb = notationFactsByOccurrenceID[item.id]?.noteARGB else { return nil as GrandStaffWrittenStem? }
                    return resolved(item, attributes: .init(), inherited: argb)
                }.first
            }
            var oppositeStem = chordLayout.oppositeStem
            if let direction = oppositeStem?.direction {
                oppositeStem?.written = writtenStem(direction: direction)
            }
            let stem = GrandStaffNotationStem(
                direction: chordLayout.direction,
                isVisible: chordLayout.isStemVisible,
                startItemID: chordLayout.stemStartItemID,
                endItemID: chordLayout.stemEndItemID,
                xOffset: chordLayout.stemXOffset,
                written: writtenStem(direction: chordLayout.direction)
            )
            if !candidate.bodyItems.isEmpty {
                chords.append(GrandStaffNotationChord(
                    id: candidate.id,
                    tick: candidate.tick,
                    xPosition: candidate.xPosition,
                    itemIDs: candidate.bodyItems.map(\.occurrenceID),
                    stem: stem,
                    noteType: candidate.noteType,
                    noteSize: chordLayout.noteSize,
                    musicSizeRatio: chordLayout.musicSizeRatio,
                    hasGraceSlash: candidate.bodyItems.allSatisfy(\.isGrace) && candidate.bodyItems.contains {
                        notationFactsByOccurrenceID[$0.occurrenceID]?.graceSlash == true
                    },
                    singleTremolos: GrandStaffSingleTremolo.merged(candidate.bodyItems.flatMap {
                        notationFactsByOccurrenceID[$0.occurrenceID]?.singleTremolos ?? []
                    }),
                    oppositeStem: oppositeStem
                ))
            }

            for item in candidate.items {
                let bodyVisible = notationFactsByOccurrenceID[item.occurrenceID]?.isBodyVisible != false
                updatedItemsByOccurrenceID[item.occurrenceID] = GrandStaffNotationItem(
                    occurrenceID: item.occurrenceID,
                    staffNumber: item.staffNumber,
                    voice: item.voice,
                    hand: item.hand,
                    tick: item.tick,
                    xPosition: item.xPosition,
                    staffStep: item.staffStep,
                    displayedAccidental: bodyVisible ? item.displayedAccidental : nil,
                    highlightedHands: item.highlightedHands,
                    fingerings: bodyVisible ? item.fingerings : [],
                    noteType: item.noteType,
                    noteheadInk: bodyVisible ? item.noteheadInk : nil,
                    noteheadParenthesized: bodyVisible && item.noteheadParenthesized,
                    noteheadBracketed: bodyVisible && item.noteheadBracketed,
                    noteheadARGB: bodyVisible ? item.noteheadARGB : nil,
                    chordID: bodyVisible ? candidate.id : nil,
                    noteheadXOffset: chordLayout.noteheadXOffsets[item.occurrenceID] ?? 0,
                    accidentalLayout: chordLayout.accidentalLayouts[item.occurrenceID],
                    augmentationDots: chordLayout.dotLayouts[item.occurrenceID] ?? [],
                    beamID: nil,
                    durationTicks: item.durationTicks,
                    isGrace: item.isGrace,
                    noteSize: item.noteSize,
                    musicSize: item.musicSize,
                    articulations: bodyVisible ? item.articulations : [],
                    dotCount: item.dotCount
                )
            }
        }

        let beamsBuild = buildBeams(
            chords: chords,
            itemsByOccurrenceID: updatedItemsByOccurrenceID,
            notationFactsByOccurrenceID: notationFactsByOccurrenceID,
            beamChords: beamChords,
            measureSpans: measureSpans,
            restBreaks: restBreaks
        )

        var beamIDByChordID: [String: String] = [:]
        for beamID in beamsBuild.beamChordIDsByBeamID.keys.sorted() {
            for chordID in beamsBuild.beamChordIDsByBeamID[beamID] ?? [] {
                beamIDByChordID[chordID] = beamID
            }
        }
        let normalizedItems = items.compactMap { original -> GrandStaffNotationItem? in
            guard let item = updatedItemsByOccurrenceID[original.occurrenceID] else { return nil }
            return GrandStaffNotationItem(
                occurrenceID: item.occurrenceID,
                staffNumber: item.staffNumber,
                voice: item.voice,
                hand: item.hand,
                tick: item.tick,
                xPosition: item.xPosition,
                staffStep: item.staffStep,
                displayedAccidental: item.displayedAccidental,
                highlightedHands: item.highlightedHands,
                fingerings: item.fingerings,
                noteType: item.noteType,
                noteheadInk: item.noteheadInk,
                noteheadParenthesized: item.noteheadParenthesized,
                noteheadBracketed: item.noteheadBracketed,
                noteheadARGB: item.noteheadARGB,
                chordID: item.chordID,
                noteheadXOffset: item.noteheadXOffset,
                accidentalLayout: item.accidentalLayout,
                augmentationDots: item.augmentationDots,
                beamID: item.chordID.flatMap { beamIDByChordID[$0] },
                durationTicks: item.durationTicks,
                isGrace: item.isGrace,
                noteSize: item.noteSize,
                musicSize: item.musicSize,
                articulations: item.articulations,
                    dotCount: item.dotCount
            )
        }

        let ledgerLines = chordGeometry.ledgerLines.map {
            GrandStaffNotationLedgerLine(
                id: $0.id,
                tick: $0.tick,
                xPosition: $0.xPosition,
                staffNumber: $0.staffNumber,
                staffStep: $0.staffStep,
                minXOffsetStaffSpaces: $0.minXOffsetStaffSpaces,
                maxXOffsetStaffSpaces: $0.maxXOffsetStaffSpaces
            )
        }
        return (normalizedItems, chords, beamsBuild.beams, ledgerLines)
    }

    private func resolvedChordNoteType(items: [GrandStaffNotationItem]) -> ScoreNoteType? {
        items.max(by: { $0.noteType.grandStaffBeamCount < $1.noteType.grandStaffBeamCount })?.noteType
    }

    private func buildBeams(
        chords: [GrandStaffNotationChord],
        itemsByOccurrenceID: [String: GrandStaffNotationItem],
        notationFactsByOccurrenceID: [String: NotationFacts],
        beamChords: [String: BeamChord],
        measureSpans: [ScoreMeasureSpan],
        restBreaks: [RestBreak]
    ) -> (beams: [GrandStaffNotationBeam], beamChordIDsByBeamID: [String: [String]]) {
        if chords.isEmpty { return ([], [:]) }

        let chordsByID = Dictionary(uniqueKeysWithValues: chords.map { ($0.id, $0) })
        let membershipsByChordID = beamChords.mapValues(\.memberships)
        // A connected beam has one ink color. Use the first valid declaration in
        // its full performed group, including hidden members, before clipping.
        var colorsByGroupID: [String: UInt32] = [:]
        let styledChords = beamChords.values.filter { !$0.colorsByGroupID.isEmpty }.sorted {
            $0.tick == $1.tick ? $0.id < $1.id : $0.tick < $1.tick
        }
        for chord in styledChords {
            for (groupID, argb) in chord.colorsByGroupID where colorsByGroupID[groupID] == nil {
                colorsByGroupID[groupID] = argb
            }
        }
        var explicitChordIDsByBeamID: [String: Set<String>] = [:]
        var chordsWithExplicitBeams: Set<String> = []
        for chord in chords {
            let memberships = membershipsByChordID[chord.id] ?? []
            guard memberships.isEmpty == false else { continue }
            chordsWithExplicitBeams.insert(chord.id)
            for membership in memberships where membership.level == 1 {
                explicitChordIDsByBeamID[membership.id, default: []].insert(chord.id)
            }
        }

        var beams: [GrandStaffNotationBeam] = []
        var beamChordIDsByBeamID: [String: [String]] = [:]
        for beamID in explicitChordIDsByBeamID.keys.sorted() {
            let chordIDs = sortedChordIDs(explicitChordIDsByBeamID[beamID] ?? [], chordsByID: chordsByID)
            let segments = explicitBeamSegments(
                chordIDs: chordIDs,
                membershipsByChordID: membershipsByChordID,
                chordsByID: chordsByID,
                colorsByGroupID: colorsByGroupID
            )
            guard segments.isEmpty == false else { continue }
            beamChordIDsByBeamID[beamID] = chordIDs
            beams.append(GrandStaffNotationBeam(
                id: beamID,
                chordIDs: chordIDs,
                segments: segments
            ))
        }

        var chordsByTrack: [String: [GrandStaffNotationChord]] = [:]
        for chord in chords {
            let track = chordTrackKey(chord: chord, itemsByOccurrenceID: itemsByOccurrenceID)
            chordsByTrack[track, default: []].append(chord)
        }

        for track in chordsByTrack.keys.sorted() {
            let trackChords = chordsByTrack[track] ?? []
            var currentGroup: [GrandStaffNotationChord] = []
            var currentCell: String?

            func flush() {
                guard currentGroup.count >= 2 else {
                    currentGroup.removeAll(keepingCapacity: true)
                    currentCell = nil
                    return
                }
                let beamID = "fallback-beam-\(track)-\(currentGroup[0].id)"
                let chordIDs = currentGroup.map(\.id)
                beamChordIDsByBeamID[beamID] = chordIDs
                beams.append(GrandStaffNotationBeam(
                    id: beamID,
                    chordIDs: chordIDs,
                    segments: fallbackBeamSegments(chords: currentGroup)
                ))
                currentGroup.removeAll(keepingCapacity: true)
                currentCell = nil
            }

            for chord in trackChords.sorted(by: { $0.tick == $1.tick ? $0.id < $1.id : $0.tick < $1.tick }) {
                guard chordsWithExplicitBeams.contains(chord.id) == false,
                      chord.stem.isVisible,
                      chord.noteType.grandStaffBeamCount > 0
                else {
                    flush()
                    continue
                }
                let cell = fallbackBeamCell(
                    chord: chord,
                    itemsByOccurrenceID: itemsByOccurrenceID,
                    notationFactsByOccurrenceID: notationFactsByOccurrenceID,
                    measureSpans: measureSpans
                )
                if currentCell != nil, currentCell != cell { flush() }
                if let previous = currentGroup.last,
                   let item = chord.itemIDs.compactMap({ itemsByOccurrenceID[$0] }).first,
                   restBreaks.contains(where: {
                       $0.staffNumber == item.staffNumber && $0.voice == item.voice &&
                           $0.tick > previous.tick && $0.tick <= chord.tick
                   })
                {
                    flush()
                }

                currentGroup.append(chord)
                currentCell = cell
            }
            flush()
        }

        return (beams.sorted { $0.id < $1.id }, beamChordIDsByBeamID)
    }

    private func sortedChordIDs(
        _ chordIDs: Set<String>,
        chordsByID: [String: GrandStaffNotationChord]
    ) -> [String] {
        chordIDs.sorted { lhs, rhs in
            let lhsTick = chordsByID[lhs]?.tick ?? 0
            let rhsTick = chordsByID[rhs]?.tick ?? 0
            return lhsTick == rhsTick ? lhs < rhs : lhsTick < rhsTick
        }
    }

    private func explicitBeamSegments(
        chordIDs: [String],
        membershipsByChordID: [String: [BeamMembership]],
        chordsByID: [String: GrandStaffNotationChord],
        colorsByGroupID: [String: UInt32]
    ) -> [GrandStaffNotationBeamSegment] {
        let chordIDSet = Set(chordIDs)
        let memberships = chordIDs.flatMap { chordID in
            (membershipsByChordID[chordID] ?? []).map { (chordID, $0) }
        }
        var segments: [GrandStaffNotationBeamSegment] = []

        for level in Set(memberships.map(\.1.level)).sorted() {
            let grouped = Dictionary(grouping: memberships.filter { $0.1.level == level }, by: { $0.1.id })
            for groupID in grouped.keys.sorted() {
                let entries = grouped[groupID] ?? []
                for (chordID, membership) in entries {
                    let hookDirection: GrandStaffNotationBeamSegment.HookDirection? = switch membership.value {
                    case .forwardHook: .forward
                    case .backwardHook: .backward
                    default: nil
                    }
                    if let hookDirection {
                        segments.append(.init(
                            level: level,
                            startChordID: chordID,
                            endChordID: chordID,
                            hookDirection: hookDirection,
                            argb: colorsByGroupID[groupID]
                        ))
                    }
                }
                let connectedIDs = Set(entries.compactMap { chordID, membership in
                    switch membership.value {
                    case .begin, .continue, .end: chordIDSet.contains(chordID) ? chordID : nil
                    default: nil
                    }
                })
                let sortedIDs = sortedChordIDs(connectedIDs, chordsByID: chordsByID)
                if let first = sortedIDs.first, let last = sortedIDs.last, first != last {
                    segments.append(.init(
                        level: level,
                        startChordID: first,
                        endChordID: last,
                        hookDirection: nil,
                        argb: colorsByGroupID[groupID]
                    ))
                }
            }
        }
        return segments.sorted {
            if $0.level != $1.level { return $0.level < $1.level }
            if $0.startChordID != $1.startChordID { return $0.startChordID < $1.startChordID }
            return $0.endChordID < $1.endChordID
        }
    }

    private func fallbackBeamSegments(chords: [GrandStaffNotationChord]) -> [GrandStaffNotationBeamSegment] {
        guard let first = chords.first, let last = chords.last, first.id != last.id else { return [] }
        var segments = [GrandStaffNotationBeamSegment(
            level: 1,
            startChordID: first.id,
            endChordID: last.id,
            hookDirection: nil
        )]
        let maximumLevel = chords.map(\.noteType.grandStaffBeamCount).max() ?? 1
        guard maximumLevel >= 2 else { return segments }

        for level in 2 ... maximumLevel {
            var run: [GrandStaffNotationChord] = []
            func flushRun() {
                guard let runFirst = run.first, let runLast = run.last else { return }
                if runFirst.id == runLast.id {
                    let index = chords.firstIndex { $0.id == runFirst.id } ?? 0
                    segments.append(.init(
                        level: level,
                        startChordID: runFirst.id,
                        endChordID: runFirst.id,
                        hookDirection: index < chords.count - 1 ? .forward : .backward
                    ))
                } else {
                    segments.append(.init(
                        level: level,
                        startChordID: runFirst.id,
                        endChordID: runLast.id,
                        hookDirection: nil
                    ))
                }
                run.removeAll(keepingCapacity: true)
            }
            for chord in chords {
                if chord.noteType.grandStaffBeamCount >= level {
                    run.append(chord)
                } else {
                    flushRun()
                }
            }
            flushRun()
        }
        return segments
    }

    private func fallbackBeamCell(
        chord: GrandStaffNotationChord,
        itemsByOccurrenceID: [String: GrandStaffNotationItem],
        notationFactsByOccurrenceID: [String: NotationFacts],
        measureSpans: [ScoreMeasureSpan]
    ) -> String {
        let meter = chord.itemIDs.compactMap { notationFactsByOccurrenceID[$0]?.meter }.first
        let groupDurations = fallbackBeamGroupDurations(meter: meter)
        let measureDuration = max(1, groupDurations.reduce(0, +))
        let measureStart = measureSpans.first { $0.startTick <= chord.tick && chord.tick < $0.endTick }?.startTick
            ?? (chord.tick / measureDuration) * measureDuration
        let localTick = max(0, chord.tick - measureStart)
        var boundary = 0
        var groupIndex = 0
        for (index, duration) in groupDurations.enumerated() {
            boundary += duration
            if localTick < boundary {
                groupIndex = index
                break
            }
            groupIndex = index + 1
        }
        return "\(chordTrackKey(chord: chord, itemsByOccurrenceID: itemsByOccurrenceID))-\(measureStart)-\(groupIndex)"
    }

    private func fallbackBeamGroupDurations(meter: ScoreMeter?) -> [Int] {
        let components = meter?.components ?? [.init(beatGroups: [4], beatType: 4)]
        let durations = components.flatMap { component -> [Int] in
            let unit = max(1, ScoreTimebase.ticksPerQuarter * 4 / max(1, component.beatType))
            if component.beatGroups.count > 1 {
                return component.beatGroups.map { max(1, $0) * unit }
            }
            let beats = max(1, component.beatGroups.first ?? 1)
            if component.beatType == 8, beats > 3, beats.isMultiple(of: 3) {
                return Array(repeating: 3 * unit, count: beats / 3)
            }
            return Array(repeating: unit, count: beats)
        }
        return durations.isEmpty ? [ScoreTimebase.ticksPerQuarter] : durations
    }

    private func chordTrackKey(
        chord: GrandStaffNotationChord,
        itemsByOccurrenceID: [String: GrandStaffNotationItem]
    ) -> String {
        let items = chord.itemIDs.compactMap { itemsByOccurrenceID[$0] }
        let staff = items.map(\.staffNumber).min() ?? 1
        let voice = items.map(\.voice).min() ?? 1
        return "\(staff)-\(voice)"
    }
}
