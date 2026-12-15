import Foundation
import MusicCore

extension ScoreNoteType {
    var grandStaffNoteheadGlyphToken: GrandStaffGlyphToken {
        switch self {
        case .maxima: .mensuralWhiteMaxima
        case .long: .mensuralWhiteLonga
        case .breve: .noteheadDoubleWhole
        case .whole: .noteheadWhole
        case .half: .noteheadHalf
        case .quarter, .eighth, .sixteenth, .thirtySecond, .sixtyFourth,
             .oneHundredTwentyEighth, .twoHundredFiftySixth,
             .fiveHundredTwelfth, .oneThousandTwentyFourth:
            .noteheadBlack
        }
    }

    var grandStaffRestGlyphToken: GrandStaffGlyphToken {
        switch self {
        case .maxima: .restMaxima
        case .long: .restLonga
        case .breve: .restDoubleWhole
        case .whole: .restWhole
        case .half: .restHalf
        case .quarter: .restQuarter
        case .eighth: .restEighth
        case .sixteenth: .restSixteenth
        case .thirtySecond: .restThirtySecond
        case .sixtyFourth: .restSixtyFourth
        case .oneHundredTwentyEighth: .restOneHundredTwentyEighth
        case .twoHundredFiftySixth: .restTwoHundredFiftySixth
        case .fiveHundredTwelfth: .restFiveHundredTwelfth
        case .oneThousandTwentyFourth: .restOneThousandTwentyFourth
        }
    }

    func grandStaffFlagGlyphToken(stemDirection: GrandStaffStemDirection) -> GrandStaffGlyphToken? {
        switch (self, stemDirection) {
        case (.eighth, .up): .flagEighthUp
        case (.eighth, .down): .flagEighthDown
        case (.sixteenth, .up): .flagSixteenthUp
        case (.sixteenth, .down): .flagSixteenthDown
        case (.thirtySecond, .up): .flagThirtySecondUp
        case (.thirtySecond, .down): .flagThirtySecondDown
        case (.sixtyFourth, .up): .flagSixtyFourthUp
        case (.sixtyFourth, .down): .flagSixtyFourthDown
        case (.oneHundredTwentyEighth, .up): .flagOneHundredTwentyEighthUp
        case (.oneHundredTwentyEighth, .down): .flagOneHundredTwentyEighthDown
        case (.twoHundredFiftySixth, .up): .flagTwoHundredFiftySixthUp
        case (.twoHundredFiftySixth, .down): .flagTwoHundredFiftySixthDown
        case (.fiveHundredTwelfth, .up): .flagFiveHundredTwelfthUp
        case (.fiveHundredTwelfth, .down): .flagFiveHundredTwelfthDown
        case (.oneThousandTwentyFourth, .up): .flagOneThousandTwentyFourthUp
        case (.oneThousandTwentyFourth, .down): .flagOneThousandTwentyFourthDown
        default: nil
        }
    }

    var grandStaffHasStem: Bool {
        switch self {
        case .half, .quarter, .eighth, .sixteenth, .thirtySecond, .sixtyFourth,
             .oneHundredTwentyEighth, .twoHundredFiftySixth,
             .fiveHundredTwelfth, .oneThousandTwentyFourth:
            true
        case .maxima, .long, .breve, .whole:
            false
        }
    }

    var grandStaffBeamCount: Int {
        switch self {
        case .eighth: 1
        case .sixteenth: 2
        case .thirtySecond: 3
        case .sixtyFourth: 4
        case .oneHundredTwentyEighth: 5
        case .twoHundredFiftySixth: 6
        case .fiveHundredTwelfth: 7
        case .oneThousandTwentyFourth: 8
        case .maxima, .long, .breve, .whole, .half, .quarter: 0
        }
    }
}

enum GrandStaffStemDirection: Equatable {
    case up
    case down
}

struct GrandStaffAccidental: Equatable {
    let written: ScoreWrittenAccidental
    let sourceToken: String?
    /// Present only when this glyph also describes an actual written pitch.
    let alter: Double?
    let ink: GrandStaffAccidentalInk
    let argb: UInt32?
    let style: GrandStaffAccidentalStyle
}

