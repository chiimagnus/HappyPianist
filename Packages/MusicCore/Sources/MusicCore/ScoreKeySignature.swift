/// One written key-signature element's numbered octave override.
public struct ScoreKeyOctave: Equatable, Sendable {
    public let number: Int
    public let octave: Int

    public init(number: Int, octave: Int) {
        self.number = number
        self.octave = octave
    }
}

/// One ordered non-traditional key element: the chromatic fact is independent
/// of an explicitly requested accidental glyph.
public struct ScoreKeyAlteration: Equatable, Sendable {
    public let step: String
    public let alter: Double
    /// Opaque provenance used only in the existing key-event identity.
    public let accidentalToken: String?
    public let smuflName: String?
    public let accidental: ScoreExplicitAccidental
    /// An unsupported source declaration can coexist with an explicitly usable glyph.
    /// Source adapters supply this fact; opaque provenance is not interpreted here.
    public let hasUnsupportedAccidentalDeclaration: Bool

    public init(step: String, alter: Double, accidentalToken: String? = nil, smuflName: String? = nil,
                accidental: ScoreExplicitAccidental = .absent,
                hasUnsupportedAccidentalDeclaration: Bool = false) {
        self.step = step
        self.alter = alter
        self.accidentalToken = accidentalToken
        self.smuflName = smuflName
        self.accidental = accidental
        self.hasUnsupportedAccidentalDeclaration = hasUnsupportedAccidentalDeclaration
    }
}

/// Persistent written key state. Cancellation belongs to the transition event,
/// not to the inherited key that is displayed at a system header.
public struct ScoreKeySignature: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case traditional(fifths: Int, modeToken: String?)
        case nonTraditional([ScoreKeyAlteration])
    }

    public let content: Content
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool
    public let octaves: [ScoreKeyOctave]
    public let editorial: ScoreEditorial?

    public init(fifths: Int, modeToken: String? = nil, style: ScoreWrittenStyle = .init(), isPrintObjectVisible: Bool = true,
                octaves: [ScoreKeyOctave] = [], editorial: ScoreEditorial? = nil) {
        self.editorial = editorial
        content = .traditional(fifths: fifths, modeToken: modeToken)
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
        self.octaves = octaves
    }

    public init(alterations: [ScoreKeyAlteration], style: ScoreWrittenStyle = .init(), isPrintObjectVisible: Bool = true,
                octaves: [ScoreKeyOctave] = [], editorial: ScoreEditorial? = nil) {
        self.editorial = editorial
        content = .nonTraditional(alterations)
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
        self.octaves = octaves
    }

    public var fifths: Int? {
        guard case let .traditional(fifths, _) = content else { return nil }
        return fifths
    }

    public var modeToken: String? {
        guard case let .traditional(_, mode) = content else { return nil }
        return mode
    }

    public static func traditionalSteps(sharps: Bool) -> [String] {
        sharps ? ["F", "C", "G", "D", "A", "E", "B"] : ["B", "E", "A", "D", "G", "C", "F"]
    }

    public var alterations: [ScoreKeyAlteration] {
        switch content {
        case let .traditional(fifths, _):
            let count = abs(min(7, max(-7, fifths)))
            return Self.traditionalSteps(sharps: fifths >= 0).prefix(count).map {
                .init(step: $0, alter: fifths >= 0 ? 1 : -1)
            }
        case let .nonTraditional(alterations):
            return alterations
        }
    }

    /// Key-octave only specifies where a symbol is written. It does not
    /// establish a sounding octave scope. Conflicting alterations of the
    /// same step are ambiguous; do not suppress the note's own accidental.
    public func alteration(forStep step: String) -> Double? {
        switch content {
        case let .traditional(fifths, _):
            let count = abs(min(7, max(-7, fifths)))
            return Self.traditionalSteps(sharps: fifths >= 0).prefix(count).contains(step.uppercased())
                ? (fifths >= 0 ? 1 : -1) : 0
        case let .nonTraditional(alterations):
            let matches = alterations.filter { $0.step == step.uppercased() }
            guard let first = matches.first else { return 0 }
            return matches.allSatisfy { $0.alter == first.alter } ? first.alter : nil
        }
    }

}

public struct ScoreKeyCancellation: Equatable, Sendable {
    public enum Location: String, Equatable, Sendable { case beforeBarline, before, after }
    public let fifths: Int
    public let location: Location?
    public let octaves: [ScoreKeyOctave]

    public init(fifths: Int, location: Location? = nil, octaves: [ScoreKeyOctave] = []) {
        self.fifths = fifths
        self.location = location
        self.octaves = octaves
    }
}
