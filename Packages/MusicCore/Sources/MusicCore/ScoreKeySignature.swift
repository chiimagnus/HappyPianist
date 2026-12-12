/// One written key-signature element's numbered octave override.
/// The source's optional cancel token distinguishes a declaration on the
/// new key from one on the one-time cancellation.
public struct ScoreKeyOctave: Equatable, Sendable {
    public let number: Int
    public let octave: Int
    public let cancelToken: String?

    public init(number: Int, octave: Int, cancelToken: String? = nil) {
        self.number = number
        self.octave = octave
        self.cancelToken = cancelToken
    }
}

/// One ordered non-traditional key element: the chromatic fact is independent
/// of an explicitly requested accidental glyph.
public struct ScoreKeyAlteration: Equatable, Sendable {
    public let step: String
    public let alter: Double
    public let accidentalToken: String?
    public let smuflName: String?

    public init(step: String, alter: Double, accidentalToken: String? = nil, smuflName: String? = nil) {
        self.step = step
        self.alter = alter
        self.accidentalToken = accidentalToken
        self.smuflName = smuflName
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
    public let attributes: [String: String]
    public let octaves: [ScoreKeyOctave]
    public let editorial: ScoreEditorial?

    public init(fifths: Int, modeToken: String? = nil, attributes: [String: String] = [:],
                octaves: [ScoreKeyOctave] = [], editorial: ScoreEditorial? = nil) {
        self.editorial = editorial
        content = .traditional(fifths: fifths, modeToken: modeToken)
        self.attributes = attributes
        self.octaves = octaves
    }

    public init(alterations: [ScoreKeyAlteration], attributes: [String: String] = [:],
                octaves: [ScoreKeyOctave] = [], editorial: ScoreEditorial? = nil) {
        self.editorial = editorial
        content = .nonTraditional(alterations)
        self.attributes = attributes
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

    public var isPrintObjectVisible: Bool { attributes["print-object"] != "no" }
}

public struct ScoreKeyCancellation: Equatable, Sendable {
    public let fifths: Int
    public let locationToken: String?
    public let octaves: [ScoreKeyOctave]

    public init(fifths: Int, locationToken: String? = nil, octaves: [ScoreKeyOctave] = []) {
        self.fifths = fifths
        self.locationToken = locationToken
        self.octaves = octaves
    }
}