struct GrandStaffNotationLayout: Equatable {
    let items: [GrandStaffNotationItem]
    let chords: [GrandStaffNotationChord]
    let rests: [GrandStaffNotationRest]
    let ties: [GrandStaffNotationTie]
    let slurs: [GrandStaffNotationSlur]
    let tuplets: [GrandStaffNotationTuplet]
    let barlines: [GrandStaffNotationBarline]
    let beams: [GrandStaffNotationBeam]
    let ledgerLines: [GrandStaffNotationLedgerLine]
    let marks: [GrandStaffNotationMark]
    let wedges: [GrandStaffWedgeSegment]
    let attributeChanges: [GrandStaffNotationAttributeChange]
    let context: GrandStaffNotationContext?
    var doubleTremolos: [GrandStaffDoubleTremoloSegment] = []
    var noteLines: [GrandStaffNoteLineSegment] = []
    var directionLines: [GrandStaffDirectionLineSegment] = []
    var endings: [GrandStaffEndingSegment] = []
    var measureStyles: [GrandStaffMeasureStyleLayout.Placement] = []
    var staffRegions: [GrandStaffStaffGeometry.Region] = []
    var lyrics: GrandStaffLyricLayout = .empty
    var figureExtensions: GrandStaffFiguredBassLayout = .empty
    // Offscreen source members remain geometry inputs for visible connections.
    // They are not included in the note/rest body drawing collections above.
    var offscreenItems: [GrandStaffNotationItem] = []
    var offscreenChords: [GrandStaffNotationChord] = []
    var offscreenRests: [GrandStaffNotationRest] = []
}

struct GrandStaffNotationChord: Equatable, Identifiable {
    let id: String
    let tick: Int
    let xPosition: Double
    let itemIDs: [String]
    let stem: GrandStaffNotationStem
    let noteType: ScoreNoteType
    let noteSize: ScoreNoteSize
    var musicSizeRatio: Double? = nil

    func glyphScale(metrics: GrandStaffEngravingMetrics) -> Double {
        metrics.glyphScale(size: noteSize, musicSizeRatio: musicSizeRatio)
    }

    var hasGraceSlash = false
    var singleTremolos: [GrandStaffSingleTremolo] = []
    var singleTremoloBounds: ClosedRange<Double>?
    var doubleTremolo: GrandStaffDoubleTremoloStyle?
    var doubleTremoloStrokes: Int { doubleTremolo?.strokes ?? 0 }
    var oppositeStem: GrandStaffNotationStem? = nil
    var sourceLocation: ScoreSourceLocation? = nil

    func stem(on placement: GrandStaffNotationPlacement) -> GrandStaffNotationStem? {
        guard placement == .above || placement == .below else { return nil }
        let direction: GrandStaffStemDirection = placement == .below ? .down : .up
        if stem.isVisible, stem.direction == direction { return stem }
        return oppositeStem?.direction == direction ? oppositeStem : nil
    }

    func writtenStemHorizontalBounds(metrics: GrandStaffEngravingMetrics) -> ClosedRange<Double>? {
        let scale = metrics.noteheadColumnWidth * glyphScale(metrics: metrics)
        let halfStroke = metrics.stemThickness / 2
        let bounds = ([stem] + [oppositeStem].compactMap { $0 }).compactMap { shaft -> ClosedRange<Double>? in
            guard shaft.isVisible, oppositeStem != nil || shaft.written?.position?.hasHorizontal == true
            else { return nil }
            let automatic = shaft.xOffset * scale
            return shaft.written?.horizontalBounds(automatic: automatic, halfStroke: halfStroke)
                ?? (automatic - halfStroke)...(automatic + halfStroke)
        }
        guard let lower = bounds.map(\.lowerBound).min(), let upper = bounds.map(\.upperBound).max() else { return nil }
        return lower...upper
    }

    var graceSlashGlyphToken: GrandStaffGlyphToken? {
        guard hasGraceSlash, stem.isVisible, noteType.grandStaffHasStem else { return nil }
        return stem.direction == .up ? .graceNoteSlashStemUp : .graceNoteSlashStemDown
    }
}

struct GrandStaffNotationStem: Equatable {
    let direction: GrandStaffStemDirection
    let isVisible: Bool
    let startItemID: String
    let endItemID: String
    let xOffset: Double
    var written: GrandStaffWrittenStem? = nil
}

