/// Source-authored technique; it never changes keyboard fingering or playback.
public enum ScoreTechnicalSign: Equatable, Sendable {
    case fingernails, snapPizzicato, openString
    /// Canonical positive decimal digits, independent of an instrument's number of strings.
    case stringNumber(String)
    case stopped(smuflName: String?)
    case open(smuflName: String?)
    case halfMuted(smuflName: String?)
}

/// A written harmonic sign. Its pitch role never rewrites the sounding note.
public struct ScoreHarmonic: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case natural, artificial }
    public enum Pitch: Equatable, Sendable { case base, touching, sounding }
    public let kind: Kind?
    public let pitch: Pitch?
    public init(kind: Kind? = nil, pitch: Pitch? = nil) { self.kind = kind; self.pitch = pitch }
}

public struct ScoreTechnicalArrow: Equatable, Sendable {
    public enum Direction: CaseIterable, Equatable, Sendable {
        case left, up, right, down, northwest, northeast, southeast, southwest
        case leftRight, upDown, northwestSoutheast, northeastSouthwest, other
    }
    public enum Style: CaseIterable, Equatable, Sendable { case single, double, filled, hollow, paired, combined, other }
    public enum Rotation: Equatable, Sendable { case clockwise, anticlockwise }
    public enum Shape: Equatable, Sendable {
        case linear(direction: Direction, style: Style?, headOnly: Bool)
        case circular(Rotation)
    }
    public let shape: Shape
    public let smuflName: String?
    public init(shape: Shape, smuflName: String? = nil) { self.shape = shape; self.smuflName = smuflName }
}

public struct ScorePrincipalVoice: Equatable, Sendable {
    public enum Role: Equatable, Sendable { case start, stop }
    public enum Symbol: Equatable, Sendable { case hauptstimme, nebenstimme, plain, none }
    public let role: Role
    public let symbol: Symbol
    public let analysis: String
    public init(role: Role, symbol: Symbol, analysis: String = "") {
        self.role = role; self.symbol = symbol; self.analysis = analysis
    }
}

public enum ScoreStaffDivide: Equatable, Sendable { case up, down, upDown }
