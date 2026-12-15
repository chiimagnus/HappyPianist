import Foundation

public struct MusicXMLScore: Equatable, Sendable {
    public var ticksPerQuarter: Int
    public var timeDeclarations: [MusicXMLTimeDeclaration]
    public var source: MusicXMLSource?
    public var scoreVersion: String?
    public var workTitle: String?
    public var movementTitle: String?
    public var composers: [String]
    public var partMetadata: [MusicXMLPartMetadata]
    public var partGroupDeclarations: [MusicXMLPartGroupDeclaration]
    public var partGroups: [MusicXMLPartGroup]
    public var notes: [MusicXMLNoteEvent]
    public var tempoEvents: [MusicXMLTempoEvent]
    public var soundDirectives: [MusicXMLSoundDirective]
    public var pedalEvents: [MusicXMLPedalEvent]
    public var dynamicEvents: [MusicXMLDynamicEvent]
    public var wedgeEvents: [MusicXMLWedgeEvent]
    public var fermataEvents: [MusicXMLFermataEvent]
    public var timeSignatureEvents: [MusicXMLTimeSignatureEvent]
    public var keySignatureEvents: [MusicXMLKeySignatureEvent]
    public var clefEvents: [MusicXMLClefEvent]
    public var transposeEvents: [MusicXMLTransposeEvent]
    public var octaveShiftEvents: [MusicXMLOctaveShiftEvent]
    public var wordsEvents: [MusicXMLWordsEvent]
    public var writtenDirections: [MusicXMLWrittenDirection]
    public var harmonicNotations: [MusicXMLHarmonicNotation]
    public var writtenBarlines: [MusicXMLWrittenBarline]
    public var writtenAttributes: [MusicXMLWrittenAttribute]
    public var layoutDefaults: MusicXMLLayoutDefaults
    public var measureLayouts: [MusicXMLMeasureID:MusicXMLMeasureLayout]
    public var partNames: [MusicXMLPartNames]
    public var sourceDefaults: MusicXMLWrittenElement?
    public var sourceMeasureAttributes: [MusicXMLMeasureID:MusicXMLOpaqueAttributes]
    public var measures: [MusicXMLMeasure]
    public var repeatDirectives: [MusicXMLRepeatDirective]
    public var endingDirectives: [MusicXMLEndingDirective]
    public var editorialRecords: [MusicXMLEditorialRecord]
    public var referenceAttributes: [MusicXMLReferenceAttributes]
    public var referenceWedgeEvents: [MusicXMLWedgeEvent]
    public var referenceFermataEvents: [MusicXMLFermataEvent]