struct GrandStaffNotationRest: Equatable, Identifiable {
    let id: String
    let staffNumber: Int
    let voice: Int
    let tick: Int
    let xPosition: Double
    let noteType: ScoreNoteType
    let anchorGlyphToken: GrandStaffGlyphToken
    let durationTicks: Int
    let augmentationDots: [GrandStaffAugmentationDot]
    let isMeasureRest: Bool
    let isHighlighted: Bool
    let staffStep: Int
    let noteSize: ScoreNoteSize
    var musicSizeRatio: Double? = nil
    var enclosures: [GrandStaffGlyphEnclosure] = []

    func glyphScale(metrics: GrandStaffEngravingMetrics) -> Double {
        metrics.glyphScale(size: noteSize, musicSizeRatio: musicSizeRatio)
    }

    var isBodyVisible = true
    var stemlets: [GrandStaffRestStemlet] = []
    var argb: UInt32? = nil
    var sourceLocation: ScoreSourceLocation? = nil

    var dotCount: Int { augmentationDots.count }

    var glyphToken: GrandStaffGlyphToken? {
        isBodyVisible ? anchorGlyphToken : nil
    }

    static func anchorGlyphToken(noteType: ScoreNoteType, staffStep: Int, lineCount: Int) -> GrandStaffGlyphToken {
        if lineCount <= 0 || staffStep < 0 || Double(staffStep) > 2 * (Double(lineCount) - 1) {
            switch noteType {
            case .breve: return .restDoubleWholeLegerLine
            case .whole: return .restWholeLegerLine
            case .half: return .restHalfLegerLine
            default: break
            }
        }
        return noteType.grandStaffRestGlyphToken
    }

    func measuredBodyStaffSteps(metrics: GrandStaffEngravingMetrics,
                                dimensions: GrandStaffStaffGeometry.Dimensions) -> [Int] {
        guard metrics.musicSizeRatio != 1 || musicSizeRatio != nil || !enclosures.isEmpty,
              let token = glyphToken, let bounds = metrics.bounds(for: token, enclosures: enclosures) else { return [] }
        let scale = glyphScale(metrics: metrics) * dimensions.inkScale
        let baseline = dimensions.baseline(staffStep)
        return dimensions.staffSteps(lower: baseline + bounds.minY * scale, upper: baseline + bounds.maxY * scale)
    }

    func horizontalInkExtents(metrics: GrandStaffEngravingMetrics) -> (left: Double, right: Double) {
        let bounds = metrics.bounds(for: anchorGlyphToken, enclosures: enclosures) ?? metrics.noteheadViewportBounds
        let scale = glyphScale(metrics: metrics)
        let dots = augmentationDots.compactMap { $0.inkBounds(metrics: metrics) }
        let shafts = stemlets.map { $0.horizontalBounds(metrics: metrics) }
        let minX = min(bounds.minX * scale, dots.map(\.minX).min() ?? 0, shafts.map(\.lowerBound).min() ?? 0)
        let maxX = max(bounds.maxX * scale, dots.map(\.maxX).max() ?? 0, shafts.map(\.upperBound).max() ?? 0)
        return (max(0, -minX), max(0, maxX))
    }
}

struct GrandStaffNotationTie: Equatable, Identifiable {
    let id: String
    let staffNumber: Int
    let voice: Int
    let numberToken: String?
    let appearance: GrandStaffCurveAppearance
    var placement: ScorePlacement? { appearance.placement }
    let startOccurrenceID: String?
    let endOccurrenceID: String?
    let startXPosition: Double
    let endXPosition: Double
    let continuesFromPrevious: Bool
    let continuesToNext: Bool
}

struct GrandStaffNotationSlur: Equatable, Identifiable {
    let id: String
    let staffNumber: Int
    let voice: Int
    let numberToken: String?
    let appearance: GrandStaffCurveAppearance
    var placement: ScorePlacement? { appearance.placement }
    let startOccurrenceID: String?
    let endOccurrenceID: String?
    let startXPosition: Double
    let endXPosition: Double
    let continuesFromPrevious: Bool
    let continuesToNext: Bool
}

