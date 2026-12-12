import Foundation
import MusicCore

public struct MusicXMLScore: Equatable, Sendable {
    public var scoreVersion: String?
    public var workTitle: String?
    public var movementTitle: String?
    public var composers: [String] = []
    public var partMetadata: [MusicXMLPartMetadata] = []
    public var notes: [MusicXMLNoteEvent]
    public var tempoEvents: [MusicXMLTempoEvent] = []
    public var soundDirectives: [MusicXMLSoundDirective] = []
    public var pedalEvents: [MusicXMLPedalEvent] = []
    public var dynamicEvents: [MusicXMLDynamicEvent] = []
    public var wedgeEvents: [ScoreWedgeEvent] = []
    public var fermataEvents: [MusicXMLFermataEvent] = []
    public var timeSignatureEvents: [ScoreTimeSignatureEvent] = []
    public var keySignatureEvents: [ScoreKeySignatureEvent] = []
    public var clefEvents: [ScoreClefEvent] = []
    public var transposeEvents: [MusicXMLTransposeEvent] = []
    public var octaveShiftEvents: [MusicXMLOctaveShiftEvent] = []
    public var wordsEvents: [MusicXMLWordsEvent] = []
    public var writtenDirections: [MusicXMLWrittenDirection] = []
    public var writtenBarlines: [MusicXMLWrittenBarline] = []
    public var writtenAttributes: [MusicXMLWrittenAttribute] = []
    public var writtenDefaults: MusicXMLWrittenElement?
    public var writtenMeasureAttributes: [ScoreSourceMeasureID: [String: String]] = [:]
    public var measures: [ScoreMeasureSpan] = []
    public var repeatDirectives: [MusicXMLRepeatDirective] = []
    public var endingDirectives: [MusicXMLEndingDirective] = []
    public var editorialRecords: [MusicXMLEditorialRecord] = []
    public var referenceAttributes: [MusicXMLReferenceAttributes] = []
    public var referenceWedgeEvents: [ScoreWedgeEvent] = []
    public var referenceFermataEvents: [MusicXMLFermataEvent] = []

    public var writtenWedgeEvents: [ScoreWedgeEvent] { wedgeEvents + referenceWedgeEvents }
    public var writtenFermataEvents: [MusicXMLFermataEvent] { fermataEvents + referenceFermataEvents }
}

public enum MusicXMLDynamicEventSource: Equatable, Sendable {
    case directionDynamics
    case soundDynamicsAttribute
}

public struct MusicXMLDynamicEvent: Equatable, Sendable {
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let velocity: UInt8
    public let scope: ScoreEventScope
    public let source: MusicXMLDynamicEventSource
    public let markToken: String?
    public let placementToken: String?

