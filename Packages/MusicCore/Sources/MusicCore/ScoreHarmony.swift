/// Format-neutral chord analysis and author-specified display choices.
public struct ScoreHarmony: Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable { case a = "A", b = "B", c = "C", d = "D", e = "E", f = "F", g = "G" }
    public enum Arrangement: String, CaseIterable, Sendable { case horizontal, vertical, diagonal }
    public enum AnalysisType: String, CaseIterable, Sendable { case explicit, implied, alternate }
    public enum Kind: String, CaseIterable, Sendable {
        case major, minor, augmented, diminished, dominant
        case majorSeventh = "major-seventh", minorSeventh = "minor-seventh"
        case diminishedSeventh = "diminished-seventh", augmentedSeventh = "augmented-seventh"
        case halfDiminished = "half-diminished", majorMinor = "major-minor"
        case majorSixth = "major-sixth", minorSixth = "minor-sixth"
        case dominantNinth = "dominant-ninth", majorNinth = "major-ninth", minorNinth = "minor-ninth"
        case dominant11th = "dominant-11th", major11th = "major-11th", minor11th = "minor-11th"
        case dominant13th = "dominant-13th", major13th = "major-13th", minor13th = "minor-13th"
        case suspendedSecond = "suspended-second", suspendedFourth = "suspended-fourth"
        case neapolitan = "Neapolitan", italian = "Italian", french = "French", german = "German"
        case pedal, power, tristan = "Tristan", other, none
    }
    public enum Symbol: String, CaseIterable, Sendable {
        case major, minor, augmented, diminished, halfDiminished = "half-diminished"
    }
    public enum DegreeType: String, CaseIterable, Sendable { case add, alter, subtract }
    public enum AlterationLocation: String, Sendable { case left, right }
    public enum Mode: String, Sendable {
        case major, minor, naturalMinor = "natural minor", melodicMinor = "melodic minor", harmonicMinor = "harmonic minor"
    }

    public struct Text: Equatable, Sendable {
        public let text: String
        public let style: ScoreWrittenStyle
        public init(_ text: String, style: ScoreWrittenStyle = .init()) { self.text = text; self.style = style }
    }

    public struct Alteration: Equatable, Sendable {
        public let semitones: Double?
        public let location: AlterationLocation?
        public let isPrintObjectVisible: Bool?
        public let style: ScoreWrittenStyle
        public let hasUnsupportedDeclaration: Bool
        public init(semitones: Double?, location: AlterationLocation? = nil, isPrintObjectVisible: Bool? = nil,
                    style: ScoreWrittenStyle = .init(), hasUnsupportedDeclaration: Bool = false) {
            self.semitones = semitones; self.location = location
            self.isPrintObjectVisible = isPrintObjectVisible; self.style = style
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
    }

    public struct Pitch: Equatable, Sendable {
        public let step: Step?
        public let text: String?
        public let style: ScoreWrittenStyle
        public let alteration: Alteration?
        public init(step: Step?, text: String? = nil, style: ScoreWrittenStyle = .init(), alteration: Alteration? = nil) {
            self.step = step; self.text = text; self.style = style; self.alteration = alteration
        }
    }

    public struct Key: Equatable, Sendable {
        public let fifths: Int?
        public let mode: Mode?
        public let isPrintObjectVisible: Bool?
        public let hasUnsupportedDeclaration: Bool
        public init(fifths: Int?, mode: Mode?, isPrintObjectVisible: Bool? = nil, hasUnsupportedDeclaration: Bool = false) {
            self.fifths = fifths; self.mode = mode; self.isPrintObjectVisible = isPrintObjectVisible
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
    }

    public struct Numeral: Equatable, Sendable {
        public let value: Int?
        public let text: String?
        public let style: ScoreWrittenStyle
        public let alteration: Alteration?
        public let key: Key?
        public init(value: Int?, text: String? = nil, style: ScoreWrittenStyle = .init(),
                    alteration: Alteration? = nil, key: Key? = nil) {
            self.value = value; self.text = text; self.style = style; self.alteration = alteration; self.key = key
        }
    }

    public enum Base: Equatable, Sendable { case root(Pitch), numeral(Numeral), function(Text) }

    public struct Inversion: Equatable, Sendable {
        public let value: Int?
        public let text: String?
        public let style: ScoreWrittenStyle
        public init(value: Int?, text: String? = nil, style: ScoreWrittenStyle = .init()) {
            self.value = value; self.text = text; self.style = style
        }
    }

    public struct Bass: Equatable, Sendable {
        public let pitch: Pitch
        public let separator: Text?
        public let arrangement: Arrangement?
        public let hasUnsupportedDeclaration: Bool
        public init(pitch: Pitch, separator: Text? = nil, arrangement: Arrangement? = nil,
                    hasUnsupportedDeclaration: Bool = false) {
            self.pitch = pitch; self.separator = separator; self.arrangement = arrangement
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
    }

    public struct Degree: Equatable, Sendable {
        public let value: Int?
        public let valueText: String?
        public let symbol: Symbol?
        public let valueStyle: ScoreWrittenStyle
        public let alteration: Double?
        public let plusMinus: Bool?
        public let alterationStyle: ScoreWrittenStyle
        public let type: DegreeType?
        public let typeText: String?
        public let typeStyle: ScoreWrittenStyle
        public let isPrintObjectVisible: Bool?
        public let hasUnsupportedDeclaration: Bool
        public init(value: Int?, valueText: String? = nil, symbol: Symbol? = nil,
                    valueStyle: ScoreWrittenStyle = .init(), alteration: Double?, plusMinus: Bool? = nil,
                    alterationStyle: ScoreWrittenStyle = .init(), type: DegreeType?, typeText: String? = nil,
                    typeStyle: ScoreWrittenStyle = .init(), isPrintObjectVisible: Bool? = nil,
                    hasUnsupportedDeclaration: Bool = false) {
            self.value = value; self.valueText = valueText; self.symbol = symbol; self.valueStyle = valueStyle
            self.alteration = alteration; self.plusMinus = plusMinus; self.alterationStyle = alterationStyle
            self.type = type; self.typeText = typeText; self.typeStyle = typeStyle
            self.isPrintObjectVisible = isPrintObjectVisible; self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
    }

    public struct Chord: Equatable, Sendable {
        public let base: Base?
        public let kind: Kind?
        public let kindText: String?
        public let kindStyle: ScoreWrittenStyle
        public let useSymbols: Bool?
        public let stackDegrees: Bool?
        public let parenthesesDegrees: Bool?
        public let bracketDegrees: Bool?
        public let inversion: Inversion?
        public let bass: Bass?
        public let degrees: [Degree]
        public let hasUnsupportedDeclaration: Bool
        public init(base: Base?, kind: Kind?, kindText: String? = nil, kindStyle: ScoreWrittenStyle = .init(),
                    useSymbols: Bool? = nil, stackDegrees: Bool? = nil, parenthesesDegrees: Bool? = nil,
                    bracketDegrees: Bool? = nil, inversion: Inversion? = nil, bass: Bass? = nil,
                    degrees: [Degree] = [], hasUnsupportedDeclaration: Bool = false) {
            self.base = base; self.kind = kind; self.kindText = kindText; self.kindStyle = kindStyle
            self.useSymbols = useSymbols; self.stackDegrees = stackDegrees
            self.parenthesesDegrees = parenthesesDegrees; self.bracketDegrees = bracketDegrees
            self.inversion = inversion; self.bass = bass; self.degrees = degrees
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
    }

    public let isPrintObjectVisible: Bool?
    public let hasUnsupportedVisibility: Bool
    public let effectiveKeySignature: ScoreKeySignature?
    public let isPositionResolved: Bool
    public let chords: [Chord]
    public let arrangement: Arrangement?
    public let analysisType: AnalysisType?
    public let hasUnsupportedDeclaration: Bool
    public init(chords: [Chord], isPrintObjectVisible: Bool? = nil, hasUnsupportedVisibility: Bool = false,
                effectiveKeySignature: ScoreKeySignature? = nil, isPositionResolved: Bool = true, arrangement: Arrangement? = nil, analysisType: AnalysisType? = nil,
                hasUnsupportedDeclaration: Bool = false) {
        self.isPrintObjectVisible = isPrintObjectVisible; self.hasUnsupportedVisibility = hasUnsupportedVisibility
        self.effectiveKeySignature = effectiveKeySignature; self.isPositionResolved = isPositionResolved
        self.chords = chords; self.arrangement = arrangement; self.analysisType = analysisType
        self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
    }

}