    public init(
        ticksPerQuarter: Int,
        timeDeclarations: [MusicXMLTimeDeclaration] = [],
        source: MusicXMLSource? = nil,
        scoreVersion: String? = nil,
        workTitle: String? = nil,
        movementTitle: String? = nil,
        composers: [String] = [],
        partMetadata: [MusicXMLPartMetadata] = [],
        partGroupDeclarations: [MusicXMLPartGroupDeclaration] = [],
        partGroups: [MusicXMLPartGroup] = [],
        notes: [MusicXMLNoteEvent] = [],
        tempoEvents: [MusicXMLTempoEvent] = [],
        soundDirectives: [MusicXMLSoundDirective] = [],
        pedalEvents: [MusicXMLPedalEvent] = [],
        dynamicEvents: [MusicXMLDynamicEvent] = [],
        wedgeEvents: [MusicXMLWedgeEvent] = [],
        fermataEvents: [MusicXMLFermataEvent] = [],
        timeSignatureEvents: [MusicXMLTimeSignatureEvent] = [],
        keySignatureEvents: [MusicXMLKeySignatureEvent] = [],
        clefEvents: [MusicXMLClefEvent] = [],
        transposeEvents: [MusicXMLTransposeEvent] = [],
        octaveShiftEvents: [MusicXMLOctaveShiftEvent] = [],
        wordsEvents: [MusicXMLWordsEvent] = [],
        writtenDirections: [MusicXMLWrittenDirection] = [],
        harmonicNotations: [MusicXMLHarmonicNotation] = [],
        writtenBarlines: [MusicXMLWrittenBarline] = [],
        writtenAttributes: [MusicXMLWrittenAttribute] = [],
        layoutDefaults: MusicXMLLayoutDefaults = .init(),
        measureLayouts: [MusicXMLMeasureID:MusicXMLMeasureLayout] = [:],
        partNames: [MusicXMLPartNames] = [],
        sourceDefaults: MusicXMLWrittenElement? = nil,
        sourceMeasureAttributes: [MusicXMLMeasureID:MusicXMLOpaqueAttributes] = [:],
        measures: [MusicXMLMeasure] = [],
        repeatDirectives: [MusicXMLRepeatDirective] = [],
        endingDirectives: [MusicXMLEndingDirective] = [],
        editorialRecords: [MusicXMLEditorialRecord] = [],
        referenceAttributes: [MusicXMLReferenceAttributes] = [],
        referenceWedgeEvents: [MusicXMLWedgeEvent] = [],
        referenceFermataEvents: [MusicXMLFermataEvent] = []
    ) {
        self.ticksPerQuarter = ticksPerQuarter
        self.timeDeclarations = timeDeclarations
        self.source = source
        self.scoreVersion = scoreVersion
        self.workTitle = workTitle
        self.movementTitle = movementTitle
        self.composers = composers
        self.partMetadata = partMetadata
        self.partGroupDeclarations = partGroupDeclarations
        self.partGroups = partGroups
        self.notes = notes
        self.tempoEvents = tempoEvents
        self.soundDirectives = soundDirectives
        self.pedalEvents = pedalEvents
        self.dynamicEvents = dynamicEvents
        self.wedgeEvents = wedgeEvents
        self.fermataEvents = fermataEvents
        self.timeSignatureEvents = timeSignatureEvents
        self.keySignatureEvents = keySignatureEvents
        self.clefEvents = clefEvents
        self.transposeEvents = transposeEvents
        self.octaveShiftEvents = octaveShiftEvents
        self.wordsEvents = wordsEvents
        self.writtenDirections = writtenDirections
        self.harmonicNotations = harmonicNotations
        self.writtenBarlines = writtenBarlines
        self.writtenAttributes = writtenAttributes
        self.layoutDefaults = layoutDefaults
        self.measureLayouts = measureLayouts
        self.partNames = partNames
        self.sourceDefaults = sourceDefaults
        self.sourceMeasureAttributes = sourceMeasureAttributes
        self.measures = measures
        self.repeatDirectives = repeatDirectives
        self.endingDirectives = endingDirectives
        self.editorialRecords = editorialRecords
        self.referenceAttributes = referenceAttributes
        self.referenceWedgeEvents = referenceWedgeEvents
        self.referenceFermataEvents = referenceFermataEvents
    }
    public var writtenWedgeEvents: [MusicXMLWedgeEvent] { wedgeEvents + referenceWedgeEvents }
    public var writtenFermataEvents: [MusicXMLFermataEvent] { fermataEvents + referenceFermataEvents }
    public var prints: [MusicXMLPrintInstruction] {
        writtenAttributes.compactMap { if case let .print(value) = $0.content { return value }; return nil }
    }
    public var measureStyleDeclarations: [MusicXMLMeasureStyleDeclaration] {
        writtenAttributes.compactMap {
            guard case let .measureStyle(content) = $0.content else { return nil }
            return .init(sourceMeasureID: $0.sourceMeasureID, sourceOrdinal: $0.sourceOrdinal,
                offsetTicks: $0.offsetTicks, declaredStaffCount: $0.declaredStaffCount, content: content)
        }
    }
    public func resolvedPrintLayout(primaryPartID: String? = nil) -> MusicXMLPrintLayout {
        .resolve(defaults: layoutDefaults, partNames: partNames, measures: measures,
                 measureLayouts: measureLayouts, prints: prints, primaryPartID: primaryPartID)
    }
    public func resolvedMeasureStyles(performedMeasures: [MusicXMLMeasure]) -> [MusicXMLMeasureStyleSpan] {
        MusicXMLMeasureStyleSpan.resolve(sourceMeasures: measures, performedMeasures: performedMeasures,
            noteScopes: notes.map { .init(partID: $0.partID, staff: $0.staff, voice: $0.voice) },
            clefScopes: clefEvents.map(\.scope), declarations: measureStyleDeclarations)
    }
}

public enum MusicXMLDynamicEventSource: Equatable, Sendable {
    case directionDynamics
    case soundDynamicsAttribute
}

public struct MusicXMLDynamicEvent: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let value: MusicXMLDynamicValue
    public let scope: MusicXMLScope
    public let source: MusicXMLDynamicEventSource
    public let markToken: String?
    public let placementToken: String?

    public init(
        sourceID: MusicXMLDirectionID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        value: MusicXMLDynamicValue,
        scope: MusicXMLScope,
        source: MusicXMLDynamicEventSource,
        markToken: String? = nil,
        placementToken: String? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.value = value
        self.scope = scope
        self.source = source
        self.markToken = markToken
        self.placementToken = placementToken
    }
}