    public init(
        sourceID: ScoreDirectionSourceID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        velocity: UInt8,
        scope: ScoreEventScope,
        source: MusicXMLDynamicEventSource,
        markToken: String? = nil,
        placementToken: String? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.velocity = velocity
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
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let scope: ScoreEventScope
    public let source: MusicXMLFermataEventSource
    public let placementToken: String?
    public let sourceNoteID: ScoreSourceNoteID?
    public let sourceElementOrdinal: Int
    public let appearance: ScoreFermataAppearance?
    public internal(set) var editorial: ScoreEditorial?

    public init(
        sourceID: ScoreDirectionSourceID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        scope: ScoreEventScope,
        source: MusicXMLFermataEventSource,
        placementToken: String? = nil,
        sourceNoteID: ScoreSourceNoteID? = nil,
        sourceElementOrdinal: Int = 0,
        appearance: ScoreFermataAppearance? = nil,
        editorial: ScoreEditorial? = nil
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
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let text: String
    public let scope: ScoreEventScope
    public let placementToken: String?

    public init(
        sourceID: ScoreDirectionSourceID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        text: String,
        scope: ScoreEventScope,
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

public struct MusicXMLTempoEvent: Equatable, Sendable {
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let tick: Int
    public let quarterBPM: Double
    public let scope: ScoreEventScope
    public let placementToken: String?
    public let notationBeatUnitToken: String?
    public let notationBeatUnitDotCount: Int
    public let notationPerMinute: Double?

    public var hasVisibleNotationMark: Bool {
        notationBeatUnitToken != nil && notationPerMinute != nil
    }

    public init(
        sourceID: ScoreDirectionSourceID? = nil,
        performedOccurrenceIndex: Int = 0,
        tick: Int,
        quarterBPM: Double,
        scope: ScoreEventScope,
        placementToken: String? = nil,
        notationBeatUnitToken: String? = nil,
        notationBeatUnitDotCount: Int = 0,
        notationPerMinute: Double? = nil
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = performedOccurrenceIndex
        self.tick = tick
        self.quarterBPM = quarterBPM
        self.scope = scope
        self.placementToken = placementToken
        self.notationBeatUnitToken = notationBeatUnitToken
        self.notationBeatUnitDotCount = max(0, notationBeatUnitDotCount)
        self.notationPerMinute = notationPerMinute
    }
}

public struct MusicXMLSoundDirective: Equatable, Sendable {
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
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
}

public enum MusicXMLPedalEventKind: String, Equatable, Sendable {
    case start
    case stop
    case change
    case `continue`
}

public struct MusicXMLPedalEvent: Equatable, Sendable {
    public var sourceID: ScoreDirectionSourceID?
    public var performedOccurrenceIndex: Int = 0
    public var performedID: ScoreDirectionOccurrenceID? {
        sourceID.map { ScoreDirectionOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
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
        sourceID: ScoreDirectionSourceID? = nil,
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
}

public struct MusicXMLNoteEvent: Equatable, Identifiable, Sendable {
    public var id: ScoreNoteOccurrenceID? {
        performedID
    }

    public var performedID: ScoreNoteOccurrenceID? {
        sourceID.map { ScoreNoteOccurrenceID(sourceID: $0, occurrenceIndex: performedOccurrenceIndex) }
    }

    public let sourceID: ScoreSourceNoteID?
    public let performedOccurrenceIndex: Int
    public let partID: String
    public let measureNumber: Int
    public let tick: Int
    public let durationTicks: Int
    public let hasExplicitDuration: Bool
    public let writtenPitch: ScoreWrittenPitch?
    public let writtenRhythm: ScoreWrittenRhythm?
    public let noteheadToken: String?
    public let appearance: ScoreNoteAppearance
    public let midiNote: Int?
    public let isRest: Bool
    public let isMeasureRest: Bool
    public let isPrintObjectVisible: Bool
    public let isChord: Bool
    public let isGrace: Bool
    public let isCue: Bool
    public internal(set) var staffTypeToken: String?
    public let graceSlash: Bool
    public let graceStealTimePrevious: Double?
    public let graceStealTimeFollowing: Double?
    public let graceMakeTimeTicks: Int?
    public let ties: [ScoreTie]
    public let slurs: [ScoreSlur]
    public let tuplets: [ScoreTuplet]
    public let stem: ScoreStem
    public let beams: [ScoreBeam]
    public let staff: Int?
    public let voice: Int?
    public let voiceToken: String?
    public let attackTicks: Int?
    public let releaseTicks: Int?
    public let dynamicsOverrideVelocity: UInt8?
    public let articulations: Set<ScoreArticulation>
    public let arpeggiates: [ScoreArpeggiate]
    public let performanceNotations: [ScorePerformanceNotation]
    public let fingerings: [ScoreFingering]

    /// Cue notes and alternate-staff copies are written, but never produce sound.
    public var isSoundingNote: Bool {
        !isRest && !isCue && staffTypeToken != "alternate" && appearance.editorial?.isReference != true
    }

    public var soundingTies: [ScoreTie] {
        ties.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingSlurs: [ScoreSlur] {
        slurs.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingArpeggiates: [ScoreArpeggiate] {
        arpeggiates.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingPerformanceNotations: [ScorePerformanceNotation] {
        performanceNotations.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }
    public var soundingFingerings: [ScoreFingering] {
        fingerings.filter { !appearance.isReferenceNotation($0.sourceID?.sourceOrdinal) }
    }

    public var startsTie: Bool {
        soundingTies.contains { $0.typeToken?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "start" }
    }

    public var stopsTie: Bool {
        soundingTies.contains { $0.typeToken?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "stop" }
    }

    public init(
        sourceID: ScoreSourceNoteID? = nil,
        performedOccurrenceIndex: Int = 0,
        partID: String,
        measureNumber: Int,
        tick: Int,
        durationTicks: Int,
        hasExplicitDuration: Bool = true,
        writtenPitch: ScoreWrittenPitch? = nil,
        writtenRhythm: ScoreWrittenRhythm? = nil,
        noteheadToken: String? = nil,
        appearance: ScoreNoteAppearance = .init(),
        midiNote: Int?,
        isRest: Bool,
        isMeasureRest: Bool = false,
        isPrintObjectVisible: Bool = true,
        isChord: Bool,
        isGrace: Bool = false,
        isCue: Bool = false,
        staffTypeToken: String? = nil,
        graceSlash: Bool = false,
        graceStealTimePrevious: Double? = nil,
        graceStealTimeFollowing: Double? = nil,
        graceMakeTimeTicks: Int? = nil,
        ties: [ScoreTie] = [],
        slurs: [ScoreSlur] = [],
        tuplets: [ScoreTuplet] = [],
        stem: ScoreStem = .unspecified,
        beams: [ScoreBeam] = [],
        staff: Int?,
        voice: Int?,
        voiceToken: String? = nil,
        attackTicks: Int? = nil,
        releaseTicks: Int? = nil,
        dynamicsOverrideVelocity: UInt8? = nil,
        articulations: Set<ScoreArticulation> = [],
        arpeggiates: [ScoreArpeggiate] = [],
        performanceNotations: [ScorePerformanceNotation] = [],
        fingerings: [ScoreFingering] = []
    ) {
        self.sourceID = sourceID
        self.performedOccurrenceIndex = max(0, performedOccurrenceIndex)
        self.partID = partID
        self.measureNumber = measureNumber
        self.tick = tick
        self.durationTicks = durationTicks
        self.hasExplicitDuration = hasExplicitDuration
        self.writtenPitch = writtenPitch
        self.writtenRhythm = writtenRhythm
        self.noteheadToken = noteheadToken
        self.appearance = appearance
        self.midiNote = midiNote
        self.isRest = isRest
        self.isMeasureRest = isMeasureRest
        self.isPrintObjectVisible = isPrintObjectVisible
        self.isChord = isChord
        self.isGrace = isGrace
        self.isCue = isCue
        self.staffTypeToken = staffTypeToken
        self.graceSlash = graceSlash
        self.graceStealTimePrevious = graceStealTimePrevious
        self.graceStealTimeFollowing = graceStealTimeFollowing
        self.graceMakeTimeTicks = graceMakeTimeTicks.map { max(0, $0) }
        self.ties = ties
        self.slurs = slurs
        self.tuplets = tuplets
        self.stem = stem
        self.beams = beams
        self.staff = staff
        self.voice = voice
        self.voiceToken = voiceToken
        self.attackTicks = attackTicks
        self.releaseTicks = releaseTicks
        self.dynamicsOverrideVelocity = dynamicsOverrideVelocity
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
