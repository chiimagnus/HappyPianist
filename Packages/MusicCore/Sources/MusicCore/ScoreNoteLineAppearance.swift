/// Line style is a written source fact, not an instruction to synthesize pitches.
public enum ScoreWrittenLineType: String, CaseIterable, Equatable, Sendable {
    case solid, dashed, dotted, wavy
}

/// SMuFL 1.3 multi-segment line names allowed by MusicXML 4.0.
public enum ScoreNoteLineGlyph: String, CaseIterable, Equatable, Sendable {
    case wiggleTrillFastest
    case wiggleTrillFasterStill
    case wiggleTrillFaster
    case wiggleTrillFast
    case wiggleTrill
    case wiggleTrillSlow
    case wiggleTrillSlower
    case wiggleTrillSlowerStill
    case wiggleTrillSlowest
    case wiggleArpeggiatoUp
    case wiggleArpeggiatoDown
    case wiggleArpeggiatoUpSwash
    case wiggleArpeggiatoDownSwash
    case wiggleArpeggiatoUpArrow
    case wiggleArpeggiatoDownArrow
    case wiggleGlissando
    case wiggleVibrato
    case wiggleVibratoWide
    case guitarVibratoStroke
    case guitarWideVibratoStroke
    case wiggleWavyNarrow
    case wiggleWavy
    case wiggleWavyWide
    case wiggleSquareWaveNarrow
    case wiggleSquareWave
    case wiggleSquareWaveWide
    case wiggleSawtoothNarrow
    case wiggleSawtooth
    case wiggleSawtoothWide
    case wiggleGlissandoGroup1
    case wiggleGlissandoGroup2
    case wiggleGlissandoGroup3
    case wiggleCircularConstant
    case wiggleCircularConstantFlipped
    case wiggleCircularConstantLarge
    case wiggleCircularConstantFlippedLarge
    case wiggleCircularStart
    case wiggleCircularLargest
    case wiggleCircularLargerStill
    case wiggleCircularLarger
    case wiggleCircularLarge
    case wiggleCircular
    case wiggleCircularSmall
    case wiggleCircularEnd
    case wiggleVibratoStart
    case wiggleVibratoSmallestFastest
    case wiggleVibratoSmallestFasterStill
    case wiggleVibratoSmallestFaster
    case wiggleVibratoSmallestFast
    case wiggleVibratoSmallestSlow
    case wiggleVibratoSmallestSlower
    case wiggleVibratoSmallestSlowest
    case wiggleVibratoSmallFastest
    case wiggleVibratoSmallFasterStill
    case wiggleVibratoSmallFaster
    case wiggleVibratoSmallFast
    case wiggleVibratoSmallSlow
    case wiggleVibratoSmallSlower
    case wiggleVibratoSmallSlowest
    case wiggleVibratoMediumFastest
    case wiggleVibratoMediumFasterStill
    case wiggleVibratoMediumFaster
    case wiggleVibratoMediumFast
    case wiggleVibratoMediumSlow
    case wiggleVIbratoMediumSlower
    case wiggleVibratoMediumSlowest
    case wiggleVibratoLargeFastest
    case wiggleVibratoLargeFasterStill
    case wiggleVibratoLargeFaster
    case wiggleVibratoLargeFast
    case wiggleVibratoLargeSlow
    case wiggleVibratoLargeSlower
    case wiggleVibratoLargeSlowest
    case wiggleVibratoLargestFastest
    case wiggleVibratoLargestFasterStill
    case wiggleVibratoLargestFaster
    case wiggleVibratoLargestFast
    case wiggleVibratoLargestSlow
    case wiggleVIbratoLargestSlower
    case wiggleVibratoLargestSlowest
    case wiggleRandom1
    case wiggleRandom2
    case wiggleRandom3
    case wiggleRandom4

    /// End and start strokes are finite caps rather than repeated tiles.
    public var isCap: Bool {
        switch self {
        case .wiggleArpeggiatoUpSwash, .wiggleArpeggiatoDownSwash,
             .wiggleArpeggiatoUpArrow, .wiggleArpeggiatoDownArrow,
             .wiggleCircularStart, .wiggleCircularEnd, .wiggleVibratoStart:
            true
        default: false
        }
    }
}

extension ScorePerformanceNotation {
    /// Unknown names and illegal line types remain diagnosable without
    /// pretending to have rendered a different explicit glyph.
    public var hasSupportedNoteLineAppearance: Bool {
        guard noteLineKind != nil else { return false }
        if let token = attributes["line-type"], ScoreWrittenLineType(rawValue: token) == nil {
            return false
        }
        if let name = attributes["smufl"], ScoreNoteLineGlyph(rawValue: name) == nil {
            return false
        }
        return true
    }
}