public enum MusicXMLFermataEventSource: Equatable, Sendable {
    case noteNotations
    case directionType
}

public struct MusicXMLFermataEvent: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let scope: MusicXMLScope
    public let source: MusicXMLFermataEventSource
    public let placementToken: String?
    public let sourceNoteID: MusicXMLNoteID?
    public let sourceElementOrdinal: Int
    public let appearance: MusicXMLFermataAppearance?
    public internal(set) var editorial: MusicXMLEditorial?

    /// Placement and local glyph orientation are separate written facts.
    public var resolvedPlacement: MusicXMLPlacement? {
        if let appearance, let orientation = appearance.orientation {
            if !appearance.hasExplicitOrientation, sourceNoteID == nil, MusicXMLLexical.xmlToken(placementToken) == "below" {
                return .below
            }
            return orientation == .upright ? .above : .below
        }
        return MusicXMLLexical.xmlToken(placementToken).flatMap(MusicXMLPlacement.init(rawValue:))
    }

    public init(
        sourceID: MusicXMLDirectionID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        scope: MusicXMLScope,
        source: MusicXMLFermataEventSource,
        placementToken: String? = nil,
        sourceNoteID: MusicXMLNoteID? = nil,
        sourceElementOrdinal: Int = 0,
        appearance: MusicXMLFermataAppearance? = nil,
        editorial: MusicXMLEditorial? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.scope = scope
        self.source = source
        self.placementToken = placementToken
        self.sourceNoteID = sourceNoteID
        self.sourceElementOrdinal = sourceElementOrdinal
        self.appearance = appearance
        self.editorial = editorial
    }
}

public struct MusicXMLWordsEvent: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let text: String
    public let scope: MusicXMLScope
    public let placementToken: String?

    public init(
        sourceID: MusicXMLDirectionID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        text: String,
        scope: MusicXMLScope,
        placementToken: String? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.text = text
        self.scope = scope
        self.placementToken = placementToken
    }
}

public enum MusicXMLTempoSource: Int, Equatable, Sendable { case metronome = 0, sound = 1 }

/// Original declarations contributing to one effective tempo. Traversal never retimes these source facts.
public struct MusicXMLTempoDeclaration: Equatable, Sendable {
    public let sourceID: MusicXMLDirectionID?
    public let source: MusicXMLTempoSource
    public let tick: Int
    public let quarterBPM: Double
    public let scope: MusicXMLScope
    public let placementToken: String?
    /// Ordered note values joined by ties in the written metronome beat.
    public let notationBeatUnits: [MusicXMLBeatUnit]
    public let notationPerMinute: Double?
    public init(sourceID: MusicXMLDirectionID? = nil, source: MusicXMLTempoSource,
                tick: Int, quarterBPM: Double, scope: MusicXMLScope,
                placementToken: String? = nil, notationBeatUnits: [MusicXMLBeatUnit] = [],
                notationPerMinute: Double? = nil) {
        self.sourceID = sourceID; self.source = source; self.tick = tick
        self.quarterBPM = quarterBPM; self.scope = scope; self.placementToken = placementToken
        self.notationBeatUnits = notationBeatUnits; self.notationPerMinute = notationPerMinute
    }
}

public struct MusicXMLTempoEvent: Equatable, Sendable {
    public let source: MusicXMLTempoSource
    public let sourceDeclarations: [MusicXMLTempoDeclaration]
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let quarterBPM: Double
    public let scope: MusicXMLScope
    public let placementToken: String?
    /// Ordered note values joined by ties in the written metronome beat.
    public let notationBeatUnits: [MusicXMLBeatUnit]
    public let notationPerMinute: Double?

    /// Indicates written rate data; print-object visibility belongs to writtenDirections.
    public var hasWrittenMetronomeNotation: Bool {
        !notationBeatUnits.isEmpty && notationPerMinute != nil
    }

    public init(
        sourceID: MusicXMLDirectionID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        quarterBPM: Double,
        scope: MusicXMLScope,
        placementToken: String? = nil,
        notationBeatUnits: [MusicXMLBeatUnit] = [],
        notationPerMinute: Double? = nil,
        source: MusicXMLTempoSource = .sound,
        sourceDeclarations: [MusicXMLTempoDeclaration] = []
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.quarterBPM = quarterBPM
        self.scope = scope
        self.placementToken = placementToken
        self.notationBeatUnits = notationBeatUnits
        self.notationPerMinute = notationPerMinute
        self.source = source
        self.sourceDeclarations = sourceDeclarations
    }
}

