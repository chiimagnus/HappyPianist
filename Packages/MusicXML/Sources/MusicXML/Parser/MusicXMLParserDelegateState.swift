import Foundation

struct MusicXMLSoundEventStartIndices {
    var tempo = 0
    var sound = 0
    var pedal = 0
}

struct MusicXMLParserDelegateState {
    enum PendingAccidentalAttachment {
        case note
        case ornament(Int?)
    }

    struct PendingPerformanceNotation {
        let sourceOrdinal: Int?
        let kind: MusicXMLPerformanceNotationKind
        let rawElementToken: String
        let typeToken: String?
        let numberToken: String?
        let placementToken: String?
        var textToken: String?
        var pointElement: MusicXMLWrittenElement? = nil
        let attributes: [String: String]
        let isPrintObjectVisible: Bool
        let accidentalAttachment: PendingAccidentalAttachment?
        let editorial: MusicXMLEditorial?
    }

    struct PendingArticulation {
        let rawElementToken: String
        let attributes: [String: String]
        let isPrintObjectVisible: Bool
        var textToken: String?
        let editorial: MusicXMLEditorial?
    }

    struct PendingArpeggiate {
        let sourceOrdinal: Int
        let attributes: [String: String]
        let isPrintObjectVisible: Bool
    }

    struct PendingNonArpeggiate {
        let sourceOrdinal: Int
        let attributes: [String: String]
        let isPrintObjectVisible: Bool
    }

    struct PendingTie {
        let sourceOrdinal: Int
        let sourceElement: MusicXMLTieSourceElement
        let attributes: [String: String]
        let isPrintObjectVisible: Bool
    }

    struct PendingSlur {
        let sourceOrdinal: Int
        let attributes: [String: String]
        let isPrintObjectVisible: Bool
    }

    struct PendingTuplet {
        let sourceOrdinal: Int
        let typeToken: String?
        let numberToken: String?
        let bracketToken: String?
        let placementToken: String?
        let showNumberToken: String?
        let showTypeToken: String?
        let lineShapeToken: String?
        let isPrintObjectVisible: Bool
        var actual: MusicXMLTupletPortion?
        var normal: MusicXMLTupletPortion?
    }

    struct PendingFingering {
        let sourceOrdinal: Int
        let substitution: MusicXMLFingeringOption
        let alternate: MusicXMLFingeringOption
        let hand: MusicXMLFingeringHand
        let appearance: MusicXMLFingeringAppearance
        var text: String?
    }

    let normalizedTicksPerQuarter: Int
    let directionOffsetResolver: MusicXMLDirectionOffsetResolver

    init(ticksPerQuarter: Int) {
        normalizedTicksPerQuarter = ticksPerQuarter
        directionOffsetResolver = MusicXMLDirectionOffsetResolver(ticksPerQuarter: ticksPerQuarter)
    }

    var timeDeclarations: [MusicXMLTimeDeclaration] = []
    var partDivisionDeclarations: [String: MusicXMLDivisions] = [:]
    var currentSourceReference: MusicXMLSourceReference?
    var currentMeasureSourceReference: MusicXMLSourceReference?
    var writtenElementRootSourceReference: MusicXMLSourceReference?

    var scoreVersion: String?
    var workTitle: String?
    var movementTitle: String?
    var composers: [String] = []
    var elementPath: [String] = []
    var editorial = MusicXMLEditorialTracker()
    var referenceAttributes: [MusicXMLReferenceAttributes] = []
    var attributeGroupOrdinal = 0
    var attributeGroupStart = (meters: 0, keys: 0, clefs: 0, transposes: 0, layout: 0)
    var referenceDirectionIDs: Set<MusicXMLDirectionID> = []
    var noteNotationEditorial: [Int: MusicXMLEditorial] = [:]
    var currentCreatorIsComposer = false
    var partMetadataByID: [String: MusicXMLPartMetadata] = [:]
    var partMetadataOrder: [String] = []
    var partGroupDeclarations: [MusicXMLPartGroupDeclaration] = []
    var bodyPartIDs: Set<String> = []
    var metadataError: MusicXMLParserError?
    var writtenRhythmError: MusicXMLParserError?
    var isInPartList = false
    var currentScorePartMetadata: MusicXMLPartMetadata?
    var currentScoreInstrumentMetadata: MusicXMLScoreInstrumentMetadata?
    var currentMIDIInstrumentMetadata: MusicXMLMIDIInstrumentMetadata?

