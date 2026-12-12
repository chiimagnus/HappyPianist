/// Score-wide written engraving preferences. Numeric distances use global
/// staff spaces; sizes are ratios of ordinary notation. No performance facts.
public struct ScoreEngravingDefaults: Equatable, Sendable {
    public struct LyricStyle: Equatable, Sendable {
        public let verse: ScoreWrittenLyric.Verse
        public let attributes: [String: String]

        public init(verse: ScoreWrittenLyric.Verse, attributes: [String: String]) {
            self.verse = verse
            self.attributes = attributes
        }
    }

    public let lineWidths: [String: Double]
    public let noteSizes: [String: Double]
    public let distances: [String: Double]
    public let glyphs: [String: String]
    public let wordFont: [String: String]
    public let musicFont: [String: String]
    public let lyricStyles: [LyricStyle]

    public init(lineWidths: [String: Double] = [:], noteSizes: [String: Double] = [:],
                distances: [String: Double] = [:], glyphs: [String: String] = [:],
                wordFont: [String: String] = [:], musicFont: [String: String] = [:],
                lyricStyles: [LyricStyle] = []) {
        self.lineWidths = lineWidths
        self.noteSizes = noteSizes
        self.distances = distances
        self.glyphs = glyphs
        self.wordFont = wordFont
        self.musicFont = musicFont
        self.lyricStyles = lyricStyles
    }
}
