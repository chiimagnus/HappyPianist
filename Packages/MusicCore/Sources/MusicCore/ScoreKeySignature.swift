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

/// Persistent written key state. Cancellation belongs to the transition event,
/// not to the inherited key that is displayed at a system header.
public struct ScoreKeySignature: Equatable, Sendable {
    public let fifths: Int
    public let modeToken: String?
    public let attributes: [String: String]
    public let octaves: [ScoreKeyOctave]

    public init(fifths: Int, modeToken: String? = nil, attributes: [String: String] = [:],
                octaves: [ScoreKeyOctave] = []) {
        self.fifths = fifths
        self.modeToken = modeToken
        self.attributes = attributes
        self.octaves = octaves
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