struct GrandStaffNotationTuplet: Equatable, Identifiable {
    let id: String
    let staffNumber: Int
    let voice: Int
    let numberToken: String?
    let display: GrandStaffTupletDisplay
    var displayNumber: Int? { display.actual.number }
    let bracket: Bool?
    let placement: ScorePlacement?
    let startOccurrenceID: String?
    let endOccurrenceID: String?
    let startXPosition: Double
    let endXPosition: Double
    let continuesFromPrevious: Bool
    let continuesToNext: Bool
    let nestingLevel: Int
}

struct GrandStaffNotationBarline: Equatable, Identifiable {
    let id: String
    let tick: Int
    let xPosition: Double
    let staffAnchors: [GrandStaffStaffAnchor.Reference]
    let appearance: GrandStaffBarlineAppearance
    let connection: ScoreStaffLayout.GroupSpan.Barline
    var staffNumbers: [Int] { staffAnchors.map(\.staff) }
}

struct GrandStaffNotationBeam: Equatable, Identifiable {
    let id: String
    let chordIDs: [String]
    let segments: [GrandStaffNotationBeamSegment]
    var fanSpacingByChordID: [String: Double] = [:]
}

struct GrandStaffNotationBeamSegment: Equatable {
    enum HookDirection: Equatable {
        case forward
        case backward
    }

    let level: Int
    let startChordID: String
    let endChordID: String
    let hookDirection: HookDirection?
    var argb: UInt32? = nil
}

struct GrandStaffNotationLedgerLine: Equatable, Identifiable {
    let id: String
    let tick: Int
    let xPosition: Double
    let staffNumber: Int
    let staffStep: Int
    let minXOffsetStaffSpaces: Double
    let maxXOffsetStaffSpaces: Double
    var sourceLocation: ScoreSourceLocation? = nil
    var graceChordID: String? = nil
}

enum GrandStaffNotationPlacement: Hashable {
    case above
    case below
    case left

    static func vertical(placement: ScorePlacement?, voice: Int) -> Self {
        switch placement {
        case .above: .above
        case .below: .below
        default: voice.isMultiple(of: 2) ? .below : .above
        }
    }
}

struct GrandStaffNotationMark: Equatable, Identifiable {
    enum Kind: Equatable {
        case dynamic
        case tempo
        case text
        case rehearsal
        case harmony
        case figuredBass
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
        case articulation(GrandStaffGlyphToken)
        case pitchGesture(GrandStaffPitchGestureInk)
        case ornament(GrandStaffOrnamentInk)
        case accidentalMark(GrandStaffAccidentalMarkInk)
        case arpeggio(GrandStaffGlyphToken)
        case nonArpeggiate
        case fingering
    }

    let id: String
    let tick: Int
    let xPosition: Double
    let staffNumber: Int
    let voice: Int
    let kind: Kind
    let text: String?
    let placement: GrandStaffNotationPlacement
    let collisionLevel: Int
    let minimumStaffStep: Int?
    let maximumStaffStep: Int?
    let minimumStaffNumber: Int?
    let maximumStaffNumber: Int?
    let fermataAppearance: ScoreFermataAppearance?
    let attachedRestID: String?
    let articulationAppearance: ScoreArticulationAppearance?
    let rightOffsetStaffSpaces: Double?
    let attachedItemID: String?
    let pointReferenceLeft: Double
    var arpeggioInk: GrandStaffArpeggioInk?
    var nonArpeggiateInk: GrandStaffNonArpeggiateInk?
    let pointInk: GrandStaffPointInk?
    /// Point offsets, baselines and measured ink use score-global staff spaces.
    /// Physical pitch geometry and ink size remain independently authored.
    let dimensions: GrandStaffStaffGeometry.Dimensions
    var sourceLocation: ScoreSourceLocation?

