import Foundation

public struct ScoreNotationProjection: Equatable, Sendable {
    public struct Fallback: Equatable, Sendable {
        public enum Kind: String, Equatable, Hashable, Sendable {
            case pitch
            case unpitched
            case accidental
            case notehead
            case rest
            case noteSize
            case rhythm
            case beam
            case mark
        }

        public enum Reason: String, Equatable, Hashable, Sendable {
            case unsupportedPitchStep
            case microtonalAccidental
            case unsupportedAccidentalValue
            case unsupportedAccidentalToken
            case unsupportedNoteheadToken
            case invalidRestDisplayPosition
            case invalidUnpitchedDisplayPosition
            case unsupportedNoteSize
            case unresolvedNoteType
            case unsupportedBeamValue
            case unsupportedBeamFan
            case conflictingBeamFan
            case unsupportedTupletDisplay
            case unsupportedArticulation
            case unsupportedArpeggioDirection
            case invalidNonArpeggiateEndpoint
            case invalidDoubleTremoloEndpoint
            case invalidNoteLineEndpoint
            case invalidCurveEndpoint
            case unsupportedNoteLineAppearance
            case unsupportedPerformanceNotation
        }

        public enum PlaceholderPolicy: String, Equatable, Sendable {
            case omit
            case reserveRhythmicSpace
        }

        public let sourceID: ScoreSourceNoteID
        public let sourceNotationID: ScoreNotationSourceID?
        public let kind: Kind
        public let sourceKindToken: String?
        public let reason: Reason
        public let placeholderPolicy: PlaceholderPolicy

        public init(
            sourceID: ScoreSourceNoteID,
            sourceNotationID: ScoreNotationSourceID? = nil,
            kind: Kind,
            sourceKindToken: String? = nil,
            reason: Reason,
            placeholderPolicy: PlaceholderPolicy
        ) {
            self.sourceID = sourceID
            self.sourceNotationID = sourceNotationID
            self.kind = kind
            self.sourceKindToken = sourceKindToken
            self.reason = reason
            self.placeholderPolicy = placeholderPolicy
        }
    }

    public struct BeamGroupID: Equatable, Hashable, CustomStringConvertible, Sendable {
        public let partID: String
        public let voice: Int
        public let numberToken: String
        public let startSourceNoteID: ScoreSourceNoteID

        public var description: String {
            "\(partID):voice-\(voice):beam-\(numberToken):\(startSourceNoteID.description)"
        }

        public init(
            partID: String,
            voice: Int,
            numberToken: String,
            startSourceNoteID: ScoreSourceNoteID
        ) {
            self.partID = partID
            self.voice = voice
            self.numberToken = numberToken
            self.startSourceNoteID = startSourceNoteID
        }
    }

    public struct BeamFact: Equatable, Sendable {
        public let groupID: BeamGroupID
        public let sourceOrdinal: Int
        public let level: Int?
        public let value: ScoreBeamValue
        public let fan: ScoreBeamFan?
        public let color: UInt32?
        public let idToken: String?

        public init(
            groupID: BeamGroupID,
            sourceOrdinal: Int,
            level: Int?,
            value: ScoreBeamValue,
            fan: ScoreBeamFan? = nil,
            color: UInt32? = nil,
            idToken: String? = nil
        ) {
            self.groupID = groupID
            self.sourceOrdinal = sourceOrdinal
            self.level = level
            self.value = value
            self.fan = fan
            self.color = color
            self.idToken = idToken
        }
    }

    public struct TransposeFact: Equatable, Sendable {
        public enum Doubling: Equatable, Sendable { case up, down }

        public let diatonic: Int?
        public let chromatic: Double
        public let octaveChange: Int
        public let doubling: Doubling?

        public init(
            diatonic: Int?,
            chromatic: Double,
            octaveChange: Int,
            doubling: Doubling? = nil
        ) {
            self.diatonic = diatonic
            self.chromatic = chromatic
            self.octaveChange = octaveChange
            self.doubling = doubling
        }
    }

