import Foundation

/// Written symbols are separate from playable pitch and duration.
public enum ScoreNoteheadShape: String, CaseIterable, Sendable {
    case normal
    case none
    case diamond
    case square
    case rectangle
    case cluster
    case x
    case cross
    case circleX = "circle-x"
    case triangle
    case invertedTriangle = "inverted triangle"
    case leftTriangle = "left triangle"
    case circled
    case slashed
    case backSlashed = "back slashed"
    case arrowUp = "arrow up"
    case arrowDown = "arrow down"
    case slash
    case circleDot = "circle dot"
    case shapeDo = "do"
    case shapeRe = "re"
    case shapeMi = "mi"
    case shapeFa = "fa"
    case shapeFaUp = "fa up"
    case shapeSo = "so"
    case shapeLa = "la"
    case shapeTi = "ti"
}

public enum ScoreAccidentalKind: String, CaseIterable, Sendable {
    case sharp, flat, natural
    case doubleSharp = "double-sharp"
    case sharpSharp = "sharp-sharp"
    case doubleFlat = "flat-flat"
    case tripleSharp = "triple-sharp"
    case tripleFlat = "triple-flat"
    case naturalSharp = "natural-sharp"
    case naturalFlat = "natural-flat"
    case quarterSharp = "quarter-sharp"
    case quarterFlat = "quarter-flat"
    case threeQuarterSharp = "three-quarters-sharp"
    case threeQuarterFlat = "three-quarters-flat"
    case sharpUp = "sharp-up"
    case sharpDown = "sharp-down"
    case flatUp = "flat-up"
    case flatDown = "flat-down"
    case naturalUp = "natural-up"
    case naturalDown = "natural-down"
    case doubleSharpUp = "double-sharp-up"
    case doubleSharpDown = "double-sharp-down"
    case doubleFlatUp = "flat-flat-up"
    case doubleFlatDown = "flat-flat-down"
    case arrowUp = "arrow-up"
    case arrowDown = "arrow-down"
    case slashQuarterSharp = "slash-quarter-sharp"
    case slashSharp = "slash-sharp"
    case slashFlat = "slash-flat"
    case doubleSlashFlat = "double-slash-flat"
    case sharp1 = "sharp-1"
    case sharp2 = "sharp-2"
    case sharp3 = "sharp-3"
    case sharp5 = "sharp-5"
    case flat1 = "flat-1"
    case flat2 = "flat-2"
    case flat3 = "flat-3"
    case flat4 = "flat-4"
    case sori, koron
    case unsupported

    public init(alter: Double) {
        self = switch alter {
        case -3: .tripleFlat
        case -2: .doubleFlat
        case -1.5: .threeQuarterFlat
        case -1: .flat
        case -0.5: .quarterFlat
        case 0: .natural
        case 0.5: .quarterSharp
        case 1: .sharp
        case 1.5: .threeQuarterSharp
        case 2: .doubleSharp
        case 3: .tripleSharp
        default: .unsupported
        }
    }
}

/// A rest has a written staff position but no sounding pitch.
public struct ScoreRestDisplayPosition: Equatable, Sendable {
    public let step: String?
    public let octave: Int?

    public init(step: String?, octave: Int?) {
        self.step = step
        self.octave = octave
    }

    public var isValid: Bool { step != nil && octave != nil }
}

public enum ScoreNoteSize: String, Equatable, Hashable, Sendable, CaseIterable {
    case full
    case cue
    case graceCue = "grace-cue"
    case large
    case grace

}

/// An explicit unsupported symbol must not silently become an inferred one.
public enum ScoreExplicitAccidental: Equatable, Sendable {
    case absent
    case symbol(ScoreWrittenAccidental)
    case unsupported
}