public struct MusicXMLSoundDirective: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let partID: String
    public var measureNumber: Int
    public var tick: Int
    public let segno: String?
    public let coda: String?
    public let tocoda: String?
    public let dalsegno: String?
    public let dacapo: String?
    public let timeOnlyPasses: [Int]?
    public var fineToken: String? = nil
    public var forwardRepeatToken: String? = nil
    public init(sourceID: MusicXMLDirectionID? = nil, performedOccurrenceIndex: Int = 0,
                partID: String, measureNumber: Int, tick: Int, segno: String? = nil,
                coda: String? = nil, tocoda: String? = nil, dalsegno: String? = nil,
                dacapo: String? = nil, timeOnlyPasses: [Int]? = nil,
                fineToken: String? = nil, forwardRepeatToken: String? = nil) {
        self.sourceID = sourceID; self.performedOccurrenceIndex = performedOccurrenceIndex
        self.partID = partID; self.measureNumber = measureNumber; self.tick = tick
        self.segno = segno; self.coda = coda; self.tocoda = tocoda; self.dalsegno = dalsegno
        self.dacapo = dacapo; self.timeOnlyPasses = timeOnlyPasses
        self.fineToken = fineToken; self.forwardRepeatToken = forwardRepeatToken
    }
}

public enum MusicXMLPedalEventKind: String, Equatable, Sendable {
    case start
    case stop
    case change
    case `continue`
}

