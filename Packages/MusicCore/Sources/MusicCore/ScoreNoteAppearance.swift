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

    public init?(sourceToken: String?) {
        guard let sourceToken else { self = .normal; return }
        self.init(rawValue: sourceToken.trimmingCharacters(in: .whitespacesAndNewlines))
    }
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

    public init(sourceToken: String?, alter: Double) {
        if let sourceToken {
            let token = sourceToken.trimmingCharacters(in: .whitespacesAndNewlines)
            self = token == "double-flat" ? .doubleFlat : Self(rawValue: token) ?? .unsupported
            return
        }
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
    public let stepToken: String?
    public let octaveToken: String?

    public init(stepToken: String?, octaveToken: String?) {
        self.stepToken = stepToken
        self.octaveToken = octaveToken
    }

    public var step: String? {
        guard let stepToken, ["C", "D", "E", "F", "G", "A", "B"].contains(stepToken) else { return nil }
        return stepToken
    }

    public var octave: Int? {
        guard let octaveToken, let value = Int(octaveToken), (0...9).contains(value) else { return nil }
        return value
    }

    public var isValid: Bool { step != nil && octave != nil }
}

public enum ScoreNoteSize: String, Equatable, Sendable, CaseIterable {
    case full
    case cue
    case graceCue = "grace-cue"
    case large
    /// Contextual grace size, not a legal MusicXML type/@size token.
    case grace

    public static var writtenSizes: [Self] { [.full, .cue, .graceCue, .large] }

    public init?(writtenToken: String) {
        guard let size = Self(rawValue: writtenToken), size != .grace else { return nil }
        self = size
    }
}

/// Raw appearance values are retained even when a renderer cannot interpret them.
/// These facts do not enter the performance plan's Codable pitch contract.
public struct ScoreNoteAppearance: Equatable, Sendable {
    public let noteAttributes: [String: String]
    /// One dictionary per written augmentation dot, in source order.
    public let dotAttributes: [[String: String]]
    public let stemAttributes: [String: String]
    public let noteheadAttributes: [String: String]
    public let noteheadTextRuns: [ScoreNoteheadTextRun]
    public let lyrics: [ScoreWrittenLyric]
    public let accidentalAttributes: [String: String]
    public let restDisplayPosition: ScoreRestDisplayPosition?
    public let noteTypeSizeToken: String?
    public let nonArpeggiates: [ScoreNonArpeggiate]
    public let articulationAppearances: [ScoreArticulationAppearance]
    public let fingeringAppearances: [ScoreFingeringSourceID: ScoreFingeringAppearance]
    public let editorial: ScoreEditorial?
    public let notationEditorial: [Int: ScoreEditorial]

    public func isReferenceNotation(_ ordinal: Int?) -> Bool {
        editorial?.isReference == true
            || ordinal.flatMap { notationEditorial[$0] }?.isReference == true
    }

    public init(
        noteheadAttributes: [String: String] = [:],
        noteheadTextRuns: [ScoreNoteheadTextRun] = [],
        accidentalAttributes: [String: String] = [:],
        restDisplayPosition: ScoreRestDisplayPosition? = nil,
        noteTypeSizeToken: String? = nil,
        nonArpeggiates: [ScoreNonArpeggiate] = [],
        fingeringAppearances: [ScoreFingeringSourceID: ScoreFingeringAppearance] = [:],
        articulationAppearances: [ScoreArticulationAppearance] = [],
        noteAttributes: [String: String] = [:],
        dotAttributes: [[String: String]] = [],
        stemAttributes: [String: String] = [:],
        lyrics: [ScoreWrittenLyric] = [],
        editorial: ScoreEditorial? = nil,
        notationEditorial: [Int: ScoreEditorial] = [:]
    ) {
        self.noteAttributes = noteAttributes
        self.dotAttributes = dotAttributes
        self.stemAttributes = stemAttributes
        self.noteheadAttributes = noteheadAttributes
        self.noteheadTextRuns = noteheadTextRuns
        self.lyrics = lyrics
        self.accidentalAttributes = accidentalAttributes
        self.restDisplayPosition = restDisplayPosition
        self.noteTypeSizeToken = noteTypeSizeToken
        self.nonArpeggiates = nonArpeggiates
        self.fingeringAppearances = fingeringAppearances
        self.articulationAppearances = articulationAppearances
        self.editorial = editorial
        self.notationEditorial = notationEditorial
    }

    /// Component visibility inherits the body's visibility only when undeclared.
    public func printsDots(isObjectVisible: Bool) -> Bool {
        printsComponent("print-dot", isObjectVisible: isObjectVisible)
    }

    public func printsLyrics(isObjectVisible: Bool) -> Bool {
        printsComponent("print-lyric", isObjectVisible: isObjectVisible)
    }

    public func printsLedgerLines(isObjectVisible: Bool) -> Bool {
        printsComponent("print-leger", isObjectVisible: isObjectVisible)
    }

    /// Used by layout only when the note body and its dots are not printed.
    public var reservesInvisibleSpacing: Bool { noteAttributes["print-spacing"] != "no" }

    private func printsComponent(_ attribute: String, isObjectVisible: Bool) -> Bool {
        switch noteAttributes[attribute] {
        case "yes": true
        case "no": false
        default: isObjectVisible
        }
    }

    /// An explicit size overrides the contextual default, independently of sound.
    public func effectiveSize(isGrace: Bool, isCue: Bool) -> ScoreNoteSize {
        if let token = noteTypeSizeToken, let size = ScoreNoteSize(writtenToken: token) {
            return size == .cue && isGrace ? .grace : size
        }
        if let token = editorial?.displayAttributes["size"], let size = ScoreNoteSize(writtenToken: token) {
            return size == .cue && isGrace ? .grace : size
        }
        if isGrace && isCue { return .graceCue }
        if isGrace { return .grace }
        return isCue ? .cue : .full
    }

    public var filled: Bool? {
        switch noteheadAttributes["filled"] {
        case "yes": true
        case "no": false
        default: nil
        }
    }

    public var noteheadParenthesized: Bool {
        (noteheadAttributes["parentheses"] ?? editorial?.displayAttributes["parentheses"]) == "yes"
    }
    public var noteheadBracketed: Bool { editorial?.displayAttributes["bracket"] == "yes" }
    public var accidentalParenthesized: Bool { accidentalAttributes["parentheses"] == "yes" }
    public var accidentalBracketed: Bool { accidentalAttributes["bracket"] == "yes" }
    public var noteheadSMuFLName: String? { noteheadAttributes["smufl"] }
}