    init(
        id: String,
        tick: Int,
        xPosition: Double,
        staffNumber: Int,
        voice: Int,
        kind: Kind,
        text: String?,
        placement: GrandStaffNotationPlacement,
        collisionLevel: Int,
        minimumStaffStep: Int?,
        maximumStaffStep: Int?,
        minimumStaffNumber: Int? = nil,
        maximumStaffNumber: Int? = nil,
        fermataAppearance: ScoreFermataAppearance? = nil,
        attachedRestID: String? = nil,
        articulationAppearance: ScoreArticulationAppearance? = nil,
        rightOffsetStaffSpaces: Double? = nil,
        attachedItemID: String? = nil,
        pointReferenceLeft: Double = 0,
        arpeggioInk: GrandStaffArpeggioInk? = nil,
        nonArpeggiateInk: GrandStaffNonArpeggiateInk? = nil,
        pointInk: GrandStaffPointInk? = nil,
        dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
        sourceLocation: ScoreSourceLocation? = nil
    ) {
        self.id = id
        self.tick = tick
        self.xPosition = xPosition
        self.staffNumber = staffNumber
        self.voice = voice
        self.kind = kind
        self.text = text
        self.placement = placement
        self.collisionLevel = collisionLevel
        self.minimumStaffStep = minimumStaffStep
        self.maximumStaffStep = maximumStaffStep
        self.minimumStaffNumber = minimumStaffNumber
        self.maximumStaffNumber = maximumStaffNumber
        self.fermataAppearance = fermataAppearance
        self.attachedRestID = attachedRestID
        self.articulationAppearance = articulationAppearance
        self.rightOffsetStaffSpaces = rightOffsetStaffSpaces
        self.attachedItemID = attachedItemID
        self.pointReferenceLeft = pointReferenceLeft
        self.arpeggioInk = arpeggioInk
        self.nonArpeggiateInk = nonArpeggiateInk
        self.pointInk = pointInk
        self.dimensions = dimensions
        self.sourceLocation = sourceLocation
    }

    var glyphToken: GrandStaffGlyphToken? {
        switch kind {
        case .pedalStart: .keyboardPedalPed
        case .pedalStop, .pedalChange: .keyboardPedalUp
        case .fermata:
            if let fermataAppearance { fermataAppearance.glyphToken(placement: placement) }
            else { placement == .above ? .fermataAbove : .fermataBelow }
        case .dynamic, .tempo, .text, .rehearsal, .harmony, .figuredBass, .symbol, .pedalContinue,
             .repeatForward, .repeatBackward,
             .endingStart, .endingStop, .endingDiscontinue:
            nil
        case let .articulation(token), let .arpeggio(token):
            token
        case let .ornament(ink): ink.glyphToken
        case .accidentalMark, .pitchGesture: nil
        case .fingering, .nonArpeggiate:
            nil
        }
    }
}

struct GrandStaffNotationAttributeChange: Equatable, Identifiable {
    let id: String
    let tick: Int
    let xPosition: Double
    let staffNumber: Int
    let clefPlacements: [GrandStaffClefInk.Placement]
    let keySignature: ScoreKeySignature?
    let keyLayout: GrandStaffKeyLayout
    let barlineXPosition: Double?
    let meter: ScoreMeter?
    let meterInk: GrandStaffMeterInk.Placement?
    var groupMeters: [GrandStaffGroupMeterInk] = []
    var sourceLocation: ScoreSourceLocation? = nil
    var timeSignatureText: String? { meter?.displayText }

}

public struct GrandStaffNotationContext: Equatable {
    private var attributeTimeline: ScoreAttributeTimeline? = nil
    let clefs: [Int: ScoreClef]
    var trebleClef: ScoreClef? { clefs[1] }
    var bassClef: ScoreClef? { clefs[2] }
    let keySignatures: [Int: ScoreKeySignature]
    let meters: [Int: ScoreMeter]

    var trebleClefSymbol: String { headerClef(staffNumber: 1)?.glyph.glyph ?? "" }
    var bassClefSymbol: String { headerClef(staffNumber: 2)?.glyph.glyph ?? "" }
    var trebleClefGlyphToken: GrandStaffGlyphToken? { headerClef(staffNumber: 1)?.glyph }
    var bassClefGlyphToken: GrandStaffGlyphToken? { headerClef(staffNumber: 2)?.glyph }

    public init(
        trebleClef: ScoreClef? = .init(signToken: "G", line: 2, octaveChange: nil, numberToken: nil),
        bassClef: ScoreClef? = .init(signToken: "F", line: 4, octaveChange: nil, numberToken: nil),
        keySignatures: [Int: ScoreKeySignature] = [:],
        meters: [Int: ScoreMeter] = [:]
    ) {
        self.clefs = [1: trebleClef, 2: bassClef].compactMapValues { $0 }
        self.keySignatures = keySignatures
        self.meters = meters
    }