    public struct OctaveShiftFact: Equatable, Sendable {
        public let kind: ScoreOctaveShiftKind
        public let size: Int
        public let numberToken: String?

        public init(
            kind: ScoreOctaveShiftKind,
            size: Int,
            numberToken: String?
        ) {
            self.kind = kind
            self.size = size
            self.numberToken = numberToken
        }
    }

    public struct Mark: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case dynamic
            case tempo
            case text
            case rehearsal
            case harmony, figuredBass
            case symbol
            case pedalStart
            case pedalStop
            case pedalChange
            case pedalContinue
            case fermata
            case repeatForward
            case repeatBackward
            case endingStart
            case endingStop
            case endingDiscontinue
        }

        public let id: String
        public let tick: Int
        public let staff: Int?
        public let voice: Int?
        public let kind: Kind
        public let text: String?
        public let placement: ScorePlacement?
        public let fermataAppearance: ScoreFermataAppearance?
        public let attachedNoteID: ScoreNoteOccurrenceID?
        public let writtenPoint: ScoreWrittenPointMark?
        public var sourceLocation: ScoreSourceLocation?

        public init(
            id: String,
            tick: Int,
            staff: Int?,
            voice: Int?,
            kind: Kind,
            text: String?,
            placement: ScorePlacement?,
            fermataAppearance: ScoreFermataAppearance? = nil,
            attachedNoteID: ScoreNoteOccurrenceID? = nil,
            writtenPoint: ScoreWrittenPointMark? = nil,
            sourceLocation: ScoreSourceLocation? = nil
        ) {
            self.id = id
            self.tick = tick
            self.staff = staff
            self.voice = voice
            self.kind = kind
            self.text = text
            self.placement = placement
            self.fermataAppearance = fermataAppearance
            self.attachedNoteID = attachedNoteID
            self.writtenPoint = writtenPoint
            self.sourceLocation = sourceLocation
        }
    }

    public struct AttributeChange: Equatable, Sendable {
        public let id: String
        public let tick: Int
        public let staff: Int
        public let clef: ScoreClef?
        public let additionalClefs: [ScoreClef]
        public let precedingClef: ScoreClef?
        public let keySignature: ScoreKeySignature?
        public let previousKeySignature: ScoreKeySignature?
        public let keyCancellation: ScoreKeyCancellation?
        public let meter: ScoreMeter?
        public let editorial: ScoreEditorial?
        public let sourceLocation: ScoreSourceLocation?
        public var meterText: String? { meter?.displayText }

        public init(
            id: String,
            tick: Int,
            staff: Int,
            clef: ScoreClef?,
            additionalClefs: [ScoreClef] = [],
            precedingClef: ScoreClef?,
            keySignature: ScoreKeySignature?,
            previousKeySignature: ScoreKeySignature?,
            keyCancellation: ScoreKeyCancellation? = nil,
            meter: ScoreMeter?,
            editorial: ScoreEditorial? = nil,
            sourceLocation: ScoreSourceLocation? = nil
        ) {
            self.editorial = editorial
            self.sourceLocation = sourceLocation
            self.id = id
            self.tick = tick
            self.staff = staff
            self.clef = clef
            self.additionalClefs = additionalClefs
            self.precedingClef = precedingClef
            self.keySignature = keySignature
            self.previousKeySignature = previousKeySignature
            self.keyCancellation = keyCancellation
            self.meter = meter
        }
    }

    public struct SourceNote: Equatable, Sendable {
        public let id: ScoreSourceNoteID
        public let chordID: ScoreSourceNoteID
        public let writtenOnTick: Int
        public let writtenDurationTicks: Int
        public let writtenPitch: ScoreWrittenPitch?
        public let unpitched: ScoreUnpitchedDisplay?
        public let writtenRhythm: ScoreWrittenRhythm?
        public let noteheadToken: String?
        public let appearance: ScoreNoteAppearance
        public let isRest: Bool
        public let isMeasureRest: Bool
        public let isPrintObjectVisible: Bool
        public let staff: Int
        public let voice: Int
        public let voiceToken: String?
        public let isGrace: Bool
        public let isCue: Bool
        public let graceSlash: Bool
        public let stem: ScoreStem
        public let beams: [BeamFact]
        public let articulations: Set<ScoreArticulation>
        public let tuplets: [ScoreTuplet]
        public let arpeggiates: [ScoreArpeggiate]
        public let performanceNotations: [ScorePerformanceNotation]
        public let fingerings: [ScoreWrittenFingering]
        public let keySignature: ScoreKeySignature?
        public let meter: ScoreMeter?
        public let clef: ScoreClef?
        public let transpose: TransposeFact?
        public let octaveShifts: [OctaveShiftFact]
        public let sourceLocation: ScoreSourceLocation?

        public var writtenArticulations: [ScoreArticulationAppearance] {
            let written = appearance.articulationAppearances.isEmpty
                ? articulations.sorted { $0.rawValue < $1.rawValue }.map(ScoreArticulationAppearance.init(articulation:))
                : appearance.articulationAppearances
            return written + performanceNotations.compactMap(\.writtenPauseAppearance)
        }

        public init(
            id: ScoreSourceNoteID,
            chordID: ScoreSourceNoteID,
            writtenOnTick: Int,
            writtenDurationTicks: Int,
            writtenPitch: ScoreWrittenPitch?,
            unpitched: ScoreUnpitchedDisplay? = nil,
            writtenRhythm: ScoreWrittenRhythm?,
            noteheadToken: String? = nil,
            appearance: ScoreNoteAppearance = .init(),
            isRest: Bool = false,
            isMeasureRest: Bool = false,
            isPrintObjectVisible: Bool = true,
            staff: Int = 1,
            voice: Int = 1,
            voiceToken: String? = nil,
            isGrace: Bool = false,
            isCue: Bool = false,
            graceSlash: Bool = false,
            stem: ScoreStem = .unspecified,
            beams: [BeamFact] = [],
            articulations: Set<ScoreArticulation> = [],
            tuplets: [ScoreTuplet] = [],
            arpeggiates: [ScoreArpeggiate] = [],
            performanceNotations: [ScorePerformanceNotation] = [],
            fingerings: [ScoreWrittenFingering] = [],
            keySignature: ScoreKeySignature? = nil,
            meter: ScoreMeter? = nil,
            clef: ScoreClef? = nil,
            transpose: TransposeFact? = nil,
            octaveShifts: [OctaveShiftFact] = [],
            sourceLocation: ScoreSourceLocation? = nil
        ) {
            self.id = id
            self.chordID = chordID
            self.writtenOnTick = writtenOnTick
            self.writtenDurationTicks = writtenDurationTicks
            self.writtenPitch = writtenPitch
            self.unpitched = unpitched
            self.writtenRhythm = writtenRhythm
            self.noteheadToken = noteheadToken
            self.appearance = appearance
            self.isRest = isRest
            self.isMeasureRest = isMeasureRest
            self.isPrintObjectVisible = isPrintObjectVisible
            self.staff = staff
            self.voice = voice
            self.voiceToken = voiceToken
            self.isGrace = isGrace
            self.isCue = isCue
            self.graceSlash = graceSlash
            self.stem = stem
            self.beams = beams
            self.articulations = articulations
            self.tuplets = tuplets
            self.arpeggiates = arpeggiates
            self.performanceNotations = performanceNotations
            self.fingerings = fingerings
            self.keySignature = keySignature
            self.meter = meter
            self.clef = clef
            self.transpose = transpose
            self.octaveShifts = octaveShifts
            self.sourceLocation = sourceLocation
        }
    }

    public struct PerformedOccurrence: Equatable, Sendable {
        public let id: ScoreNoteOccurrenceID
        public let sourceNoteID: ScoreSourceNoteID
        public let performanceEventIDs: [ScorePerformanceNoteEventID]
        public let writtenOnTick: Int
        public let handAssignment: ScoreHandAssignment
        public let sourceLocation: ScoreSourceLocation?

        public init(
            id: ScoreNoteOccurrenceID,
            sourceNoteID: ScoreSourceNoteID,
            performanceEventIDs: [ScorePerformanceNoteEventID],
            writtenOnTick: Int,
            handAssignment: ScoreHandAssignment,
            sourceLocation: ScoreSourceLocation? = nil
        ) {
            self.id = id
            self.sourceNoteID = sourceNoteID
            self.performanceEventIDs = performanceEventIDs
            self.writtenOnTick = writtenOnTick
            self.handAssignment = handAssignment
            self.sourceLocation = sourceLocation
        }
    }

    public struct Overlay: Equatable, Sendable {
        public let activeEventIDs: Set<ScorePerformanceNoteEventID>
        public let activeTickRange: Range<Int>?
        /// An actual written/performed measure selection, including zero-duration
        /// visits. Nil retains the public tick-range behavior for neutral models.
        public let activeMeasureOccurrences: Set<ScoreMeasureOccurrenceID>?

        public static var empty: Overlay {
            Overlay(activeEventIDs: [], activeTickRange: nil)
        }

        public init(activeEventIDs: Set<ScorePerformanceNoteEventID>, activeTickRange: Range<Int>?,
                    activeMeasureOccurrences: Set<ScoreMeasureOccurrenceID>? = nil) {
            self.activeEventIDs = activeEventIDs
            self.activeTickRange = activeTickRange
            self.activeMeasureOccurrences = activeMeasureOccurrences
        }

        public func contains(tick: Int, source: ScoreSourceLocation?) -> Bool {
            if let activeMeasureOccurrences {
                // Sourced selection cannot silently turn a missing owner into a
                // neighboring same-tick declaration. Neutral callers use ticks.
                return source.map { activeMeasureOccurrences.contains($0.measure) } ?? false
            }
            return activeTickRange?.contains(tick) ?? true
        }
    }

    public struct WedgeEndpoint: Equatable, Sendable {
        public let source: ScoreWedgeEvent
        public let staff: Int

        public let sourceLocation: ScoreSourceLocation?

        public init(source: ScoreWedgeEvent, staff: Int, sourceLocation: ScoreSourceLocation? = nil) {
            self.source = source
            self.staff = staff
            self.sourceLocation = sourceLocation
        }
    }

    /// Complete current measure facts for every selected Part, including Parts
    /// with no notes. Written ticks retain each Part's own source range; performed
    /// ranges come from its actual traversal. Empty preserves neutral tick-only input.
    public let measureSpans: [ScoreMeasureSpan]
    public var measureOccurrences: [ScoreMeasureOccurrenceID] { measureSpans.map(\.occurrenceID) }
    public let sourceNotes: [SourceNote]
    public let performedOccurrences: [PerformedOccurrence]
    public let marks: [Mark]
    public let wedgeEndpoints: [WedgeEndpoint]
    public let wedgePairing: ScoreWedgePairing
    public let directionLinePairing: ScoreDirectionLinePairing
    public let writtenBarlines: [ScoreWrittenBarline]
    public let endingPairing: ScoreEndingPairing
    public let measureStyleSpans: [ScoreMeasureStyleSpan]
    public let staffLayout: ScoreStaffLayout
    public let printLayout: ScorePrintLayout
    public let attributeChanges: [AttributeChange]
    public let fallbacks: [Fallback]
    public let nonArpeggiatePairing: ScoreNonArpeggiatePairing
    public let beamOccurrences: ScoreBeamOccurrences
    public let doubleTremoloPairing: ScoreDoubleTremoloPairing
    public let noteLinePairing: ScoreNoteLinePairing
    public let curvePairing: ScoreCurvePairing

    public static var empty: ScoreNotationProjection {
        ScoreNotationProjection(
            sourceNotes: [],
            performedOccurrences: [],
            marks: [],
            attributeChanges: [],
            fallbacks: []
        )
    }

    /// Associates an already mapped written score with actual performance-time facts.
    /// Source facts and diagnostics retain their original order and multiplicity.
    public init(
        written: ScoreNotationProjection,
        performedOccurrences: [PerformedOccurrence],
        marks: [Mark],
        wedgeEndpoints: [WedgeEndpoint],
        wedgePairing: ScoreWedgePairing,
        directionLinePairing: ScoreDirectionLinePairing,
        writtenBarlines: [ScoreWrittenBarline],
        endingPairing: ScoreEndingPairing,
        measureStyleSpans: [ScoreMeasureStyleSpan],
        staffLayout: ScoreStaffLayout,
        performedBarlineContinuations: [ScoreBarlineLineContinuation],
        attributeChanges: [AttributeChange],
        measureSpans: [ScoreMeasureSpan]
    ) {
        self.measureSpans = measureSpans
        sourceNotes = written.sourceNotes
        self.performedOccurrences = performedOccurrences
        self.marks = marks
        self.wedgeEndpoints = wedgeEndpoints
        self.wedgePairing = wedgePairing
        self.directionLinePairing = directionLinePairing
        self.writtenBarlines = writtenBarlines
        self.endingPairing = endingPairing
        self.measureStyleSpans = measureStyleSpans
        self.staffLayout = staffLayout
        printLayout = written.printLayout
        self.attributeChanges = attributeChanges
        fallbacks = written.fallbacks
        nonArpeggiatePairing = written.nonArpeggiatePairing
        beamOccurrences = ScoreBeamOccurrences(sourceNotes: sourceNotes,
            performedOccurrences: performedOccurrences)
        doubleTremoloPairing = ScoreDoubleTremoloPairing(
            sourceSpans: written.doubleTremoloPairing.spans,
            invalidEndpoints: written.doubleTremoloPairing.invalidEndpoints,
            sourceNotes: sourceNotes, performedOccurrences: performedOccurrences)
        curvePairing = ScoreCurvePairing(sourceSpans: written.curvePairing.spans,
            invalidEndpoints: written.curvePairing.invalidEndpoints,
            performedOccurrences: performedOccurrences)
        noteLinePairing = ScoreNoteLinePairing(sourceSpans: written.noteLinePairing.spans,
            invalidEndpoints: written.noteLinePairing.invalidEndpoints,
            unresolvedBarlineContinuations: written.noteLinePairing.unresolvedBarlineContinuations,
            performedOccurrences: performedOccurrences,
            performedBarlineContinuations: performedBarlineContinuations)
    }

    /// Without a performance mapping, each written note appears once with no active event.
    public init(
        sourceNotes: [SourceNote],
        performedOccurrences: [PerformedOccurrence]? = nil,
        marks: [Mark] = [],
        wedgeEndpoints: [WedgeEndpoint] = [],
        wedgePairing: ScoreWedgePairing = .init(),
        nonArpeggiatePairing: ScoreNonArpeggiatePairing = .init(),
        curveSpans: [ScoreCurvePairing.Span] = [],
        invalidCurveEndpoints: [ScoreCurvePairing.Endpoint] = [],
        doubleTremoloSpans: [ScoreDoubleTremoloPairing.Span] = [],
        invalidDoubleTremoloEndpoints: [ScoreDoubleTremoloPairing.Endpoint] = [],
        noteLineSpans: [ScoreNoteLinePairing.Span] = [],
        invalidNoteLineEndpoints: [ScoreNoteLinePairing.Endpoint] = [],
        unresolvedBarlineContinuations: [ScoreBarlineLineContinuation] = [],
        directionLinePairing: ScoreDirectionLinePairing = .init(),
        writtenBarlines: [ScoreWrittenBarline] = [],
        endingPairing: ScoreEndingPairing = .init(),
        measureStyleSpans: [ScoreMeasureStyleSpan] = [],
        staffLayout: ScoreStaffLayout = .init(),
        printLayout: ScorePrintLayout = .init(),
        performedBarlineContinuations: [ScoreBarlineLineContinuation]? = nil,
        attributeChanges: [AttributeChange] = [],
        fallbacks: [Fallback] = [],
        measureSpans: [ScoreMeasureSpan] = []
    ) {
        self.measureSpans = measureSpans
        self.sourceNotes = sourceNotes
        self.performedOccurrences = performedOccurrences ?? sourceNotes.map {
            PerformedOccurrence(
                id: .init(sourceID: $0.id, occurrenceIndex: 0),
                sourceNoteID: $0.id,
                performanceEventIDs: [],
                writtenOnTick: $0.writtenOnTick,
                handAssignment: .unknown,
                sourceLocation: $0.sourceLocation
            )
        }
        self.beamOccurrences = ScoreBeamOccurrences(sourceNotes: sourceNotes,
            performedOccurrences: self.performedOccurrences)
        self.marks = marks
        self.wedgeEndpoints = wedgeEndpoints
        self.wedgePairing = wedgePairing
        self.directionLinePairing = directionLinePairing
        self.writtenBarlines = writtenBarlines
        self.endingPairing = endingPairing
        self.measureStyleSpans = measureStyleSpans
        self.staffLayout = staffLayout
        self.printLayout = printLayout
        self.attributeChanges = attributeChanges
        let pairing = nonArpeggiatePairing
        self.nonArpeggiatePairing = pairing
        let tremolos = ScoreDoubleTremoloPairing(sourceSpans: doubleTremoloSpans,
            invalidEndpoints: invalidDoubleTremoloEndpoints, sourceNotes: sourceNotes,
            performedOccurrences: self.performedOccurrences)
        self.doubleTremoloPairing = tremolos
        let noteLines = ScoreNoteLinePairing(sourceSpans: noteLineSpans,
            invalidEndpoints: invalidNoteLineEndpoints, unresolvedBarlineContinuations: unresolvedBarlineContinuations,
            performedOccurrences: self.performedOccurrences,
            performedBarlineContinuations: performedBarlineContinuations
                ?? (noteLineSpans.flatMap(\.barlineContinuations) + unresolvedBarlineContinuations))
        self.noteLinePairing = noteLines
        let curves = ScoreCurvePairing(sourceSpans: curveSpans, invalidEndpoints: invalidCurveEndpoints,
            performedOccurrences: self.performedOccurrences)
        self.curvePairing = curves
        let unresolvedRhythms = sourceNotes.compactMap { note -> Fallback? in
            guard !note.isMeasureRest, note.writtenRhythm?.resolvedNoteType == nil else { return nil }
            return Fallback(sourceID: note.id, kind: .rhythm,
                            reason: .unresolvedNoteType, placeholderPolicy: .omit)
        }
        self.fallbacks = fallbacks + unresolvedRhythms + pairing.invalidEndpoints.map {
            Fallback(sourceID: $0.sourceID.sourceNoteID, sourceNotationID: $0.sourceID,
                     kind: .mark, sourceKindToken: "non-arpeggiate",
                     reason: .invalidNonArpeggiateEndpoint, placeholderPolicy: .omit)
        } + tremolos.invalidEndpoints.map {
            Fallback(sourceID: $0.sourceNoteID, sourceNotationID: $0.notation.sourceID,
                     kind: .mark, sourceKindToken: "tremolo",
                     reason: .invalidDoubleTremoloEndpoint, placeholderPolicy: .omit)
        } + curves.invalidEndpoints.map {
            Fallback(sourceID: $0.sourceNoteID, sourceNotationID: $0.sourceID,
                     kind: .mark, sourceKindToken: $0.kind.rawValue,
                     reason: .invalidCurveEndpoint, placeholderPolicy: .omit)
        } + noteLines.invalidEndpoints.map {
            Fallback(sourceID: $0.sourceNoteID, sourceNotationID: $0.notation.sourceID,
                     kind: .mark, sourceKindToken: $0.notation.diagnosticKindToken,
                     reason: .invalidNoteLineEndpoint, placeholderPolicy: .omit)
        } + noteLines.spans.flatMap { span in
            span.endpoints.compactMap { endpoint in
                guard !endpoint.notation.hasSupportedNoteLineAppearance else { return nil }
                return Fallback(sourceID: endpoint.sourceNoteID, sourceNotationID: endpoint.notation.sourceID,
                    kind: .mark, sourceKindToken: endpoint.notation.diagnosticKindToken,
                    reason: .unsupportedNoteLineAppearance, placeholderPolicy: .omit)
            }
        }
    }
}
