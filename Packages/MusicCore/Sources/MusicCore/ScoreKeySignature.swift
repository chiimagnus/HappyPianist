/// Persistent written key state. Cancellation belongs to the transition event,
/// not to the inherited key that is displayed at a system header.
public struct ScoreKeySignature: Equatable, Sendable {
    public let fifths: Int
    public let modeToken: String?
    public let attributes: [String: String]

    public init(fifths: Int, modeToken: String? = nil, attributes: [String: String] = [:]) {
        self.fifths = fifths
        self.modeToken = modeToken
        self.attributes = attributes
    }

    public var isPrintObjectVisible: Bool { attributes["print-object"] != "no" }
}

public struct ScoreKeyCancellation: Equatable, Sendable {
    public let fifths: Int
    public let locationToken: String?

    public init(fifths: Int, locationToken: String? = nil) {
        self.fifths = fifths
        self.locationToken = locationToken
    }
}