    public init(clefs: [Int: ScoreClef], keySignatures: [Int: ScoreKeySignature] = [:],
                meters: [Int: ScoreMeter] = [:]) {
        self.clefs = clefs
        self.keySignatures = keySignatures
        self.meters = meters
    }

    func headerClef(staffNumber: Int, dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
                    metrics: GrandStaffEngravingMetrics = .init()) -> GrandStaffClefInk.Placement? {
        let clef = clefs[staffNumber]
            ?? .init(signToken: staffNumber >= 2 ? "F" : "G", line: staffNumber >= 2 ? 4 : 2,
                     octaveChange: nil, numberToken: nil)
        return .init(clef, x: 0.6, headerStaff: staffNumber, dimensions: dimensions, metrics: metrics)
    }

    func keyRun(staffNumber: Int, dimensions: GrandStaffStaffGeometry.Dimensions = .standard,
                metrics: GrandStaffEngravingMetrics = .init()) -> GrandStaffKeyLayout.Run? {
        guard let key = keySignatures[staffNumber], key.isPrintObjectVisible else { return nil }
        let written = clefs[staffNumber]
        let clef = GrandStaffClefPlacement(signToken: written?.signToken,
            line: written?.line, staffNumber: staffNumber, octaveChange: written?.octaveChange, lineCount: dimensions.lineCount)
        let run = GrandStaffKeyLayout.Run.make(signature: key, clef: clef, dimensions: dimensions, metrics: metrics)
        guard !run.glyphs.isEmpty else { return nil }
        let position = GrandStaffWrittenPosition(key.style)
        let placed = run.placed(at: position?.x(automatic: 0, origin: 0) ?? 0,
            verticalOffset: run.verticalOffset(for: position))
        return placed.hasRepresentableGeometry(scale: 1) ? placed : nil
    }

    /// Projects the prepared score's current attributes for both practice and recital.
    public init(attributeTimeline: ScoreAttributeTimeline, atTick tick: Int,
                atSource source: ScoreSourceLocation? = nil) {
        self.init(attributeTimeline: attributeTimeline, atTick: tick, atSource: source, writtenMeasures: .init())
    }

    private init(attributeTimeline: ScoreAttributeTimeline, atTick tick: Int, atSource source: ScoreSourceLocation?,
                 writtenMeasures: GrandStaffWrittenMeasureLayout) {
        func clef(for staff: Int) -> ScoreClefEvent? {
            guard let scope = attributeTimeline.displayStaffScopes[staff], let sourceStaff = scope.staff else { return nil }
            guard let query = writtenMeasures.query(at: tick, source: source, in: scope.partID) else { return nil }
            return attributeTimeline.clef(atTick: query.tick, partID: scope.partID, staffNumber: sourceStaff, atSource: query.source)
        }
        self.init(
            clefs: Dictionary(uniqueKeysWithValues: attributeTimeline.displayStaffScopes.keys.compactMap { staff in
                clef(for: staff).map { (staff, $0.clef) }
            }),
            keySignatures: attributeTimeline.displayStaffScopes.compactMapValues { scope -> ScoreKeySignature? in
                guard let query = writtenMeasures.query(at: tick, source: source, in: scope.partID) else { return nil }
                return attributeTimeline.keySignature(atTick: query.tick, partID: scope.partID, staffNumber: scope.staff,
                    atSource: query.source)?.signature
            },
            meters: attributeTimeline.displayStaffScopes.compactMapValues { scope -> ScoreMeter? in
                guard let query = writtenMeasures.query(at: tick, source: source, in: scope.partID) else { return nil }
                return attributeTimeline.meter(atTick: query.tick, partID: scope.partID, staffNumber: scope.staff, atSource: query.source)
            }
        )
        self.attributeTimeline = attributeTimeline
    }

