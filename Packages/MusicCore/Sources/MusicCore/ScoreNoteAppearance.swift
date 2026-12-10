import Foundation

/// Written symbols are separate from playable pitch and duration.
public enum ScoreNoteheadShape: String, CaseIterable, Sendable {
    case normal
    case none
    case diamond
    case square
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
}

/// Raw appearance values are retained even when a renderer cannot interpret them.
/// These facts do not enter the performance plan's Codable pitch contract.
public struct ScoreNoteAppearance: Equatable, Sendable {
    public let filledToken: String?
    public let noteheadParenthesesToken: String?
    public let cautionaryToken: String?
    public let editorialToken: String?
    public let accidentalParenthesesToken: String?
    public let accidentalBracketToken: String?
    public let restDisplayPosition: ScoreRestDisplayPosition?
    public let noteTypeSizeToken: String?
    public let nonArpeggiates: [ScoreNonArpeggiate]
    public let articulationAppearances: [ScoreArticulationAppearance]
    public let fingeringAppearances: [ScoreFingeringSourceID: ScoreFingeringAppearance]

    public init(
        filledToken: String? = nil,
        noteheadParenthesesToken: String? = nil,
        cautionaryToken: String? = nil,
        editorialToken: String? = nil,
        accidentalParenthesesToken: String? = nil,
        accidentalBracketToken: String? = nil,
        restDisplayPosition: ScoreRestDisplayPosition? = nil,
        noteTypeSizeToken: String? = nil,
        nonArpeggiates: [ScoreNonArpeggiate] = [],
        fingeringAppearances: [ScoreFingeringSourceID: ScoreFingeringAppearance] = [:],
        articulationAppearances: [ScoreArticulationAppearance] = []
    ) {
        self.filledToken = filledToken
        self.noteheadParenthesesToken = noteheadParenthesesToken
        self.cautionaryToken = cautionaryToken
        self.editorialToken = editorialToken
        self.accidentalParenthesesToken = accidentalParenthesesToken
        self.accidentalBracketToken = accidentalBracketToken
        self.restDisplayPosition = restDisplayPosition
        self.noteTypeSizeToken = noteTypeSizeToken
        self.nonArpeggiates = nonArpeggiates
        self.fingeringAppearances = fingeringAppearances
        self.articulationAppearances = articulationAppearances
    }

    /// An explicit size overrides the contextual default, independently of sound.
    public func effectiveSize(isGrace: Bool, isCue: Bool) -> ScoreNoteSize {
        if let token = noteTypeSizeToken, let size = ScoreNoteSize(rawValue: token) { return size }
        if isGrace && isCue { return .graceCue }
        return isGrace || isCue ? .cue : .full
    }

    public var filled: Bool? {
        switch filledToken {
        case "yes": true
        case "no": false
        default: nil
        }
    }

    public var noteheadParenthesized: Bool { noteheadParenthesesToken == "yes" }
    public var accidentalParenthesized: Bool { accidentalParenthesesToken == "yes" }
    public var accidentalBracketed: Bool { accidentalBracketToken == "yes" }
}