public struct MusicXMLPedalEvent: Equatable, Sendable {
    public var sourceID: MusicXMLDirectionID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: MusicXMLDirectionOccurrenceID? {
        sourceID.map { MusicXMLDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let partID: String
    public let measureNumber: Int
    public let tick: Int
    public let kind: MusicXMLPedalEventKind
    public var controller: MusicXMLPedalController = .damper
    public let value: MusicXMLControllerValue?
    public let timeOnlyPasses: [Int]?
    public let staff: Int?
    public let placementToken: String?

    public init(
        sourceID: MusicXMLDirectionID? = nil,
        performedOccurrenceIndex: Int = 0,
        partID: String,
        measureNumber: Int,
        tick: Int,
        kind: MusicXMLPedalEventKind,
        controller: MusicXMLPedalController = .damper,
        value: MusicXMLControllerValue?,
        timeOnlyPasses: [Int]?,
        staff: Int? = nil,
        placementToken: String? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.partID = partID
        self.measureNumber = measureNumber
        self.tick = tick
        self.kind = kind
        self.controller = controller
        self.value = value
        self.timeOnlyPasses = timeOnlyPasses
        self.staff = staff
        self.placementToken = placementToken
    }
}

public enum MusicXMLRepeatDirection: String, Equatable, Sendable {
    case forward
    case backward
}

public struct MusicXMLRepeatDirective: Equatable, Sendable {
    public let partID: String
    public let measureNumber: Int
    public let direction: MusicXMLRepeatDirection
    public let times: Int?
    public let afterJump: Bool?

    public init(
        partID: String,
        measureNumber: Int,
        direction: MusicXMLRepeatDirection,
        times: Int? = nil,
        afterJump: Bool? = nil
    ) {
        self.partID = partID
        self.measureNumber = measureNumber
        self.direction = direction
        self.times = times
        self.afterJump = afterJump
    }
}

public enum MusicXMLEndingType: String, Equatable, Sendable {
    case start
    case stop
    case discontinue
}

public struct MusicXMLEndingDirective: Equatable, Sendable {
    public let partID: String
    public let measureNumber: Int
    public let number: String
    public let type: MusicXMLEndingType
    public init(partID: String, measureNumber: Int, number: String, type: MusicXMLEndingType) {
        self.partID = partID; self.measureNumber = measureNumber; self.number = number; self.type = type
    }
}

public struct MusicXMLNoteEvent: Equatable, Identifiable, Sendable {
    public var id: MusicXMLNoteOccurrenceID? {
        performedID
    }

    public var performedID: MusicXMLNoteOccurrenceID? {
        sourceID.map { MusicXMLNoteOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let sourceID: MusicXMLNoteID?
    public let performedOccurrenceIndex: Int
    public let partID: String
    public let measureNumber: Int
    public let tick: Int
    public let durationTicks: Int
    /// Whether the cursor obtained an explicit duration before grace-note duration becomes zero.
    /// Raw declaration presence is separately available as writtenRhythm.duration.isPresent.
    public let hasExplicitDuration: Bool
    public let writtenPitch: MusicXMLPitch?
    public let unpitched: MusicXMLUnpitched?
    public let writtenRhythm: MusicXMLRhythm?
    public let noteheadToken: String?
    public let appearance: MusicXMLNoteAppearance
    public let sourceReference: MusicXMLSourceReference?
    public let performance: MusicXMLNotePerformance
    public let isRest: Bool
    public let isMeasureRest: Bool
    public let isPrintObjectVisible: Bool
    public let isChord: Bool
    public let isGrace: Bool
    public let isCue: Bool
    public internal(set) var staffTypeToken: String?
    public var graceSlash: Bool { performance.grace?.slash ?? false }
    public let ties: [MusicXMLTie]
    public let slurs: [MusicXMLSlur]
    public let tuplets: [MusicXMLTuplet]
    public let stem: MusicXMLStem
    public let beams: [MusicXMLBeam]
    public let staff: Int?
    public let voice: Int?
    public let voiceToken: String?
    public var attackTicks: Int? { performance.attack?.ticks }
    public var releaseTicks: Int? { performance.release?.ticks }
    public let articulations: Set<MusicXMLArticulation>
    public let arpeggiates: [MusicXMLArpeggiate]
    public let performanceNotations: [MusicXMLPerformanceNotation]
    public let fingerings: [MusicXMLFingering]

    /// Cue notes and alternate-staff copies are written, but never produce sound.
    public var isSoundingNote: Bool {
        !isRest && !isCue && staffTypeToken != "alternate" && appearance.editorial?.isReference != true
    }

    public var soundingTies: [MusicXMLTie] {
        ties.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingSlurs: [MusicXMLSlur] {
        slurs.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingArpeggiates: [MusicXMLArpeggiate] {
        arpeggiates.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingPerformanceNotations: [MusicXMLPerformanceNotation] {
        performanceNotations.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingFingerings: [MusicXMLFingering] {
        fingerings.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }

    public var startsTie: Bool {
        soundingTies.contains { $0.playbackRole == .start }
    }

    public var stopsTie: Bool {
        soundingTies.contains { $0.playbackRole == .stop }
    }

    public init(
        sourceID: MusicXMLNoteID? = nil,
        performedOccurrenceIndex: Int = 0,
        partID: String,
        measureNumber: Int,
        tick: Int,
        durationTicks: Int,
        hasExplicitDuration: Bool? = nil,
        writtenPitch: MusicXMLPitch? = nil,
        unpitched: MusicXMLUnpitched? = nil,
        writtenRhythm: MusicXMLRhythm? = nil,
        noteheadToken: String? = nil,
        appearance: MusicXMLNoteAppearance = .init(),
        sourceReference: MusicXMLSourceReference? = nil,
        performance: MusicXMLNotePerformance = .init(),
        isRest: Bool,
        isMeasureRest: Bool = false,
        isPrintObjectVisible: Bool = true,
        isChord: Bool,
        isGrace: Bool = false,
        isCue: Bool = false,
        staffTypeToken: String? = nil,
        ties: [MusicXMLTie] = [],
        slurs: [MusicXMLSlur] = [],
        tuplets: [MusicXMLTuplet] = [],
        stem: MusicXMLStem = .unspecified,
        beams: [MusicXMLBeam] = [],
        staff: Int?,
        voice: Int?,
        voiceToken: String? = nil,
        articulations: Set<MusicXMLArticulation> = [],
        arpeggiates: [MusicXMLArpeggiate] = [],
        performanceNotations: [MusicXMLPerformanceNotation] = [],
        fingerings: [MusicXMLFingering] = []
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = max(0, performedOccurrenceIndex)
        self.partID = partID
        self.measureNumber = measureNumber
        self.tick = tick
        self.durationTicks = durationTicks
        self.hasExplicitDuration = hasExplicitDuration ?? writtenRhythm.map { $0.duration.units != nil } ?? true
        self.writtenPitch = writtenPitch
        self.unpitched = unpitched
        self.writtenRhythm = writtenRhythm
        self.noteheadToken = noteheadToken
        self.appearance = appearance
        self.sourceReference = sourceReference
        self.performance = performance
        self.isRest = isRest
        self.isMeasureRest = isMeasureRest
        self.isPrintObjectVisible = isPrintObjectVisible
        self.isChord = isChord
        self.isGrace = isGrace
        self.isCue = isCue
        self.staffTypeToken = staffTypeToken
        self.ties = ties
        self.slurs = slurs
        self.tuplets = tuplets
        self.stem = stem
        self.beams = beams
        self.staff = staff
        self.voice = voice
        self.voiceToken = voiceToken
        self.articulations = articulations
        self.arpeggiates = arpeggiates
        self.performanceNotations = performanceNotations
        self.fingerings = fingerings
    }
}

public enum MusicXMLWrittenRhythmFailure: Error, Equatable, Sendable {
    case missingType
    case unsupportedType
    case missingDuration
    case invalidDuration
}