/// Runtime notation appearance is separate from the persisted pitch contract.
public struct ScoreNoteAppearance: Equatable, Sendable {
    public let noteStyle: ScoreWrittenStyle
    public let dotStyles: [ScoreWrittenStyle]
    public let stemStyle: ScoreWrittenStyle
    public let noteheadStyle: ScoreWrittenStyle
    public let notehead: ScoreWrittenNotehead?
    public let noteheadTextRuns: [ScoreNoteheadTextRun]
    public let lyrics: [ScoreWrittenLyric]
    public let accidentalStyle: ScoreWrittenStyle
    public let accidental: ScoreExplicitAccidental
    public let restDisplayPosition: ScoreRestDisplayPosition?
    public let noteTypeSize: ScoreNoteSize?
    public let nonArpeggiates: [ScoreNonArpeggiate]
    public let articulationAppearances: [ScoreArticulationAppearance]
    public let editorial: ScoreEditorial?
    public let notationEditorial: [Int: ScoreEditorial]
    public let printDots: Bool?
    public let printLyrics: Bool?
    public let printLedgerLines: Bool?
    public let reservesInvisibleSpacing: Bool
    public let filled: Bool?
    public let explicitNoteheadParentheses: Bool?
    public let accidentalParenthesized: Bool
    public let accidentalBracketed: Bool

    public func isReferenceNotation(_ ordinal: Int?) -> Bool {
        editorial?.isReference == true
            || ordinal.flatMap { notationEditorial[$0] }?.isReference == true
    }

    public init(
        notehead: ScoreWrittenNotehead? = .shape(.normal),
        noteheadStyle: ScoreWrittenStyle = .init(),
        noteheadTextRuns: [ScoreNoteheadTextRun] = [],
        accidental: ScoreExplicitAccidental = .absent,
        accidentalStyle: ScoreWrittenStyle = .init(),
        restDisplayPosition: ScoreRestDisplayPosition? = nil,
        noteTypeSize: ScoreNoteSize? = nil,
        nonArpeggiates: [ScoreNonArpeggiate] = [],
        articulationAppearances: [ScoreArticulationAppearance] = [],
        noteStyle: ScoreWrittenStyle = .init(),
        dotStyles: [ScoreWrittenStyle] = [],
        stemStyle: ScoreWrittenStyle = .init(),
        lyrics: [ScoreWrittenLyric] = [],
        editorial: ScoreEditorial? = nil,
        notationEditorial: [Int: ScoreEditorial] = [:],
        printDots: Bool? = nil, printLyrics: Bool? = nil, printLedgerLines: Bool? = nil,
        reservesInvisibleSpacing: Bool = true, filled: Bool? = nil,
        noteheadParenthesized: Bool? = nil,
        accidentalParenthesized: Bool = false, accidentalBracketed: Bool = false
    ) {
        self.noteStyle = noteStyle
        self.dotStyles = dotStyles
        self.stemStyle = stemStyle
        self.noteheadStyle = noteheadStyle
        self.notehead = notehead
        self.noteheadTextRuns = noteheadTextRuns
        self.lyrics = lyrics
        self.accidentalStyle = accidentalStyle
        self.accidental = accidental
        self.restDisplayPosition = restDisplayPosition
        self.noteTypeSize = noteTypeSize
        self.nonArpeggiates = nonArpeggiates
        self.articulationAppearances = articulationAppearances
        self.editorial = editorial
        self.notationEditorial = notationEditorial
        self.printDots = printDots
        self.printLyrics = printLyrics
        self.printLedgerLines = printLedgerLines
        self.reservesInvisibleSpacing = reservesInvisibleSpacing
        self.filled = filled
        self.explicitNoteheadParentheses = noteheadParenthesized
        self.accidentalParenthesized = accidentalParenthesized
        self.accidentalBracketed = accidentalBracketed
    }

    public func printsDots(isObjectVisible: Bool) -> Bool { printDots ?? isObjectVisible }
    public func printsLyrics(isObjectVisible: Bool) -> Bool { printLyrics ?? isObjectVisible }
    public func printsLedgerLines(isObjectVisible: Bool) -> Bool { printLedgerLines ?? isObjectVisible }

    /// Explicit size overrides context, independently of sound.
    public func effectiveSize(isGrace: Bool, isCue: Bool) -> ScoreNoteSize {
        if let size = noteTypeSize ?? editorial?.display.size {
            return size == .cue && isGrace ? .grace : size
        }
        if isGrace && isCue { return .graceCue }
        if isGrace { return .grace }
        return isCue ? .cue : .full
    }

    public var noteheadParenthesized: Bool {
        explicitNoteheadParentheses ?? editorial?.display.parenthesized ?? false
    }
    public var noteheadBracketed: Bool { editorial?.display.bracketed == true }
}