    func resolved(atTick tick: Int, atSource source: ScoreSourceLocation?,
                  writtenMeasures: GrandStaffWrittenMeasureLayout = .init()) -> Self {
        attributeTimeline.map { .init(attributeTimeline: $0, atTick: tick, atSource: source, writtenMeasures: writtenMeasures) } ?? self
    }

}

struct GrandStaffNotationItem: Equatable, Identifiable {
    var id: String {
        occurrenceID
    }

    let occurrenceID: String
    let staffNumber: Int
    let voice: Int
    let hand: ScoreHand
    let tick: Int
    let xPosition: Double
    let staffStep: Int
    let displayedAccidental: GrandStaffAccidental?
    let highlightedHands: Set<ScoreHand>
    let fingerings: [ScoreWrittenFingering]
    let noteType: ScoreNoteType
    var noteheadInk: GrandStaffNoteheadInk?
    var noteheadParenthesized: Bool = false
    var noteheadBracketed: Bool = false
    var noteheadARGB: UInt32? = nil
    let chordID: String?
    let noteheadXOffset: Double
    let accidentalLayout: GrandStaffAccidentalLayout?
    let augmentationDots: [GrandStaffAugmentationDot]
    let beamID: String?
    let durationTicks: Int
    let isGrace: Bool
    let noteSize: ScoreNoteSize
    var musicSize: GrandStaffNoteMusicSize = .init()
    let articulations: [ScoreArticulationAppearance]
    let dotCount: Int
    var sourceLocation: ScoreSourceLocation? = nil

    var isHighlighted: Bool { !highlightedHands.isEmpty }

    var noteheadGlyphToken: GrandStaffGlyphToken? { noteheadInk?.glyphToken }

    func glyphScale(metrics: GrandStaffEngravingMetrics) -> Double {
        musicSize.headScale(size: noteSize, metrics: metrics)
    }

    func noteheadBounds(metrics: GrandStaffEngravingMetrics) -> GrandStaffGlyphBounds? {
        noteheadInk?.bounds(metrics: metrics.withMusicSizeRatio(musicSize.headOverride), staffStep: staffStep, noteSize: noteSize, enclosures: noteheadEnclosures)
    }

    /// Extents for the stable viewport, not additional written pitches.
    func measuredHeadStaffSteps(metrics: GrandStaffEngravingMetrics,
                                dimensions: GrandStaffStaffGeometry.Dimensions = .standard) -> [Int] {
        guard let ink = noteheadInk, let bounds = noteheadBounds(metrics: metrics) else { return [] }
        switch ink {
        case .text, .measuredGlyph: break
        default: guard metrics.musicSizeRatio != 1 || musicSize.headOverride != nil else { return [] }
        }
        let scale = glyphScale(metrics: metrics) * dimensions.inkScale
        let baseline = dimensions.baseline(staffStep)
        return dimensions.staffSteps(lower: baseline + bounds.minY * scale, upper: baseline + bounds.maxY * scale)
    }

    var noteheadEnclosures: [GrandStaffGlyphEnclosure] {
        (noteheadParenthesized ? [.noteheadParentheses] : [])
            + (noteheadBracketed ? [.accidentalBrackets] : [])
    }

    func horizontalInkExtents(metrics: GrandStaffEngravingMetrics) -> (left: Double, right: Double) {
        let scale = glyphScale(metrics: metrics)
        let noteheadBounds = self.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
        let noteheadCenter = noteheadXOffset * metrics.noteheadColumnWidth * scale
        var minX = noteheadCenter + noteheadBounds.minX * scale
        var maxX = noteheadCenter + noteheadBounds.maxX * scale
        if let bounds = accidentalLayout?.bounds {
            minX = min(minX, bounds.minX)
            maxX = max(maxX, bounds.maxX)
        }
        for dot in augmentationDots {
            guard let bounds = dot.inkBounds(metrics: metrics) else { continue }
            minX = min(minX, bounds.minX)
            maxX = max(maxX, bounds.maxX)
        }
        return (max(0, -minX), max(0, maxX))
    }

    var articulationGlyphTokens: [GrandStaffGlyphToken] {
        articulations.compactMap { appearance in
            guard appearance.isPrintObjectVisible, let shape = appearance.writtenArticulation else { return nil }
            return shape.glyphToken(placement: appearance.resolvedPlacement(voice: voice))
        }
    }
}
