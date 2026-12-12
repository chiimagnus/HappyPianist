/// Score-wide written engraving preferences. Numeric distances use global
/// staff spaces; sizes are ratios of ordinary notation. No performance facts.
public struct ScoreEngravingDefaults: Equatable, Sendable {
    public enum LineRole: Equatable, Hashable, Sendable {
        case staff, stem, wedge, beam, ledger, lightBarline, heavyBarline
        case bracket, enclosure, ending, lyricExtension, tupletBracket, octaveShift, dashes, pedal
        case tieMiddle, tieTip, slurMiddle, slurTip
    }
    public enum DistanceRole: Equatable, Hashable, Sendable { case beam, hyphen }
    public enum GlyphRole: Equatable, Hashable, Sendable {
        case fClef, cClef, gClefOctaveBelow, quarterRest
        case octave(size: Int, direction: ScoreWrittenPointMark.OctaveDirection)
        case octaveContinuation(size: Int)
    }

    public struct LyricStyle: Equatable, Sendable {
        public let verse: ScoreWrittenLyric.Verse
        public let style: ScoreWrittenStyle

        public init(verse: ScoreWrittenLyric.Verse, style: ScoreWrittenStyle) {
            self.verse = verse
            self.style = style
        }
    }

    public let lineWidths: [LineRole: Double]
    public let noteSizes: [ScoreNoteSize: Double]
    public let distances: [DistanceRole: Double]
    public let glyphs: [GlyphRole: String]
    public let wordFont: ScoreWrittenStyle
    public let musicFont: ScoreWrittenStyle
    public let lyricStyles: [LyricStyle]

    public init(lineWidths: [LineRole: Double] = [:], noteSizes: [ScoreNoteSize: Double] = [:],
                distances: [DistanceRole: Double] = [:], glyphs: [GlyphRole: String] = [:],
                wordFont: ScoreWrittenStyle = .init(), musicFont: ScoreWrittenStyle = .init(),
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