    var notes: [MusicXMLNoteEvent] = []
    var tempoEvents: [MusicXMLTempoEvent] = []
    var soundDirectives: [MusicXMLSoundDirective] = []
    var pedalEvents: [MusicXMLPedalEvent] = []
    var dynamicEvents: [MusicXMLDynamicEvent] = []
    var wedgeEvents: [MusicXMLWedgeEvent] = []
    var fermataEvents: [MusicXMLFermataEvent] = []
    var timeSignatureEvents: [MusicXMLTimeSignatureEvent] = []
    var keySignatureEvents: [MusicXMLKeySignatureEvent] = []
    var clefEvents: [MusicXMLClefEvent] = []
    var transposeEvents: [MusicXMLTransposeEvent] = []
    var octaveShiftEvents: [MusicXMLOctaveShiftEvent] = []
    var wordsEvents: [MusicXMLWordsEvent] = []
    var writtenDirections: [MusicXMLWrittenDirection] = []
    var harmonicNotations: [MusicXMLHarmonicNotation] = []
    var currentHarmonicOrdinal = 0
    var harmonicFigureEditorial: [MusicXMLEditorial?] = []
    var writtenBarlines: [MusicXMLWrittenBarline] = []
    var writtenAttributes: [MusicXMLWrittenAttribute] = []
    var writtenDefaults: MusicXMLWrittenElement?
    var writtenMeasureAttributes: [MusicXMLMeasureID: [String: String]] = [:]
    var currentWrittenAttributeOrdinal = 0
    var measures: [MusicXMLMeasure] = []
    var repeatDirectives: [MusicXMLRepeatDirective] = []
    var endingDirectives: [MusicXMLEndingDirective] = []

    typealias TempoSource = MusicXMLTempoSource

    struct RawTempoEvent {
        let sourceID: MusicXMLDirectionID?
        let partID: String
        let tick: Int
        let quarterBPM: Double
        let source: TempoSource
        let staff: Int?
        let placementToken: String?
        let notationBeatUnits: [MusicXMLBeatUnit]
        let notationPerMinute: Double?
    }

    var currentPartID = "P1"
    var currentMeasureNumber = 1
    var currentMeasureIndex = 0
    var currentMeasureNumberToken: String?
    var currentSourceNoteOrdinal = 0
    var currentDirectionSourceOrdinal = 0
    var currentBarlineSourceOrdinal = 0
    var currentDirectionSourceID: MusicXMLDirectionID?
    var currentSoundSourceID: MusicXMLDirectionID?

    var partDivisions: [String: Int] = [:]
    var partTick: [String: Int] = [:]
    var partMeasureMaxTick: [String: Int] = [:]
    var partLastNonChordStartTick: [String: Int] = [:]

    var currentElement = ""
    var elementText = ""

    var isInAttributes = false
    struct PendingMeterSignature {
        var beatGroups: [[Int]] = []
        var beatTypes: [Int] = []
        var symbolToken: String?
        var separatorToken: String?
    }

    var isInTime = false
    var primaryMeter = PendingMeterSignature()
    var interchangeableMeter: PendingMeterSignature?
    var isInInterchangeableMeter = false
    var timeRelationToken: String?
    var timeAttributes: [String: String] = [:]
    var timeSenzaMisuraText: String?

    var currentMeterSignature: PendingMeterSignature {
        get { isInInterchangeableMeter ? interchangeableMeter ?? PendingMeterSignature() : primaryMeter }
        set {
            if isInInterchangeableMeter { interchangeableMeter = newValue }
            else { primaryMeter = newValue }
        }
    }
    struct PendingKeyAlteration {
        let step: String
        var alter: Double?
        var accidentalToken: String?
        var smuflName: String?

        var fact: MusicXMLKeyAlteration? {
            guard ["A", "B", "C", "D", "E", "F", "G"].contains(step),
                  let alter, alter.isFinite else { return nil }
            return .init(step: step, alter: alter, accidentalToken: accidentalToken, smuflName: smuflName)
        }
    }

