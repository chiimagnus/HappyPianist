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
    let alter: Double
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
}

struct GrandStaffNotationChord: Equatable, Identifiable {
    let id: String
    let tick: Int
    let xPosition: Double
    let itemIDs: [String]
    let stem: GrandStaffNotationStem
    let noteType: ScoreNoteType
    let noteSize: ScoreNoteSize
    var hasGraceSlash = false
    var singleTremolos: [GrandStaffSingleTremolo] = []
    var doubleTremoloStrokes: Int = 0
    var oppositeStem: GrandStaffNotationStem? = nil

    func stem(on placement: GrandStaffNotationPlacement) -> GrandStaffNotationStem? {
        guard placement == .above || placement == .below else { return nil }
        let direction: GrandStaffStemDirection = placement == .below ? .down : .up
        if stem.isVisible, stem.direction == direction { return stem }
        return oppositeStem?.direction == direction ? oppositeStem : nil
    }

    func writtenStemHorizontalBounds(metrics: GrandStaffEngravingMetrics) -> ClosedRange<Double>? {
        let scale = metrics.noteheadColumnWidth * metrics.glyphScale(size: noteSize)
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
    let durationTicks: Int
    let augmentationDots: [GrandStaffAugmentationDot]
    let isMeasureRest: Bool
    let isHighlighted: Bool
    let staffStep: Int
    let noteSize: ScoreNoteSize
    var isBodyVisible = true
    var stemlets: [GrandStaffRestStemlet] = []
    var argb: UInt32? = nil

    var dotCount: Int { augmentationDots.count }

    var glyphToken: GrandStaffGlyphToken? {
        isBodyVisible ? anchorGlyphToken : nil
    }

    var anchorGlyphToken: GrandStaffGlyphToken? {
        Self.anchorGlyphToken(noteType: noteType, staffStep: staffStep)
    }

    static func anchorGlyphToken(noteType: ScoreNoteType, staffStep: Int) -> GrandStaffGlyphToken {
        if staffStep < 0 || staffStep > 8 {
            switch noteType {
            case .breve: return .restDoubleWholeLegerLine
            case .whole: return .restWholeLegerLine
            case .half: return .restHalfLegerLine
            default: break
            }
        }
        return noteType.grandStaffRestGlyphToken
    }

    func horizontalInkExtents(metrics: GrandStaffEngravingMetrics) -> (left: Double, right: Double) {
        let bounds = anchorGlyphToken.flatMap(metrics.bounds) ?? metrics.noteheadViewportBounds
        let scale = metrics.glyphScale(size: noteSize)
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
    var placementToken: String? { appearance.placementToken }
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
    var placementToken: String? { appearance.placementToken }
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
    let bracketToken: String?
    let placementToken: String?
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
    let staffNumber: Int?
    let appearance: GrandStaffBarlineAppearance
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
}

enum GrandStaffNotationPlacement: Equatable {
    case above
    case below
    case left

    static func vertical(sourceToken: String?, voice: Int) -> Self {
        switch sourceToken?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "above": .above
        case "below": .below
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
    let arpeggioInk: GrandStaffArpeggioInk?
    let nonArpeggiateInk: GrandStaffNonArpeggiateInk?
    let pointInk: GrandStaffPointInk?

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
        pointInk: GrandStaffPointInk? = nil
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
    }

    var glyphToken: GrandStaffGlyphToken? {
        switch kind {
        case .pedalStart: .keyboardPedalPed
        case .pedalStop, .pedalChange: .keyboardPedalUp
        case .fermata:
            if let fermataAppearance { fermataAppearance.glyphToken(placement: placement) }
            else { placement == .above ? .fermataAbove : .fermataBelow }
        case .dynamic, .tempo, .text, .rehearsal, .symbol, .pedalContinue,
             .repeatForward, .repeatBackward,
             .endingStart, .endingStop, .endingDiscontinue:
            nil
        case let .articulation(token), let .arpeggio(token):
            token
        case let .ornament(ink): ink.glyphToken
        case .accidentalMark: nil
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
    let clefSignToken: String?
    let clefLine: Int?
    let clefOctaveChange: Int?
    let keySignature: ScoreKeySignature?
    let keyLayout: GrandStaffKeyLayout
    let barlineXPosition: Double?
    let meter: ScoreMeter?
    let meterInk: GrandStaffMeterInk.Placement?
    var timeSignatureText: String? { meter?.displayText }

    var clefGlyphToken: GrandStaffGlyphToken? {
        GrandStaffClefPlacement.glyphToken(signToken: clefSignToken, octaveChange: clefOctaveChange)
    }
}

public struct GrandStaffNotationContext: Equatable {
    let trebleClefSymbol: String
    let bassClefSymbol: String
    let trebleClefSignToken: String?
    let trebleClefLine: Int?
    let trebleClefOctaveChange: Int?
    let bassClefSignToken: String?
    let bassClefLine: Int?
    let bassClefOctaveChange: Int?
    let keySignatures: [Int: ScoreKeySignature]
    let meters: [Int: ScoreMeter]

    var trebleClefGlyphToken: GrandStaffGlyphToken? {
        trebleClefSymbol.isEmpty ? nil : GrandStaffClefPlacement.glyphToken(signToken: trebleClefSignToken, octaveChange: trebleClefOctaveChange)
    }

    var bassClefGlyphToken: GrandStaffGlyphToken? {
        bassClefSymbol.isEmpty ? nil : GrandStaffClefPlacement.glyphToken(signToken: bassClefSignToken, octaveChange: bassClefOctaveChange)
    }

    public init(
        trebleClefSymbol: String = GrandStaffGlyphToken.gClef.glyph,
        bassClefSymbol: String = GrandStaffGlyphToken.fClef.glyph,
        trebleClefSignToken: String? = "G",
        trebleClefLine: Int? = 2,
        trebleClefOctaveChange: Int? = nil,
        bassClefSignToken: String? = "F",
        bassClefLine: Int? = 4,
        bassClefOctaveChange: Int? = nil,
        keySignatures: [Int: ScoreKeySignature] = [:],
        meters: [Int: ScoreMeter] = [:]
    ) {
        self.trebleClefSymbol = trebleClefSymbol.isEmpty || GrandStaffClefPlacement.displayOctaveChange(trebleClefOctaveChange) == 0
            ? trebleClefSymbol
            : GrandStaffClefPlacement.glyphToken(signToken: trebleClefSignToken, octaveChange: trebleClefOctaveChange)?.glyph ?? trebleClefSymbol
        self.bassClefSymbol = bassClefSymbol.isEmpty || GrandStaffClefPlacement.displayOctaveChange(bassClefOctaveChange) == 0
            ? bassClefSymbol
            : GrandStaffClefPlacement.glyphToken(signToken: bassClefSignToken, octaveChange: bassClefOctaveChange)?.glyph ?? bassClefSymbol
        self.trebleClefSignToken = trebleClefSignToken
        self.trebleClefLine = trebleClefLine
        self.trebleClefOctaveChange = trebleClefOctaveChange
        self.bassClefSignToken = bassClefSignToken
        self.bassClefLine = bassClefLine
        self.bassClefOctaveChange = bassClefOctaveChange
        self.keySignatures = keySignatures
        self.meters = meters
    }

    func keyRun(staffNumber: Int) -> GrandStaffKeyLayout.Run? {
        guard let key = keySignatures[staffNumber], key.isPrintObjectVisible else { return nil }
        let lower = staffNumber >= 2
        let clef = GrandStaffClefPlacement(signToken: lower ? bassClefSignToken : trebleClefSignToken,
            line: lower ? bassClefLine : trebleClefLine, staffNumber: staffNumber,
            octaveChange: lower ? bassClefOctaveChange : trebleClefOctaveChange)
        let run = GrandStaffKeyLayout.Run.make(signature: key, clef: clef)
        guard !run.glyphs.isEmpty else { return nil }
        let position = GrandStaffWrittenPosition(key.attributes)
        return run.placed(at: position?.x(automatic: 0, origin: 0) ?? 0,
            verticalOffset: run.verticalOffset(for: position))
    }

    /// Projects the prepared score's current attributes for both practice and recital.
    public init(attributeTimeline: ScoreAttributeTimeline, atTick tick: Int) {
        func clef(for staff: Int) -> ScoreClefEvent? {
            guard let scope = attributeTimeline.displayStaffScopes[staff], let sourceStaff = scope.staff else { return nil }
            return attributeTimeline.clef(atTick: tick, partID: scope.partID, staffNumber: sourceStaff)
        }
        let treble = clef(for: 1)
        let bass = clef(for: 2)
        self.init(
            trebleClefSymbol: treble?.clef.isPrintObjectVisible == false ? "" : GrandStaffClefPlacement.glyphToken(signToken: treble?.signToken, octaveChange: treble?.octaveChange)?.glyph ?? GrandStaffGlyphToken.gClef.glyph,
            bassClefSymbol: bass?.clef.isPrintObjectVisible == false ? "" : GrandStaffClefPlacement.glyphToken(signToken: bass?.signToken, octaveChange: bass?.octaveChange)?.glyph ?? GrandStaffGlyphToken.fClef.glyph,
            trebleClefSignToken: treble?.signToken,
            trebleClefLine: treble?.line,
            trebleClefOctaveChange: treble?.octaveChange,
            bassClefSignToken: bass?.signToken,
            bassClefLine: bass?.line,
            bassClefOctaveChange: bass?.octaveChange,
            keySignatures: attributeTimeline.displayStaffScopes.compactMapValues { scope in
                attributeTimeline.keySignature(atTick: tick, partID: scope.partID, staffNumber: scope.staff)?.signature
            },
            meters: attributeTimeline.displayStaffScopes.compactMapValues { scope in
                attributeTimeline.meter(atTick: tick, partID: scope.partID, staffNumber: scope.staff)
            }
        )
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
    let isHighlighted: Bool
    let fingerings: [ScoreFingering]
    let noteType: ScoreNoteType
    var noteheadInk: GrandStaffNoteheadInk?
    var noteheadParenthesized: Bool = false
    var noteheadARGB: UInt32? = nil
    let chordID: String?
    let noteheadXOffset: Double
    let accidentalLayout: GrandStaffAccidentalLayout?
    let augmentationDots: [GrandStaffAugmentationDot]
    let beamID: String?
    let durationTicks: Int
    let isGrace: Bool
    let noteSize: ScoreNoteSize
    let articulations: [ScoreArticulationAppearance]
    let dotCount: Int

    var noteheadGlyphToken: GrandStaffGlyphToken? { noteheadInk?.glyphToken }

    func noteheadBounds(metrics: GrandStaffEngravingMetrics) -> GrandStaffGlyphBounds? {
        noteheadInk?.bounds(metrics: metrics, staffStep: staffStep, noteSize: noteSize, enclosures: noteheadEnclosures)
    }

    /// Extents for the stable viewport, not additional written pitches.
    func textInkStaffSteps(metrics: GrandStaffEngravingMetrics) -> [Int] {
        guard case .text = noteheadInk, let bounds = noteheadBounds(metrics: metrics) else { return [] }
        let scale = 2 * metrics.glyphScale(size: noteSize)
        return [floor(Double(staffStep) + bounds.minY * scale),
                ceil(Double(staffStep) + bounds.maxY * scale)].compactMap { Int(exactly: $0) }
    }

    var noteheadEnclosures: [GrandStaffGlyphEnclosure] {
        noteheadParenthesized ? [.noteheadParentheses] : []
    }

    func horizontalInkExtents(metrics: GrandStaffEngravingMetrics) -> (left: Double, right: Double) {
        let scale = metrics.glyphScale(size: noteSize)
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
