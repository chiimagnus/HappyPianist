/// Score-wide written engraving preferences. Numeric distances use global
/// staff spaces; sizes are ratios of ordinary notation. No performance facts.
public struct ScoreEngravingDefaults: Equatable, Sendable {
    public let lineWidths: [String: Double]
    public let noteSizes: [String: Double]
    public let distances: [String: Double]
    public let glyphs: [String: String]
    public let wordFont: [String: String]
    public let musicFont: [String: String]

    public init(lineWidths: [String: Double] = [:], noteSizes: [String: Double] = [:],
                distances: [String: Double] = [:], glyphs: [String: String] = [:],
                wordFont: [String: String] = [:], musicFont: [String: String] = [:]) {
        self.lineWidths = lineWidths
        self.noteSizes = noteSizes
        self.distances = distances
        self.glyphs = glyphs
        self.wordFont = wordFont
        self.musicFont = musicFont
    }
}