    var isInKey = false
    var sawKeyFifths = false
    var keyFifths: Int?
    var keyAlteration: PendingKeyAlteration?
    var keyAlterations: [MusicXMLKeyAlteration] = []
    var keyModeToken: String?
    var keyAttributes: [String: String] = [:]
    var keyCancellationLocationToken: String?
    var keyCancellationFifths: Int?
    var keyOctaves: [MusicXMLKeyOctave] = []
    var keyOctaveAttributes: [String: String] = [:]
    var isInClef = false
    var clefSignToken: String?
    var clefLine: Int?
    var clefOctaveChange: Int?
    var clefNumberToken: String?
    var clefAttributes: [String: String] = [:]
    var isInTranspose = false
    var transposeDiatonic: Int?
    var transposeChromatic: Int?
    var transposeOctaveChange: Int?
    var transposeIsDouble = false
    var isInBackup = false
    var isInForward = false
    var isInDirection = false
    var isInBarline = false
    var isInSound = false
    var currentDirectionStaff: Int?
    var currentDirectionVoiceToken: String?
    var currentDirectionWrittenOffsetTicks = 0
    var pendingWedgeAttributes: [(attributes: [String: String], sourceReference: MusicXMLSourceReference?)] = []
    var currentWrittenDirectionAttributes: [String: String] = [:]
    var currentWrittenDirectionOffsetToken: String?
    var currentWrittenDirectionOffsetAttributes: [String: String] = [:]
    var currentWrittenDirectionTypeAttributes: [String: String] = [:]
    var nextWrittenDirectionElementOrdinal = 0
    var writtenElementStack: [MusicXMLWrittenElement] = []
    var pendingWrittenDirectionElements: [(ordinal: Int, typeAttributes: [String: String], element: MusicXMLWrittenElement, sourceReference: MusicXMLSourceReference?)] = []
    var writtenPedalEventRanges: [MusicXMLDirectionLineEndpoint.SourceKey: Range<Int>] = [:]
    var currentDirectionPlacementToken: String?
    var isInDirectionTypeDynamics = false

    var isInNote = false
    var noteIsRest = false
    var noteUnpitched: MusicXMLUnpitched?
    var noteIsMeasureRest = false
    var restDisplayStepToken: String?
    var restDisplayOctaveToken: String?
    var noteIsPrintObjectVisible = true
    var noteAttributes: [String: String] = [:]
    var noteIsChord = false
    var noteStep: String?
    var noteAlter: Double?
    var noteAlterToken: String?
    var noteAccidentalToken: String?
    var noteOctave: Int?
    var noteDuration: Int?
    var noteDurationUnits: Int?
    var noteDurationToken: String?
    var noteDurationReference: MusicXMLSourceReference?
    var noteDurationDivisions: MusicXMLDivisions?
    var noteNoteheadToken: String?
    var noteheadAttributes: [String: String] = [:]
    var noteheadTextRuns: [MusicXMLNoteheadTextRun] = []
    var noteLyrics: [MusicXMLWrittenLyric] = []
    var noteheadTextRunAttributes: [String: String] = [:]
    var accidentalAttributes: [String: String] = [:]
    var noteHasAccidental = false
    var noteStaff: Int?
    var noteVoice: Int?
    var noteVoiceToken: String?
    var partStaves: [String: Int] = [:]
    var noteTies: [PendingTie] = []
    var noteSlurs: [PendingSlur] = []
    var noteTuplets: [PendingTuplet] = []
    var nextNoteNotationSourceOrdinal = 0
    var noteStem: MusicXMLStem = .unspecified
    var noteStemAttributes: [String: String] = [:]
    var noteBeams: [MusicXMLBeam] = []
    var currentBeamAttributes: [String: String] = [:]
    var notePerformance = MusicXMLNotePerformance()
    var noteSourceReference: MusicXMLSourceReference?
    var noteIsGrace = false
    var noteIsCue = false
    var noteTypeToken: String?
    var noteTypeSizeToken: String?
    var noteDotAttributes: [[String: String]] = []
    var isInTimeModification = false
    var noteTimeModificationActualNotes: Int?
    var noteTimeModificationActualNotesToken: String?
    var noteTimeModificationNormalNotes: Int?
    var noteTimeModificationNormalNotesToken: String?
    var noteTimeModificationNormalType: String?
    var noteTimeModificationNormalDotCount = 0
    var isInNoteArticulations = false
    var noteArticulations: Set<MusicXMLArticulation> = []
    var noteArticulationAppearances: [PendingArticulation] = []
    var noteFermatas: [(appearance: MusicXMLFermataAppearance, editorial: MusicXMLEditorial?)] = []
    var currentFermataAttributes: [String: String]?
    var noteNotationsVisible = true
    var noteArpeggiates: [PendingArpeggiate] = []
    var noteNonArpeggiates: [PendingNonArpeggiate] = []
    var notePerformanceNotations: [PendingPerformanceNotation] = []
    var currentPerformanceNotationIndexByElement: [String: Int] = [:]
    var isInNoteNotations = false
    var isInNoteOrnaments = false
    var currentOrnamentSourceOrdinal: Int?
    var noteFingerings: [PendingFingering] = []
    var currentFingeringIndex: Int?
    var isInTechnical = false

    var rawTempoEventsByPart: [String: [RawTempoEvent]] = [:]

    var currentMeasureStartTick = 0
    var currentDirectionOffsetTicks = 0
    var currentDirectionOffsetAffectsSound = false

    var currentSoundBaseTick = 0
    var currentSoundEventStartIndices = MusicXMLSoundEventStartIndices()
}
