import Foundation
import MusicCore

struct GrandStaffGlyphBounds: Equatable, Sendable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    var width: Double {
        maxX - minX
    }

    var height: Double {
        maxY - minY
    }
}

struct GrandStaffEngravingMetrics: Equatable, Sendable {
    let defaults: ScoreEngravingDefaults
    let physicalStaffSpacePoints: Double?
    let musicFontResolution: PianoNotationFont.Resolution
    private(set) var musicSizeRatio: Double

    /// Only the bundled face has verified catalog bounds and attachment anchors.
    /// A source family preference cannot select an unverified text or music face.
    var musicFontUsesFallback: Bool { musicFontResolution.usesFallback }

    func musicFont(local: ScoreWrittenStyle = .init()) -> PianoNotationFont.Resolution {
        local.isEmpty ? musicFontResolution : PianoNotationFont.resolve(defaults.musicFont.merging(local))
    }

    init(defaults: ScoreEngravingDefaults = .init(), millimeters: Double? = nil, tenths: Double? = nil) {
        self.defaults = defaults
        musicFontResolution = PianoNotationFont.resolve(defaults.musicFont)
        if let millimeters, let tenths, millimeters > 0, tenths > 0 {
            let points = millimeters * (72 / 25.4) * (10 / tenths)
            physicalStaffSpacePoints = points.isFinite && points > 0 ? points : nil
        } else {
            physicalStaffSpacePoints = nil
        }
        musicSizeRatio = 1
        musicSizeRatio = explicitMusicSizeRatio(defaults.musicFont.fontSize) ?? 1
    }

    init(printLayout: ScorePrintLayout) {
        self.init(defaults: printLayout.engraving, millimeters: printLayout.millimeters, tenths: printLayout.tenths)
    }

    /// Numeric written text sizes are points in the source score, not screen pixels.
    /// With no physical scale, the role's reference em is the automatic medium size.
    func wordFontRatio(_ token: ScoreFontSize?, referenceEmStaffSpaces: Double) -> Double {
        if let points = physicalStaffSpacePoints, case let .points(size) = token,
           size.isFinite, size >= 0, referenceEmStaffSpaces > 0 {
            let ratio = size / points / referenceEmStaffSpaces
            if ratio.isFinite, ratio >= 0 { return ratio }
        }
        return GrandStaffWrittenFontSize.ratio(token)
    }

    /// A full SMuFL em is four staff spaces. CSS sizes select a ratio to
    /// that automatic em; a numeric value denotes points in the written score.
    func explicitMusicSizeRatio(_ token: ScoreFontSize?) -> Double? {
        if let points = physicalStaffSpacePoints, case let .points(size) = token,
           size.isFinite, size >= 0 {
            let ratio = size / points / smuflEmSize
            return ratio.isFinite && ratio >= 0 ? ratio : nil
        }
        return GrandStaffWrittenFontSize.explicitRatio(token)
    }

    func musicFontRatio(_ token: ScoreFontSize?, inherited: Double? = nil) -> Double {
        explicitMusicSizeRatio(token) ?? inherited ?? musicSizeRatio
    }

    func withMusicSizeRatio(_ ratio: Double?) -> Self {
        guard let ratio, ratio != musicSizeRatio else { return self }
        var resolved = self
        resolved.musicSizeRatio = ratio
        return resolved
    }

    func lineWidth(_ type: ScoreEngravingDefaults.LineRole, fallback: Double) -> Double {
        guard let value = defaults.lineWidths[type], value.isFinite, value >= 0 else { return fallback }
        return value
    }

    func wordAttributes(_ local: ScoreWrittenStyle) -> ScoreWrittenStyle {
        defaults.wordFont.merging(local)
    }
    func lyricAttributes(_ verse: ScoreWrittenLyric.Verse, local: ScoreWrittenStyle) -> ScoreWrittenStyle {
        let matching = defaults.lyricStyles.enumerated().filter { _, style in
            (style.verse.number == nil || style.verse.number == verse.number)
                && (style.verse.name == nil || style.verse.name == verse.name)
        }.sorted { a, b in
            func specificity(_ style: ScoreEngravingDefaults.LyricStyle) -> Int {
                (style.verse.number == nil ? 0 : 1) + (style.verse.name == nil ? 0 : 1)
            }
            let x = specificity(a.element), y = specificity(b.element)
            return x == y ? a.offset < b.offset : x < y
        }
        return matching.reduce(ScoreWrittenStyle()) { $0.merging($1.element.style) }.merging(local)
    }

    // All values are expressed in staff spaces; the viewport applies the display scale once.
    let smuflEmSize = 4.0
    var staffLineThickness: Double { lineWidth(.staff, fallback: 0.13) }
    var stemThickness: Double { lineWidth(.stem, fallback: 0.12) }
    let ordinaryMarkScale = 0.72
    let markNoteGap = 1.15
    let markCollisionStride = 1.35
    let articulationStemClearance = 0.20
    var hairpinThickness: Double { lineWidth(.wedge, fallback: 0.16) }
    var beamThickness: Double { lineWidth(.beam, fallback: 0.50) }
    var beamSpacing: Double {
        beamThickness + (defaults.distances[.beam].flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0.25)
    }
    var ledgerLineThickness: Double { lineWidth(.ledger, fallback: 0.16) }
    let ledgerLineExtension = 0.40
    let defaultStemLength = 3.50
    let restStemletLength = 0.75
    let maximumBeamCount = 8
    let accidentalNoteheadGap = 0.25
    let accidentalColumnGap = 0.20
    let dotNoteheadGap = 0.35
    let dotSpacing = 0.55

    var noteheadViewportBounds: GrandStaffGlyphBounds {
        GrandStaffGlyphBounds(minX: -0.844, minY: -0.50, maxX: 0.844, maxY: 0.50)
    }

    let noteheadColumnWidth = 1.18

    func glyphScale(size: ScoreNoteSize) -> Double {
        glyphScale(size: size, musicSizeRatio: nil)
    }

    func glyphScale(size: ScoreNoteSize, musicSizeRatio: Double?) -> Double {
        noteSizeRatio(size) * (musicSizeRatio ?? self.musicSizeRatio)
    }

    func noteSizeRatio(_ size: ScoreNoteSize) -> Double {
        let fallback: Double = switch size {
        case .full: 1
        case .cue, .grace: 0.70
        case .graceCue: 0.50
        case .large: 1.25
        }
        guard size != .full, let value = defaults.noteSizes[size], value.isFinite, value >= 0 else { return fallback }
        return value
    }

    /// Minimum clearance from the stem endpoint's note center for a mark whose
    /// already-scaled horizontal ink intersects the stem on its outward side.
    func stemTipClearance(
        inkMinX: Double, inkMaxX: Double, placement: GrandStaffNotationPlacement,
        item: GrandStaffNotationItem, chord: GrandStaffNotationChord?,
        stemEndItem: GrandStaffNotationItem?, isBeamed: Bool,
        dimensions: GrandStaffStaffGeometry.Dimensions = .standard
    ) -> Double? {
        guard let chord, let stem = chord.stem(on: placement), chord.noteType.grandStaffHasStem,
              let end = stemEndItem, end.staffNumber == item.staffNumber
        else { return nil }
        let scale = dimensions.globalInk(chord.glyphScale(metrics: self))
        let stemX = stem.xOffset * noteheadColumnWidth * scale
        let halfStroke = dimensions.globalInk(stemThickness / 2)
        let horizontal = stem.written?.horizontalBounds(automatic: stemX, halfStroke: halfStroke)
            ?? (stemX - halfStroke)...(stemX + halfStroke)
        guard inkMinX <= horizontal.upperBound, inkMaxX >= horizontal.lowerBound else { return nil }
        let primary = stem.direction == chord.stem.direction
        let length = (primary ? chord.tremoloStemLength(beamed: isBeamed, metrics: self) : defaultStemLength) * scale
        guard let written = stem.written, written.position != nil else {
            return length + halfStroke + dimensions.globalInk(articulationStemClearance)
        }
        let sign = stem.direction == .up ? 1.0 : -1.0
        let center = dimensions.baseline(end.staffStep)
        let automatic = center + sign * length
        let tip = written.staffNumber == end.staffNumber || written.position?.defaultY == nil
            ? written.tipY(automatic: automatic, noteCenter: center, staffTop: dimensions.height, direction: stem.direction)
            : automatic
        let writtenLength = (tip - center) * sign
        let resolvedLength = isBeamed && primary ? max(dimensions.globalInk(2.6), writtenLength) : writtenLength
        return resolvedLength + halfStroke + dimensions.globalInk(articulationStemClearance)
    }

    /// Defaults apply to the written element's role, never to an explicitly
    /// named symbol. F/C variants keep the octave numeral as separate ink.
    static func clefAlternatives(for token: GrandStaffGlyphToken) -> (family: ScoreEngravingDefaults.GlyphRole, glyphs: [GrandStaffGlyphToken])? {
        switch token {
        case .fClef, .fClef15mb, .fClef8vb, .fClef8va, .fClef15ma:
            (.fClef, [.fClef, .fClefFrench, .fClef19thCentury, .fClefSmall])
        case .cClef, .cClef8vb:
            (.cClef, [.cClef, .cClefSquare, .cClefFrench, .cClefSmall, .cClefFrench20C])
        case .gClef8vb:
            (.gClefOctaveBelow, [.gClef8vb, .gClef8vbOld, .gClef8vbCClef])
        default: nil
        }
    }

    func glyph(for token: GrandStaffGlyphToken) -> GrandStaffGlyphToken {
        if token == .restQuarter {
            return selectedGlyph(family: .quarterRest, alternatives: [.restQuarter, .restQuarterOld, .restQuarterZ],
                                 fallback: token)
        }
        guard let family = Self.clefAlternatives(for: token) else { return token }
        return selectedGlyph(family: family.family, alternatives: family.glyphs, fallback: token)
    }

    func octaveGlyph(size: Int, direction: ScoreWrittenPointMark.OctaveDirection,
                     continuation: Bool) -> GrandStaffGlyphToken? {
        let alternatives: [GrandStaffGlyphToken]
        let neutral: GrandStaffGlyphToken
        switch (size, direction) {
        case (8, .down):
            alternatives = [.ottavaAlta, .ottava]; neutral = .ottava
        case (8, .up):
            alternatives = [.ottavaBassaVb, .ottavaBassa, .ottavaBassaBa, .octaveBassa, .ottava]; neutral = .ottava
        case (15, .down):
            alternatives = [.quindicesimaAlta, .quindicesima, .sedicesimaAlta, .sedicesima]; neutral = .quindicesima
        case (15, .up):
            alternatives = [.quindicesimaBassaMb, .quindicesimaBassa, .quindicesima,
                .sedicesimaBassaMb, .sedicesimaBassa, .sedicesima]; neutral = .quindicesima
        case (22, .down):
            alternatives = [.ventiduesimaAlta, .ventiduesima, .ventiquattresimaAlta, .ventiquattresima]; neutral = .ventiduesima
        case (22, .up):
            alternatives = [.ventiduesimaBassaMb, .ventiduesimaBassa, .ventiduesima,
                .ventiquattresimaBassaMb, .ventiquattresimaBassa, .ventiquattresima]; neutral = .ventiduesima
        default: return nil
        }
        let family: ScoreEngravingDefaults.GlyphRole = continuation ? .octaveContinuation(size: size)
            : .octave(size: size, direction: direction)
        return selectedGlyph(family: family, alternatives: alternatives,
                             fallback: continuation ? neutral : alternatives[0])
    }

    private func selectedGlyph(family: ScoreEngravingDefaults.GlyphRole, alternatives: [GrandStaffGlyphToken],
                               fallback: GrandStaffGlyphToken) -> GrandStaffGlyphToken {
        guard let name = defaults.glyphs[family], let alternate = GrandStaffGlyphToken(rawValue: name),
              alternatives.contains(alternate) else { return fallback }
        return alternate
    }

    private static let alternateRestBounds: [GrandStaffGlyphToken: GrandStaffGlyphBounds] = {
        Dictionary(uniqueKeysWithValues: [GrandStaffGlyphToken.restQuarterOld, .restQuarterZ].compactMap { token in
            let ink = GrandStaffWrittenTextInk.measure(token.glyph, attributes: .init(), musicFont: true, referenceEmStaffSpaces: 4)
            guard !ink.path.isEmpty else { return nil }
            let box = ink.path.boundingBoxOfPath
            return (token, .init(minX: box.minX - ink.advance / 2, minY: box.minY,
                                 maxX: box.maxX - ink.advance / 2, maxY: box.maxY))
        })
    }()

    func bounds(for token: GrandStaffGlyphToken) -> GrandStaffGlyphBounds? {
        let token = glyph(for: token)
        if token == .restQuarterOld || token == .restQuarterZ { return Self.alternateRestBounds[token] }
        return switch token {
        case .wiggleTrillFastest, .wiggleTrillFasterStill, .wiggleTrillFaster, .wiggleTrillFast, .wiggleTrill,
             .wiggleTrillSlow, .wiggleTrillSlower, .wiggleTrillSlowerStill, .wiggleTrillSlowest, .wiggleArpeggiatoUp,
             .wiggleArpeggiatoDown, .wiggleArpeggiatoUpSwash, .wiggleArpeggiatoDownSwash, .wiggleArpeggiatoUpArrow, .wiggleArpeggiatoDownArrow,
             .wiggleGlissando, .wiggleVibrato, .wiggleVibratoWide, .guitarVibratoStroke, .guitarWideVibratoStroke,
             .wiggleWavyNarrow, .wiggleWavy, .wiggleWavyWide, .wiggleSquareWaveNarrow, .wiggleSquareWave,
             .wiggleSquareWaveWide, .wiggleSawtoothNarrow, .wiggleSawtooth, .wiggleSawtoothWide, .wiggleGlissandoGroup1,
             .wiggleGlissandoGroup2, .wiggleGlissandoGroup3, .wiggleCircularConstant, .wiggleCircularConstantFlipped, .wiggleCircularConstantLarge,
             .wiggleCircularConstantFlippedLarge, .wiggleCircularStart, .wiggleCircularLargest, .wiggleCircularLargerStill, .wiggleCircularLarger,
             .wiggleCircularLarge, .wiggleCircular, .wiggleCircularSmall, .wiggleCircularEnd, .wiggleVibratoStart,
             .wiggleVibratoSmallestFastest, .wiggleVibratoSmallestFasterStill, .wiggleVibratoSmallestFaster, .wiggleVibratoSmallestFast, .wiggleVibratoSmallestSlow,
             .wiggleVibratoSmallestSlower, .wiggleVibratoSmallestSlowest, .wiggleVibratoSmallFastest, .wiggleVibratoSmallFasterStill, .wiggleVibratoSmallFaster,
             .wiggleVibratoSmallFast, .wiggleVibratoSmallSlow, .wiggleVibratoSmallSlower, .wiggleVibratoSmallSlowest, .wiggleVibratoMediumFastest,
             .wiggleVibratoMediumFasterStill, .wiggleVibratoMediumFaster, .wiggleVibratoMediumFast, .wiggleVibratoMediumSlow, .wiggleVIbratoMediumSlower,
             .wiggleVibratoMediumSlowest, .wiggleVibratoLargeFastest, .wiggleVibratoLargeFasterStill, .wiggleVibratoLargeFaster, .wiggleVibratoLargeFast,
             .wiggleVibratoLargeSlow, .wiggleVibratoLargeSlower, .wiggleVibratoLargeSlowest, .wiggleVibratoLargestFastest, .wiggleVibratoLargestFasterStill,
             .wiggleVibratoLargestFaster, .wiggleVibratoLargestFast, .wiggleVibratoLargestSlow, .wiggleVIbratoLargestSlower, .wiggleVibratoLargestSlowest,
             .wiggleRandom1, .wiggleRandom2, .wiggleRandom3, .wiggleRandom4:
            lineGlyphMetrics(for: token)?.bounds
        case .tremolo1:
            GrandStaffGlyphBounds(minX: -0.9, minY: -0.372, maxX: 0.3, maxY: 0.376)
        case .tremolo2:
            GrandStaffGlyphBounds(minX: -0.902, minY: -0.748, maxX: 0.298, maxY: 0.748)
        case .tremolo3:
            GrandStaffGlyphBounds(minX: -0.9, minY: -1.12, maxX: 0.3, maxY: 1.112)
        case .tremolo4:
            GrandStaffGlyphBounds(minX: -0.898, minY: -1.48, maxX: 0.302, maxY: 1.496)
        case .tremolo5:
            GrandStaffGlyphBounds(minX: -0.902, minY: -1.84, maxX: 0.302, maxY: 1.88)
        case .tremoloFingered1:
            GrandStaffGlyphBounds(minX: -0.9, minY: -0.372, maxX: 0.3, maxY: 0.376)
        case .tremoloFingered2:
            GrandStaffGlyphBounds(minX: -0.902, minY: -0.748, maxX: 0.298, maxY: 0.748)
        case .tremoloFingered3:
            GrandStaffGlyphBounds(minX: -0.9, minY: -1.12, maxX: 0.3, maxY: 1.112)
        case .tremoloFingered4:
            GrandStaffGlyphBounds(minX: -0.898, minY: -1.484, maxX: 0.302, maxY: 1.508)
        case .tremoloFingered5:
            GrandStaffGlyphBounds(minX: -0.902, minY: -1.856, maxX: 0.302, maxY: 1.868)
        case .buzzRoll:
            GrandStaffGlyphBounds(minX: -0.932, minY: -0.464, maxX: 0.312, maxY: 0.464)
        case .pendereckiTremolo:
            GrandStaffGlyphBounds(minX: -1.026, minY: -0.636, maxX: 0.342, maxY: 0.64)
        case .unmeasuredTremolo:
            GrandStaffGlyphBounds(minX: -0.956, minY: -1.312, maxX: 0.32, maxY: 1.312)
        case .unmeasuredTremoloSimple:
            GrandStaffGlyphBounds(minX: -1.148, minY: -1.164, maxX: 0.384, maxY: 1.164)
        case .tremoloDivisiDots2:
            GrandStaffGlyphBounds(minX: -0.5, minY: 0, maxX: 0.5, maxY: 0.4)
        case .tremoloDivisiDots3:
            GrandStaffGlyphBounds(minX: -0.8, minY: 0, maxX: 0.8, maxY: 0.4)
        case .tremoloDivisiDots4:
            GrandStaffGlyphBounds(minX: -1.1, minY: 0, maxX: 1.1, maxY: 0.4)
        case .tremoloDivisiDots6:
            GrandStaffGlyphBounds(minX: -0.8, minY: 0, maxX: 0.8, maxY: 1)
        case .stockhausenTremolo:
            GrandStaffGlyphBounds(minX: -0.898, minY: -0.584, maxX: 1.346, maxY: 0.372)
        case .oneHandedRollStevens:
            GrandStaffGlyphBounds(minX: -1.626, minY: 0, maxX: 0.542, maxY: 0.78)
        case .doubleLateralRollStevens:
            GrandStaffGlyphBounds(minX: -0.774, minY: 0, maxX: 0.258, maxY: 1.584)
        case .mensuralWhiteMaxima:
            GrandStaffGlyphBounds(minX: -1.25, minY: -3.548, maxX: 1.25, maxY: 0.684)
        case .mensuralWhiteLonga:
            GrandStaffGlyphBounds(minX: -0.65, minY: -3.548, maxX: 0.65, maxY: 0.684)
        case .noteheadDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.198, minY: -0.62, maxX: 1.198, maxY: 0.62)
        case .noteheadWhole:
            noteheadViewportBounds
        case .noteheadHalf, .noteheadBlack:
            GrandStaffGlyphBounds(minX: -0.59, minY: -0.50, maxX: 0.59, maxY: 0.50)
        case .augmentationDot, .repeatDot:
            GrandStaffGlyphBounds(minX: -0.20, minY: -0.20, maxX: 0.20, maxY: 0.20)
        case .accidentalFlat:
            GrandStaffGlyphBounds(minX: -0.452, minY: -0.70, maxX: 0.452, maxY: 1.756)
        case .accidentalNatural:
            GrandStaffGlyphBounds(minX: -0.336, minY: -1.34, maxX: 0.336, maxY: 1.364)
        case .accidentalSharp:
            GrandStaffGlyphBounds(minX: -0.498, minY: -1.392, maxX: 0.498, maxY: 1.40)
        case .accidentalDoubleSharp:
            GrandStaffGlyphBounds(minX: -0.500, minY: -0.50, maxX: 0.488, maxY: 0.508)
        case .accidentalDoubleFlat:
            GrandStaffGlyphBounds(minX: -0.826, minY: -0.70, maxX: 0.818, maxY: 1.748)
        case .restMaxima:
            GrandStaffGlyphBounds(minX: -0.762, minY: -0.996, maxX: 0.762, maxY: 1)
        case .restLonga:
            GrandStaffGlyphBounds(minX: -0.25, minY: -0.996, maxX: 0.25, maxY: 1)
        case .restDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.25, minY: 0, maxX: 0.25, maxY: 1)
        case .restWhole:
            GrandStaffGlyphBounds(minX: -0.564, minY: -0.54, maxX: 0.564, maxY: 0.036)
        case .restHalf:
            GrandStaffGlyphBounds(minX: -0.564, minY: -0.008, maxX: 0.564, maxY: 0.568)
        case .restQuarter:
            GrandStaffGlyphBounds(minX: -0.538, minY: -1.50, maxX: 0.538, maxY: 1.492)
        case .restEighth:
            GrandStaffGlyphBounds(minX: -0.494, minY: -1.004, maxX: 0.494, maxY: 0.696)
        case .restSixteenth:
            GrandStaffGlyphBounds(minX: -0.64, minY: -2.0, maxX: 0.64, maxY: 0.716)
        case .restThirtySecond:
            GrandStaffGlyphBounds(minX: -0.726, minY: -2.0, maxX: 0.726, maxY: 1.704)
        case .restSixtyFourth:
            GrandStaffGlyphBounds(minX: -0.78, minY: -2.0, maxX: 0.78, maxY: 2.70)
        case .restOneHundredTwentyEighth:
            GrandStaffGlyphBounds(minX: -0.82, minY: -2.0, maxX: 0.82, maxY: 3.70)
        case .restTwoHundredFiftySixth:
            GrandStaffGlyphBounds(minX: -1.082, minY: -4, maxX: 1.082, maxY: 2.784)
        case .restFiveHundredTwelfth:
            GrandStaffGlyphBounds(minX: -1.208, minY: -4, maxX: 1.208, maxY: 3.776)
        case .restOneThousandTwentyFourth:
            GrandStaffGlyphBounds(minX: -1.336, minY: -3.972, maxX: 1.336, maxY: 4.788)
        case .articulationAccentAbove:
            GrandStaffGlyphBounds(minX: -0.678, minY: 0.004, maxX: 0.678, maxY: 0.980)
        case .articulationAccentBelow:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.976, maxX: 0.678, maxY: 0.000)
        case .articulationStaccatoAbove:
            GrandStaffGlyphBounds(minX: -0.168, minY: 0.000, maxX: 0.168, maxY: 0.336)
        case .articulationStaccatoBelow:
            GrandStaffGlyphBounds(minX: -0.168, minY: -0.336, maxX: 0.168, maxY: 0.000)
        case .articulationTenutoAbove:
            GrandStaffGlyphBounds(minX: -0.680, minY: 0.000, maxX: 0.676, maxY: 0.192)
        case .articulationTenutoBelow:
            GrandStaffGlyphBounds(minX: -0.680, minY: -0.192, maxX: 0.676, maxY: 0.000)
        case .articulationStaccatissimoAbove:
            GrandStaffGlyphBounds(minX: -0.200, minY: -0.008, maxX: 0.196, maxY: 1.172)
        case .articulationStaccatissimoBelow:
            GrandStaffGlyphBounds(minX: -0.200, minY: -1.180, maxX: 0.196, maxY: 0.000)
        case .articulationStaccatissimoStrokeAbove:
            GrandStaffGlyphBounds(minX: -0.096, minY: 0.000, maxX: 0.096, maxY: 1.160)
        case .articulationStaccatissimoStrokeBelow:
            GrandStaffGlyphBounds(minX: -0.096, minY: -1.160, maxX: 0.096, maxY: 0.000)
        case .articulationMarcatoAbove:
            GrandStaffGlyphBounds(minX: -0.476, minY: -0.004, maxX: 0.468, maxY: 1.012)
        case .articulationMarcatoBelow:
            GrandStaffGlyphBounds(minX: -0.476, minY: -1.016, maxX: 0.468, maxY: 0.000)
        case .articulationTenutoStaccatoAbove:
            GrandStaffGlyphBounds(minX: -0.682, minY: 0.000, maxX: 0.674, maxY: 0.960)
        case .articulationTenutoStaccatoBelow:
            GrandStaffGlyphBounds(minX: -0.680, minY: -0.968, maxX: 0.676, maxY: 0.000)
        case .articulationStressAbove:
            GrandStaffGlyphBounds(minX: -0.470, minY: 0.020, maxX: 0.462, maxY: 0.948)
        case .articulationStressBelow:
            GrandStaffGlyphBounds(minX: -0.460, minY: -0.936, maxX: 0.468, maxY: 0.000)
        case .articulationUnstressAbove:
            GrandStaffGlyphBounds(minX: -0.764, minY: 0.000, maxX: 0.764, maxY: 0.828)
        case .articulationUnstressBelow:
            GrandStaffGlyphBounds(minX: -0.762, minY: -0.828, maxX: 0.766, maxY: 0.000)
        case .articulationSoftAccentAbove:
            GrandStaffGlyphBounds(minX: -1.416, minY: 0.004, maxX: 1.416, maxY: 0.980)
        case .articulationSoftAccentBelow:
            GrandStaffGlyphBounds(minX: -1.416, minY: -0.980, maxX: 1.416, maxY: -0.004)
        case .breathMarkComma:
            GrandStaffGlyphBounds(minX: -0.302, minY: 0.008, maxX: 0.302, maxY: 1.004)
        case .breathMarkTick:
            GrandStaffGlyphBounds(minX: -1.000, minY: 0.000, maxX: 1.000, maxY: 2.008)
        case .breathMarkUpbow:
            GrandStaffGlyphBounds(minX: -0.496, minY: 0.004, maxX: 0.496, maxY: 1.980)
        case .caesura:
            GrandStaffGlyphBounds(minX: -0.770, minY: -0.004, maxX: 0.766, maxY: 2.128)
        case .caesuraThick:
            GrandStaffGlyphBounds(minX: -1.326, minY: 0.000, maxX: 1.326, maxY: 2.128)
        case .caesuraShort:
            GrandStaffGlyphBounds(minX: -0.370, minY: 0.000, maxX: 0.374, maxY: 2.132)
        case .caesuraCurved:
            GrandStaffGlyphBounds(minX: -0.746, minY: 0.000, maxX: 0.746, maxY: 2.120)
        case .breathMarkSalzedo:
            GrandStaffGlyphBounds(minX: -1.050, minY: 0.008, maxX: 1.062, maxY: 1.732)
        case .caesuraSingleStroke:
            GrandStaffGlyphBounds(minX: -0.448, minY: -0.004, maxX: 0.448, maxY: 2.128)
        case .fermataAbove, .fermataBelow:
            GrandStaffGlyphBounds(minX: -1.21, minY: -0.658, maxX: 1.21, maxY: 0.658)
        case .fermataVeryShortAbove:
            GrandStaffGlyphBounds(minX: -1.470, minY: 0.000, maxX: 1.434, maxY: 1.796)
        case .fermataVeryShortBelow:
            GrandStaffGlyphBounds(minX: -1.470, minY: -1.796, maxX: 1.434, maxY: 0.000)
        case .fermataShortAbove:
            GrandStaffGlyphBounds(minX: -1.206, minY: 0.000, maxX: 1.210, maxY: 1.364)
        case .fermataShortBelow:
            GrandStaffGlyphBounds(minX: -1.206, minY: -1.364, maxX: 1.210, maxY: 0.000)
        case .fermataLongAbove:
            GrandStaffGlyphBounds(minX: -1.210, minY: -0.004, maxX: 1.202, maxY: 1.332)
        case .fermataLongBelow:
            GrandStaffGlyphBounds(minX: -1.210, minY: -1.332, maxX: 1.202, maxY: 0.004)
        case .fermataVeryLongAbove:
            GrandStaffGlyphBounds(minX: -1.432, minY: 0.000, maxX: 1.428, maxY: 1.632)
        case .fermataVeryLongBelow:
            GrandStaffGlyphBounds(minX: -1.432, minY: -1.632, maxX: 1.428, maxY: 0.000)
        case .fermataLongHenzeAbove:
            GrandStaffGlyphBounds(minX: -1.468, minY: 0.000, maxX: 1.472, maxY: 1.620)
        case .fermataLongHenzeBelow:
            GrandStaffGlyphBounds(minX: -1.468, minY: -1.620, maxX: 1.472, maxY: 0.000)
        case .fermataShortHenzeAbove:
            GrandStaffGlyphBounds(minX: -0.868, minY: 0.000, maxX: 0.868, maxY: 1.620)
        case .fermataShortHenzeBelow:
            GrandStaffGlyphBounds(minX: -0.868, minY: -1.620, maxX: 0.868, maxY: 0.000)
        case .curlewSign:
            GrandStaffGlyphBounds(minX: -1.404, minY: 0.000, maxX: 1.404, maxY: 0.792)
        case .ornamentTopLeftConvexStroke:
            GrandStaffGlyphBounds(minX: -0.566, minY: 0.084, maxX: 0.614, maxY: 1.552)
        case .ornamentBottomLeftConcaveStroke:
            GrandStaffGlyphBounds(minX: -0.226, minY: -1.468, maxX: 1.298, maxY: 0.980)
        case .ornamentZigZagLineNoRightEnd:
            GrandStaffGlyphBounds(minX: -0.732, minY: 0.000, maxX: 0.616, maxY: 0.980)
        case .ornamentZigZagLineWithRightEnd:
            GrandStaffGlyphBounds(minX: -0.930, minY: 0.000, maxX: 0.910, maxY: 0.980)
        case .ornamentMiddleVerticalStroke:
            GrandStaffGlyphBounds(minX: -0.058, minY: -0.244, maxX: 0.062, maxY: 1.324)
        case .ornamentTopRightConvexStroke:
            GrandStaffGlyphBounds(minX: -1.152, minY: 0.004, maxX: 0.868, maxY: 2.020)
        case .ornamentBottomRightConcaveStroke:
            GrandStaffGlyphBounds(minX: -0.770, minY: -0.880, maxX: 0.554, maxY: 0.972)
        case .ornamentTrill:
            GrandStaffGlyphBounds(minX: -1.042, minY: -0.040, maxX: 1.042, maxY: 1.560)
        case .ornamentTurn:
            GrandStaffGlyphBounds(minX: -0.920, minY: 0.000, maxX: 0.920, maxY: 0.872)
        case .ornamentTurnInverted:
            GrandStaffGlyphBounds(minX: -0.926, minY: 0.000, maxX: 0.914, maxY: 0.872)
        case .ornamentTurnSlash:
            GrandStaffGlyphBounds(minX: -0.920, minY: -0.360, maxX: 0.920, maxY: 1.224)
        case .ornamentTurnUp:
            GrandStaffGlyphBounds(minX: -0.436, minY: 0.000, maxX: 0.436, maxY: 1.840)
        case .ornamentTurnUpS:
            GrandStaffGlyphBounds(minX: -0.446, minY: 0.000, maxX: 0.426, maxY: 1.840)
        case .ornamentShortTrill:
            GrandStaffGlyphBounds(minX: -1.460, minY: 0.000, maxX: 1.440, maxY: 0.980)
        case .ornamentMordent:
            GrandStaffGlyphBounds(minX: -1.454, minY: -0.292, maxX: 1.458, maxY: 1.276)
        case .ornamentTremblement:
            GrandStaffGlyphBounds(minX: -1.966, minY: 0.000, maxX: 1.970, maxY: 0.976)
        case .ornamentHaydn:
            GrandStaffGlyphBounds(minX: -1.000, minY: -0.160, maxX: 0.996, maxY: 0.852)
        case .ornamentShake3:
            GrandStaffGlyphBounds(minX: -0.570, minY: -0.004, maxX: 0.558, maxY: 1.124)
        case .ornamentShakeMuffat1:
            GrandStaffGlyphBounds(minX: -0.438, minY: 0.256, maxX: 0.434, maxY: 1.892)
        case .ornamentSchleifer:
            GrandStaffGlyphBounds(minX: -2.286, minY: 0.000, maxX: 2.286, maxY: 2.640)
        case .ornamentPinceCouperin:
            GrandStaffGlyphBounds(minX: -1.172, minY: 0.000, maxX: 1.172, maxY: 1.884)
        case .ornamentTremblementCouperin:
            GrandStaffGlyphBounds(minX: -1.220, minY: 0.000, maxX: 1.220, maxY: 0.680)
        case .ornamentPrecompSlide:
            GrandStaffGlyphBounds(minX: -2.216, minY: 0.000, maxX: 2.216, maxY: 1.232)
        case .ornamentPrecompDescendingSlide:
            GrandStaffGlyphBounds(minX: -2.256, minY: -0.740, maxX: 2.260, maxY: 0.976)
        case .ornamentPrecompAppoggTrill:
            GrandStaffGlyphBounds(minX: -2.238, minY: 0.000, maxX: 2.238, maxY: 1.924)
        case .ornamentPrecompAppoggTrillSuffix:
            GrandStaffGlyphBounds(minX: -1.752, minY: 0.000, maxX: 1.752, maxY: 2.476)
        case .ornamentPrecompTurnTrillDAnglebert:
            GrandStaffGlyphBounds(minX: -2.990, minY: 0.000, maxX: 2.986, maxY: 2.040)
        case .ornamentPrecompSlideTrillDAnglebert:
            GrandStaffGlyphBounds(minX: -2.292, minY: -1.468, maxX: 2.300, maxY: 0.980)
        case .ornamentPrecompSlideTrillMarpurg:
            GrandStaffGlyphBounds(minX: -2.224, minY: -1.468, maxX: 2.224, maxY: 1.524)
        case .ornamentPrecompTurnTrillBach:
            GrandStaffGlyphBounds(minX: -2.946, minY: -0.248, maxX: 2.950, maxY: 1.380)
        case .ornamentPrecompSlideTrillBach:
            GrandStaffGlyphBounds(minX: -2.096, minY: -1.468, maxX: 2.096, maxY: 1.324)
        case .ornamentPrecompSlideTrillMuffat:
            GrandStaffGlyphBounds(minX: -2.804, minY: -0.788, maxX: 2.824, maxY: 2.016)
        case .ornamentPrecompSlideTrillSuffixMuffat:
            GrandStaffGlyphBounds(minX: -2.164, minY: -0.784, maxX: 2.164, maxY: 1.524)
        case .ornamentPrecompTrillSuffixDandrieu:
            GrandStaffGlyphBounds(minX: -1.898, minY: 0.000, maxX: 1.898, maxY: 1.524)
        case .ornamentPrecompPortDeVoixMordent:
            GrandStaffGlyphBounds(minX: -2.612, minY: -0.248, maxX: 2.608, maxY: 1.320)
        case .ornamentPrecompTrillWithMordent:
            GrandStaffGlyphBounds(minX: -1.980, minY: -0.248, maxX: 1.980, maxY: 1.332)
        case .ornamentPrecompCadence:
            GrandStaffGlyphBounds(minX: -2.212, minY: 0.000, maxX: 2.212, maxY: 1.164)
        case .ornamentPrecompCadenceWithTurn:
            GrandStaffGlyphBounds(minX: -2.212, minY: -0.248, maxX: 2.212, maxY: 1.332)
        case .ornamentPrecompDoubleCadenceLowerPrefix:
            GrandStaffGlyphBounds(minX: -2.738, minY: 0.000, maxX: 2.738, maxY: 1.164)
        case .ornamentPrecompCadenceUpperPrefix:
            GrandStaffGlyphBounds(minX: -2.026, minY: 0.000, maxX: 2.026, maxY: 0.988)
        case .ornamentPrecompCadenceUpperPrefixTurn:
            GrandStaffGlyphBounds(minX: -2.026, minY: -0.248, maxX: 2.026, maxY: 1.332)
        case .ornamentPrecompDoubleCadenceUpperPrefix:
            GrandStaffGlyphBounds(minX: -2.556, minY: 0.000, maxX: 2.556, maxY: 0.988)
        case .ornamentPrecompDoubleCadenceUpperPrefixTurn:
            GrandStaffGlyphBounds(minX: -2.554, minY: -0.248, maxX: 2.554, maxY: 1.332)
        case .ornamentPrecompMordentRelease:
            GrandStaffGlyphBounds(minX: -1.386, minY: 0.000, maxX: 1.386, maxY: 1.536)
        case .ornamentPrecompMordentUpperPrefix:
            GrandStaffGlyphBounds(minX: -2.446, minY: 0.000, maxX: 2.446, maxY: 1.564)
        case .ornamentPrecompInvertedMordentUpperPrefix:
            GrandStaffGlyphBounds(minX: -2.444, minY: -0.248, maxX: 2.444, maxY: 1.560)
        case .ornamentPrecompTrillLowerSuffix:
            GrandStaffGlyphBounds(minX: -1.718, minY: -0.888, maxX: 1.718, maxY: 0.984)
        case .restDoubleWholeLegerLine:
            GrandStaffGlyphBounds(minX: -0.588, minY: -0.100, maxX: 0.588, maxY: 1.056)
        case .restWholeLegerLine:
            GrandStaffGlyphBounds(minX: -1.032, minY: -0.540, maxX: 1.032, maxY: 0.080)
        case .restHalfLegerLine:
            GrandStaffGlyphBounds(minX: -1.032, minY: -0.052, maxX: 1.032, maxY: 0.568)
        case .graceNoteSlashStemUp:
            GrandStaffGlyphBounds(minX: -1.010, minY: 0, maxX: 1.010, maxY: 1.604)
        case .graceNoteSlashStemDown:
            GrandStaffGlyphBounds(minX: -1.010, minY: -1.604, maxX: 1.010, maxY: 0)
        case .arpeggiato:
            GrandStaffGlyphBounds(minX: 0, minY: 0.036, maxX: 0.486, maxY: 5.47)
        case .arpeggiatoUp, .arpeggiatoDown:
            GrandStaffGlyphBounds(minX: 0, minY: -0.016, maxX: 0.916, maxY: 6.044)
        case .keyboardPedalPed:
            GrandStaffGlyphBounds(minX: 0, minY: -0.032, maxX: 4.076, maxY: 2.22)
        case .keyboardPedalUp:
            GrandStaffGlyphBounds(minX: 0, minY: 0, maxX: 1.8, maxY: 1.8)
        case .noteheadDoubleWholeSquare:
            GrandStaffGlyphBounds(minX: -0.832, minY: -0.760, maxX: 0.832, maxY: 0.792)
        case .noteheadXOrnate:
            GrandStaffGlyphBounds(minX: -0.496, minY: -0.504, maxX: 0.492, maxY: 0.504)
        case .noteheadXOrnateEllipse:
            GrandStaffGlyphBounds(minX: -0.768, minY: -0.676, maxX: 0.764, maxY: 0.676)
        case .noteheadDoubleWholeWithX:
            GrandStaffGlyphBounds(minX: -1.194, minY: -0.616, maxX: 1.194, maxY: 0.616)
        case .noteheadWholeWithX:
            GrandStaffGlyphBounds(minX: -0.840, minY: -0.500, maxX: 0.840, maxY: 0.500)
        case .noteheadHalfWithX:
            GrandStaffGlyphBounds(minX: -0.588, minY: -0.500, maxX: 0.588, maxY: 0.500)
        case .noteheadVoidWithX:
            GrandStaffGlyphBounds(minX: -0.578, minY: -0.500, maxX: 0.578, maxY: 0.500)
        case .noteheadTriangleUpWhite:
            GrandStaffGlyphBounds(minX: -0.586, minY: -0.500, maxX: 0.586, maxY: 0.500)
        case .noteheadTriangleRightWhite:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.500, maxX: 0.678, maxY: 0.500)
        case .noteheadTriangleRightBlack:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.500, maxX: 0.678, maxY: 0.500)
        case .noteheadTriangleDownWhite:
            GrandStaffGlyphBounds(minX: -0.586, minY: -0.500, maxX: 0.586, maxY: 0.500)
        case .noteheadTriangleUpRightWhite:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.500, maxX: 0.678, maxY: 0.500)
        case .noteheadTriangleUpRightBlack:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.500, maxX: 0.678, maxY: 0.500)
        case .noteheadMoonWhite:
            GrandStaffGlyphBounds(minX: -0.630, minY: -0.500, maxX: 0.630, maxY: 0.500)
        case .noteheadMoonBlack:
            GrandStaffGlyphBounds(minX: -0.630, minY: -0.500, maxX: 0.630, maxY: 0.500)
        case .noteheadTriangleRoundDownWhite:
            GrandStaffGlyphBounds(minX: -0.556, minY: -0.500, maxX: 0.556, maxY: 0.500)
        case .noteheadTriangleRoundDownBlack:
            GrandStaffGlyphBounds(minX: -0.556, minY: -0.500, maxX: 0.556, maxY: 0.500)
        case .noteheadParenthesis:
            GrandStaffGlyphBounds(minX: -0.882, minY: -0.720, maxX: 0.882, maxY: 0.728)
        case .noteheadDiamondHalfWide:
            GrandStaffGlyphBounds(minX: -0.702, minY: -0.500, maxX: 0.702, maxY: 0.500)
        case .noteheadDiamondBlackWide:
            GrandStaffGlyphBounds(minX: -0.700, minY: -0.500, maxX: 0.700, maxY: 0.500)
        case .noteheadDiamondWhite:
            GrandStaffGlyphBounds(minX: -0.500, minY: -0.500, maxX: 0.500, maxY: 0.500)
        case .noteheadDiamondWhiteWide:
            GrandStaffGlyphBounds(minX: -0.700, minY: -0.500, maxX: 0.700, maxY: 0.500)
        case .noteheadDiamondDoubleWholeOld:
            GrandStaffGlyphBounds(minX: -0.900, minY: -0.620, maxX: 0.900, maxY: 0.620)
        case .noteheadDiamondWholeOld:
            GrandStaffGlyphBounds(minX: -0.586, minY: -0.500, maxX: 0.586, maxY: 0.500)
        case .noteheadDiamondHalfOld:
            GrandStaffGlyphBounds(minX: -0.582, minY: -0.500, maxX: 0.582, maxY: 0.500)
        case .noteheadDiamondBlackOld:
            GrandStaffGlyphBounds(minX: -0.580, minY: -0.500, maxX: 0.580, maxY: 0.500)
        case .noteheadDiamondHalfFilled:
            GrandStaffGlyphBounds(minX: -0.578, minY: -0.500, maxX: 0.578, maxY: 0.500)
        case .noteheadCircledBlackLarge:
            GrandStaffGlyphBounds(minX: -0.832, minY: -0.828, maxX: 0.828, maxY: 0.824)
        case .noteheadCircledHalfLarge:
            GrandStaffGlyphBounds(minX: -0.806, minY: -0.808, maxX: 0.806, maxY: 0.808)
        case .noteheadCircledWholeLarge:
            GrandStaffGlyphBounds(minX: -1.082, minY: -0.808, maxX: 1.082, maxY: 0.844)
        case .noteheadCircledDoubleWholeLarge:
            GrandStaffGlyphBounds(minX: -1.108, minY: -0.828, maxX: 1.108, maxY: 0.864)
        case .noteheadCircledXLarge:
            GrandStaffGlyphBounds(minX: -0.914, minY: -0.912, maxX: 0.914, maxY: 0.912)
        case .noteheadCircleSlash:
            GrandStaffGlyphBounds(minX: -0.500, minY: -0.500, maxX: 0.500, maxY: 0.500)
        case .noteheadHeavyX:
            GrandStaffGlyphBounds(minX: -0.770, minY: -0.500, maxX: 0.770, maxY: 0.500)
        case .noteheadHeavyXHat:
            GrandStaffGlyphBounds(minX: -1.062, minY: -0.500, maxX: 1.058, maxY: 1.040)
        case .noteheadDiamondOpen:
            GrandStaffGlyphBounds(minX: -0.576, minY: -0.500, maxX: 0.576, maxY: 0.500)
        case .noteheadSlashVerticalEnds:
            GrandStaffGlyphBounds(minX: -0.730, minY: -1.004, maxX: 0.730, maxY: 0.996)
        case .noteheadSlashHorizontalEnds:
            GrandStaffGlyphBounds(minX: -1.062, minY: -1.000, maxX: 1.058, maxY: 1.000)
        case .noteheadSlashWhiteWhole:
            GrandStaffGlyphBounds(minX: -1.960, minY: -1.000, maxX: 1.960, maxY: 1.000)
        case .noteheadSlashWhiteHalf:
            GrandStaffGlyphBounds(minX: -1.560, minY: -1.000, maxX: 1.560, maxY: 1.000)
        case .noteheadSlashDiamondWhite:
            GrandStaffGlyphBounds(minX: -1.000, minY: -1.000, maxX: 1.000, maxY: 1.000)
        case .noteheadSlashVerticalEndsSmall:
            GrandStaffGlyphBounds(minX: -0.366, minY: -0.504, maxX: 0.366, maxY: 0.496)
        case .noteheadSlashX:
            GrandStaffGlyphBounds(minX: -1.062, minY: -1.000, maxX: 1.058, maxY: 1.000)
        case .noteheadSlashVerticalEndsMuted:
            GrandStaffGlyphBounds(minX: -0.782, minY: -1.040, maxX: 0.782, maxY: 1.032)
        case .noteheadSlashHorizontalEndsMuted:
            GrandStaffGlyphBounds(minX: -1.060, minY: -1.036, maxX: 1.060, maxY: 1.036)
        case .noteheadSlashWhiteMuted:
            GrandStaffGlyphBounds(minX: -1.562, minY: -1.036, maxX: 1.558, maxY: 1.036)
        case .noteheadSlashWhiteDoubleWhole:
            GrandStaffGlyphBounds(minX: -2.322, minY: -1.000, maxX: 2.322, maxY: 1.000)
        case .noteheadRoundBlackLarge:
            GrandStaffGlyphBounds(minX: -1.000, minY: -1.000, maxX: 1.000, maxY: 1.000)
        case .noteheadRoundWhiteLarge:
            GrandStaffGlyphBounds(minX: -1.000, minY: -1.000, maxX: 1.000, maxY: 1.000)
        case .noteheadRoundWhiteWithDotLarge:
            GrandStaffGlyphBounds(minX: -1.002, minY: -1.000, maxX: 1.002, maxY: 1.000)
        case .noteheadRoundBlack:
            GrandStaffGlyphBounds(minX: -0.502, minY: -0.500, maxX: 0.502, maxY: 0.500)
        case .noteheadRoundWhite:
            GrandStaffGlyphBounds(minX: -0.498, minY: -0.500, maxX: 0.502, maxY: 0.500)
        case .noteheadRoundWhiteWithDot:
            GrandStaffGlyphBounds(minX: -0.502, minY: -0.500, maxX: 0.502, maxY: 0.500)
        case .noteheadRoundBlackSlashedLarge:
            GrandStaffGlyphBounds(minX: -1.846, minY: -1.956, maxX: 2.062, maxY: 1.956)
        case .noteheadRoundWhiteSlashedLarge:
            GrandStaffGlyphBounds(minX: -1.966, minY: -1.956, maxX: 1.942, maxY: 1.956)
        case .noteheadRoundBlackSlashed:
            GrandStaffGlyphBounds(minX: -1.842, minY: -1.840, maxX: 1.842, maxY: 1.840)
        case .noteheadRoundWhiteSlashed:
            GrandStaffGlyphBounds(minX: -1.842, minY: -1.840, maxX: 1.842, maxY: 1.840)
        case .noteheadSquareBlackLarge:
            GrandStaffGlyphBounds(minX: -1.002, minY: -1.000, maxX: 0.998, maxY: 1.000)
        case .noteheadSquareBlackWhite:
            GrandStaffGlyphBounds(minX: -1.002, minY: -1.000, maxX: 0.998, maxY: 1.000)
        case .noteheadRoundBlackDoubleSlashed:
            GrandStaffGlyphBounds(minX: -0.748, minY: -0.748, maxX: 0.748, maxY: 0.748)
        case .noteheadRoundWhiteDoubleSlashed:
            GrandStaffGlyphBounds(minX: -0.748, minY: -0.748, maxX: 0.748, maxY: 0.748)
        case .noteheadClusterSquareWhite:
            GrandStaffGlyphBounds(minX: -0.664, minY: -0.5, maxX: 0.664, maxY: 2.5)
        case .noteheadClusterSquareBlack:
            GrandStaffGlyphBounds(minX: -0.664, minY: -0.5, maxX: 0.664, maxY: 2.5)
        case .noteheadClusterRoundWhite:
            GrandStaffGlyphBounds(minX: -0.748, minY: -0.5, maxX: 0.748, maxY: 2.5)
        case .noteheadClusterRoundBlack:
            GrandStaffGlyphBounds(minX: -0.664, minY: -0.5, maxX: 0.664, maxY: 2.5)
        case .noteheadClusterDoubleWhole2nd:
            GrandStaffGlyphBounds(minX: -1.214, minY: -0.62, maxX: 1.214, maxY: 1.14)
        case .noteheadClusterWhole2nd:
            GrandStaffGlyphBounds(minX: -0.864, minY: -0.5, maxX: 0.864, maxY: 1)
        case .noteheadClusterHalf2nd:
            GrandStaffGlyphBounds(minX: -0.62, minY: -0.5, maxX: 0.62, maxY: 1)
        case .noteheadClusterQuarter2nd:
            GrandStaffGlyphBounds(minX: -0.654, minY: -0.5, maxX: 0.654, maxY: 1)
        case .noteheadClusterDoubleWhole3rd:
            GrandStaffGlyphBounds(minX: -1.212, minY: -0.62, maxX: 1.216, maxY: 1.62)
        case .noteheadClusterWhole3rd:
            GrandStaffGlyphBounds(minX: -0.85, minY: -0.5, maxX: 0.85, maxY: 1.5)
        case .noteheadClusterHalf3rd:
            GrandStaffGlyphBounds(minX: -0.632, minY: -0.5, maxX: 0.632, maxY: 1.5)
        case .noteheadClusterQuarter3rd:
            GrandStaffGlyphBounds(minX: -0.72, minY: -0.5, maxX: 0.72, maxY: 1.5)
        case .noteheadClusterDoubleWholeTop:
            GrandStaffGlyphBounds(minX: -1.196, minY: -0.66, maxX: 1.196, maxY: 0.62)
        case .noteheadClusterDoubleWholeMiddle:
            GrandStaffGlyphBounds(minX: -1.196, minY: -0.396, maxX: 1.192, maxY: 0.4)
        case .noteheadClusterDoubleWholeBottom:
            GrandStaffGlyphBounds(minX: -1.196, minY: -0.62, maxX: 1.196, maxY: 0.744)
        case .noteheadClusterWholeTop:
            GrandStaffGlyphBounds(minX: -0.848, minY: -0.84, maxX: 0.848, maxY: 0.5)
        case .noteheadClusterWholeMiddle:
            GrandStaffGlyphBounds(minX: -0.428, minY: -0.4, maxX: 0.428, maxY: 0.4)
        case .noteheadClusterWholeBottom:
            GrandStaffGlyphBounds(minX: -0.848, minY: -0.5, maxX: 0.848, maxY: 0.844)
        case .noteheadClusterHalfTop:
            GrandStaffGlyphBounds(minX: -0.6, minY: -0.604, maxX: 0.596, maxY: 0.5)
        case .noteheadClusterHalfMiddle:
            GrandStaffGlyphBounds(minX: -0.34, minY: -0.4, maxX: 0.336, maxY: 0.4)
        case .noteheadClusterHalfBottom:
            GrandStaffGlyphBounds(minX: -0.598, minY: -0.5, maxX: 0.598, maxY: 0.56)
        case .noteheadClusterQuarterTop:
            GrandStaffGlyphBounds(minX: -0.59, minY: -0.708, maxX: 0.59, maxY: 0.5)
        case .noteheadClusterQuarterMiddle:
            GrandStaffGlyphBounds(minX: -0.31, minY: -0.4, maxX: 0.306, maxY: 0.4)
        case .noteheadClusterQuarterBottom:
            GrandStaffGlyphBounds(minX: -0.59, minY: -0.5, maxX: 0.59, maxY: 0.804)
        case .noteheadDiamondClusterWhite2nd:
            GrandStaffGlyphBounds(minX: -0.53, minY: -0.5, maxX: 0.53, maxY: 0.996)
        case .noteheadDiamondClusterBlack2nd:
            GrandStaffGlyphBounds(minX: -0.534, minY: -0.5, maxX: 0.534, maxY: 1)
        case .noteheadDiamondClusterWhite3rd:
            GrandStaffGlyphBounds(minX: -0.546, minY: -0.5, maxX: 0.546, maxY: 1.5)
        case .noteheadDiamondClusterBlack3rd:
            GrandStaffGlyphBounds(minX: -0.548, minY: -0.5, maxX: 0.548, maxY: 1.5)
        case .noteheadDiamondClusterWhiteTop:
            GrandStaffGlyphBounds(minX: -0.578, minY: -0.512, maxX: 0.586, maxY: 0.5)
        case .noteheadDiamondClusterWhiteMiddle:
            GrandStaffGlyphBounds(minX: -0.258, minY: -0.4, maxX: 0.282, maxY: 0.4)
        case .noteheadDiamondClusterWhiteBottom:
            GrandStaffGlyphBounds(minX: -0.582, minY: -0.5, maxX: 0.582, maxY: 0.512)
        case .noteheadDiamondClusterBlackTop:
            GrandStaffGlyphBounds(minX: -0.592, minY: -0.5, maxX: 0.592, maxY: 0.496)
        case .noteheadDiamondClusterBlackMiddle:
            GrandStaffGlyphBounds(minX: -0.264, minY: -0.4, maxX: 0.288, maxY: 0.4)
        case .noteheadDiamondClusterBlackBottom:
            GrandStaffGlyphBounds(minX: -0.592, minY: -0.496, maxX: 0.592, maxY: 0.5)
        case .noteheadRectangularClusterBlackTop:
            GrandStaffGlyphBounds(minX: -0.688, minY: -0.54, maxX: 0.688, maxY: 0.5)
        case .noteheadRectangularClusterBlackMiddle:
            GrandStaffGlyphBounds(minX: -0.688, minY: -0.52, maxX: 0.688, maxY: 0.52)
        case .noteheadRectangularClusterBlackBottom:
            GrandStaffGlyphBounds(minX: -0.688, minY: -0.5, maxX: 0.688, maxY: 0.54)
        case .noteheadRectangularClusterWhiteTop:
            GrandStaffGlyphBounds(minX: -0.688, minY: -0.54, maxX: 0.688, maxY: 0.5)
        case .noteheadRectangularClusterWhiteMiddle:
            GrandStaffGlyphBounds(minX: -0.688, minY: -0.52, maxX: 0.688, maxY: 0.52)
        case .noteheadRectangularClusterWhiteBottom:
            GrandStaffGlyphBounds(minX: -0.688, minY: -0.5, maxX: 0.688, maxY: 0.54)
        case .noteShapeRoundWhite:
            GrandStaffGlyphBounds(minX: -0.728, minY: -0.548, maxX: 0.736, maxY: 0.548)
        case .noteShapeRoundBlack:
            GrandStaffGlyphBounds(minX: -0.722, minY: -0.552, maxX: 0.734, maxY: 0.552)
        case .noteShapeSquareWhite:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.460, maxX: 0.720, maxY: 0.460)
        case .noteShapeSquareBlack:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.460, maxX: 0.720, maxY: 0.460)
        case .noteShapeTriangleRightWhite:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.500, maxX: 0.720, maxY: 0.500)
        case .noteShapeTriangleRightBlack:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.500, maxX: 0.720, maxY: 0.500)
        case .noteShapeTriangleLeftWhite:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.500, maxX: 0.720, maxY: 0.500)
        case .noteShapeTriangleLeftBlack:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.500, maxX: 0.720, maxY: 0.500)
        case .noteShapeDiamondWhite:
            GrandStaffGlyphBounds(minX: -0.718, minY: -0.556, maxX: 0.726, maxY: 0.544)
        case .noteShapeDiamondBlack:
            GrandStaffGlyphBounds(minX: -0.722, minY: -0.552, maxX: 0.722, maxY: 0.548)
        case .noteShapeTriangleUpWhite:
            GrandStaffGlyphBounds(minX: -0.712, minY: -0.500, maxX: 0.712, maxY: 0.500)
        case .noteShapeTriangleUpBlack:
            GrandStaffGlyphBounds(minX: -0.712, minY: -0.500, maxX: 0.712, maxY: 0.500)
        case .noteShapeMoonWhite:
            GrandStaffGlyphBounds(minX: -0.722, minY: -0.500, maxX: 0.722, maxY: 0.500)
        case .noteShapeMoonBlack:
            GrandStaffGlyphBounds(minX: -0.722, minY: -0.500, maxX: 0.722, maxY: 0.500)
        case .noteShapeTriangleRoundWhite:
            GrandStaffGlyphBounds(minX: -0.712, minY: -0.500, maxX: 0.712, maxY: 0.500)
        case .noteShapeTriangleRoundBlack:
            GrandStaffGlyphBounds(minX: -0.712, minY: -0.500, maxX: 0.712, maxY: 0.500)
        case .noteShapeKeystoneWhite:
            GrandStaffGlyphBounds(minX: -0.586, minY: -0.500, maxX: 0.586, maxY: 0.500)
        case .noteShapeKeystoneBlack:
            GrandStaffGlyphBounds(minX: -0.588, minY: -0.500, maxX: 0.588, maxY: 0.500)
        case .noteShapeQuarterMoonWhite:
            GrandStaffGlyphBounds(minX: -0.518, minY: -0.500, maxX: 0.518, maxY: 0.500)
        case .noteShapeQuarterMoonBlack:
            GrandStaffGlyphBounds(minX: -0.518, minY: -0.500, maxX: 0.518, maxY: 0.500)
        case .noteShapeIsoscelesTriangleWhite:
            GrandStaffGlyphBounds(minX: -0.562, minY: -0.500, maxX: 0.562, maxY: 0.500)
        case .noteShapeIsoscelesTriangleBlack:
            GrandStaffGlyphBounds(minX: -0.562, minY: -0.500, maxX: 0.562, maxY: 0.500)
        case .noteShapeMoonLeftWhite:
            GrandStaffGlyphBounds(minX: -0.520, minY: -0.500, maxX: 0.520, maxY: 0.500)
        case .noteShapeMoonLeftBlack:
            GrandStaffGlyphBounds(minX: -0.520, minY: -0.500, maxX: 0.520, maxY: 0.500)
        case .noteShapeArrowheadLeftWhite:
            GrandStaffGlyphBounds(minX: -0.560, minY: -0.500, maxX: 0.560, maxY: 0.500)
        case .noteShapeArrowheadLeftBlack:
            GrandStaffGlyphBounds(minX: -0.562, minY: -0.500, maxX: 0.562, maxY: 0.500)
        case .noteShapeTriangleRoundLeftWhite:
            GrandStaffGlyphBounds(minX: -0.646, minY: -0.500, maxX: 0.646, maxY: 0.500)
        case .noteShapeTriangleRoundLeftBlack:
            GrandStaffGlyphBounds(minX: -0.646, minY: -0.500, maxX: 0.646, maxY: 0.500)
        case .noteShapeRoundDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.198, minY: -0.620, maxX: 1.198, maxY: 0.620)
        case .noteShapeSquareDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.162, minY: -0.620, maxX: 1.162, maxY: 0.620)
        case .noteShapeTriangleRightDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.150, minY: -0.620, maxX: 1.150, maxY: 0.620)
        case .noteShapeTriangleLeftDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.158, minY: -0.620, maxX: 1.158, maxY: 0.620)
        case .noteShapeDiamondDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.020, minY: -0.620, maxX: 1.020, maxY: 0.620)
        case .noteShapeTriangleUpDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.074, minY: -0.620, maxX: 1.074, maxY: 0.620)
        case .noteShapeMoonDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.168, minY: -0.620, maxX: 1.168, maxY: 0.620)
        case .noteShapeTriangleRoundDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.076, minY: -0.620, maxX: 1.076, maxY: 0.620)
        case .noteShapeKeystoneDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.994, minY: -0.620, maxX: 0.994, maxY: 0.620)
        case .noteShapeQuarterMoonDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.920, minY: -0.620, maxX: 0.920, maxY: 0.620)
        case .noteShapeIsoscelesTriangleDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.964, minY: -0.620, maxX: 0.964, maxY: 0.620)
        case .noteShapeMoonLeftDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.918, minY: -0.620, maxX: 0.918, maxY: 0.620)
        case .noteShapeArrowheadLeftDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.954, minY: -0.620, maxX: 0.954, maxY: 0.620)
        case .noteShapeTriangleRoundLeftDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.044, minY: -0.620, maxX: 1.044, maxY: 0.620)
        case .noteheadNull:
            GrandStaffGlyphBounds(minX: -0.59, minY: -0.50, maxX: 0.59, maxY: 0.50)
        case .noteheadXDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.092, minY: -0.620, maxX: 1.092, maxY: 0.620)
        case .noteheadXWhole:
            GrandStaffGlyphBounds(minX: -0.754, minY: -0.500, maxX: 0.754, maxY: 0.500)
        case .noteheadXHalf:
            GrandStaffGlyphBounds(minX: -0.668, minY: -0.500, maxX: 0.668, maxY: 0.500)
        case .noteheadXBlack:
            GrandStaffGlyphBounds(minX: -0.580, minY: -0.500, maxX: 0.580, maxY: 0.500)
        case .noteheadPlusDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.946, minY: -0.620, maxX: 0.946, maxY: 0.620)
        case .noteheadPlusWhole:
            GrandStaffGlyphBounds(minX: -0.570, minY: -0.500, maxX: 0.570, maxY: 0.500)
        case .noteheadPlusHalf:
            GrandStaffGlyphBounds(minX: -0.522, minY: -0.500, maxX: 0.522, maxY: 0.500)
        case .noteheadPlusBlack:
            GrandStaffGlyphBounds(minX: -0.502, minY: -0.500, maxX: 0.498, maxY: 0.500)
        case .noteheadCircleXDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.844, minY: -0.620, maxX: 0.844, maxY: 0.620)
        case .noteheadCircleXWhole:
            GrandStaffGlyphBounds(minX: -0.498, minY: -0.500, maxX: 0.498, maxY: 0.500)
        case .noteheadCircleXHalf:
            GrandStaffGlyphBounds(minX: -0.500, minY: -0.500, maxX: 0.500, maxY: 0.500)
        case .noteheadCircleX:
            GrandStaffGlyphBounds(minX: -0.498, minY: -0.500, maxX: 0.498, maxY: 0.500)
        case .noteheadSquareWhite:
            GrandStaffGlyphBounds(minX: -0.626, minY: -0.500, maxX: 0.626, maxY: 0.500)
        case .noteheadSquareBlack:
            GrandStaffGlyphBounds(minX: -0.626, minY: -0.500, maxX: 0.626, maxY: 0.500)
        case .noteheadTriangleUpDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.966, minY: -0.620, maxX: 0.966, maxY: 0.620)
        case .noteheadTriangleUpWhole:
            GrandStaffGlyphBounds(minX: -0.638, minY: -0.500, maxX: 0.638, maxY: 0.500)
        case .noteheadTriangleUpHalf:
            GrandStaffGlyphBounds(minX: -0.570, minY: -0.500, maxX: 0.570, maxY: 0.500)
        case .noteheadTriangleUpBlack:
            GrandStaffGlyphBounds(minX: -0.586, minY: -0.500, maxX: 0.586, maxY: 0.500)
        case .noteheadTriangleLeftWhite:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.500, maxX: 0.678, maxY: 0.500)
        case .noteheadTriangleLeftBlack:
            GrandStaffGlyphBounds(minX: -0.678, minY: -0.500, maxX: 0.678, maxY: 0.500)
        case .noteheadTriangleDownDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.966, minY: -0.620, maxX: 0.966, maxY: 0.620)
        case .noteheadTriangleDownWhole:
            GrandStaffGlyphBounds(minX: -0.638, minY: -0.500, maxX: 0.638, maxY: 0.500)
        case .noteheadTriangleDownHalf:
            GrandStaffGlyphBounds(minX: -0.570, minY: -0.500, maxX: 0.570, maxY: 0.500)
        case .noteheadTriangleDownBlack:
            GrandStaffGlyphBounds(minX: -0.584, minY: -0.500, maxX: 0.584, maxY: 0.500)
        case .noteheadSlashedBlack1:
            GrandStaffGlyphBounds(minX: -0.910, minY: -0.660, maxX: 0.910, maxY: 0.668)
        case .noteheadSlashedBlack2:
            GrandStaffGlyphBounds(minX: -0.906, minY: -0.656, maxX: 0.914, maxY: 0.672)
        case .noteheadSlashedHalf1:
            GrandStaffGlyphBounds(minX: -0.852, minY: -0.568, maxX: 0.960, maxY: 0.640)
        case .noteheadSlashedHalf2:
            GrandStaffGlyphBounds(minX: -0.878, minY: -0.536, maxX: 0.934, maxY: 0.672)
        case .noteheadSlashedWhole1:
            GrandStaffGlyphBounds(minX: -0.924, minY: -0.628, maxX: 0.896, maxY: 0.592)
        case .noteheadSlashedWhole2:
            GrandStaffGlyphBounds(minX: -0.908, minY: -0.616, maxX: 0.908, maxY: 0.604)
        case .noteheadSlashedDoubleWhole1:
            GrandStaffGlyphBounds(minX: -1.192, minY: -0.716, maxX: 1.192, maxY: 0.672)
        case .noteheadSlashedDoubleWhole2:
            GrandStaffGlyphBounds(minX: -1.192, minY: -0.712, maxX: 1.192, maxY: 0.676)
        case .noteheadDiamondDoubleWhole:
            GrandStaffGlyphBounds(minX: -0.864, minY: -0.620, maxX: 0.864, maxY: 0.620)
        case .noteheadDiamondWhole:
            GrandStaffGlyphBounds(minX: -0.540, minY: -0.500, maxX: 0.540, maxY: 0.500)
        case .noteheadDiamondHalf:
            GrandStaffGlyphBounds(minX: -0.502, minY: -0.500, maxX: 0.502, maxY: 0.500)
        case .noteheadDiamondBlack:
            GrandStaffGlyphBounds(minX: -0.500, minY: -0.500, maxX: 0.500, maxY: 0.500)
        case .noteheadCircledBlack:
            GrandStaffGlyphBounds(minX: -0.674, minY: -0.684, maxX: 0.694, maxY: 0.668)
        case .noteheadCircledHalf:
            GrandStaffGlyphBounds(minX: -0.658, minY: -0.648, maxX: 0.658, maxY: 0.668)
        case .noteheadCircledWhole:
            GrandStaffGlyphBounds(minX: -0.874, minY: -0.900, maxX: 0.874, maxY: 0.844)
        case .noteheadCircledDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.206, minY: -0.872, maxX: 1.206, maxY: 0.852)
        case .noteheadLargeArrowUpDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.100, minY: -0.620, maxX: 1.104, maxY: 1.140)
        case .noteheadLargeArrowUpWhole:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.500, maxX: 0.720, maxY: 1.000)
        case .noteheadLargeArrowUpHalf:
            GrandStaffGlyphBounds(minX: -0.720, minY: -0.500, maxX: 0.720, maxY: 1.000)
        case .noteheadLargeArrowUpBlack:
            GrandStaffGlyphBounds(minX: -0.664, minY: -0.500, maxX: 0.664, maxY: 1.000)
        case .noteheadLargeArrowDownDoubleWhole:
            GrandStaffGlyphBounds(minX: -1.102, minY: -1.140, maxX: 1.102, maxY: 0.620)
        case .noteheadLargeArrowDownWhole:
            GrandStaffGlyphBounds(minX: -0.720, minY: -1.000, maxX: 0.720, maxY: 0.500)
        case .noteheadLargeArrowDownHalf:
            GrandStaffGlyphBounds(minX: -0.720, minY: -1.000, maxX: 0.720, maxY: 0.500)
        case .noteheadLargeArrowDownBlack:
            GrandStaffGlyphBounds(minX: -0.664, minY: -1.000, maxX: 0.664, maxY: 0.500)
        case .noteheadParenthesisLeft:
            GrandStaffGlyphBounds(minX: -0.146, minY: -0.724, maxX: 0.290, maxY: 0.724)
        case .noteheadParenthesisRight:
            GrandStaffGlyphBounds(minX: -0.290, minY: -0.724, maxX: 0.146, maxY: 0.724)
        case .noteheadWholeFilled:
            GrandStaffGlyphBounds(minX: -0.844, minY: -0.500, maxX: 0.844, maxY: 0.500)
        case .noteheadHalfFilled:
            GrandStaffGlyphBounds(minX: -0.590, minY: -0.500, maxX: 0.590, maxY: 0.500)
        case .accidentalTripleSharp:
            GrandStaffGlyphBounds(minX: -1.026, minY: -1.392, maxX: 1.026, maxY: 1.400)
        case .accidentalTripleFlat:
            GrandStaffGlyphBounds(minX: -1.200, minY: -0.700, maxX: 1.184, maxY: 1.756)
        case .accidentalNaturalFlat:
            GrandStaffGlyphBounds(minX: -0.918, minY: -1.340, maxX: 0.918, maxY: 1.756)
        case .accidentalNaturalSharp:
            GrandStaffGlyphBounds(minX: -0.960, minY: -1.392, maxX: 0.964, maxY: 1.400)
        case .accidentalSharpSharp:
            GrandStaffGlyphBounds(minX: -1.038, minY: -1.392, maxX: 1.038, maxY: 1.400)
        case .accidentalParensLeft:
            GrandStaffGlyphBounds(minX: -0.282, minY: -0.992, maxX: 0.282, maxY: 0.988)
        case .accidentalParensRight:
            GrandStaffGlyphBounds(minX: -0.282, minY: -0.992, maxX: 0.282, maxY: 0.988)
        case .accidentalBracketLeft:
            GrandStaffGlyphBounds(minX: -0.154, minY: -0.748, maxX: 0.154, maxY: 0.752)
        case .accidentalBracketRight:
            GrandStaffGlyphBounds(minX: -0.154, minY: -0.748, maxX: 0.154, maxY: 0.752)
        case .accidentalQuarterToneFlatArrowUp:
            GrandStaffGlyphBounds(minX: -0.664, minY: -0.708, maxX: 0.496, maxY: 2.316)
        case .accidentalThreeQuarterTonesFlatArrowDown:
            GrandStaffGlyphBounds(minX: -0.658, minY: -1.672, maxX: 0.502, maxY: 1.768)
        case .accidentalQuarterToneSharpNaturalArrowUp:
            GrandStaffGlyphBounds(minX: -0.528, minY: -1.360, maxX: 0.424, maxY: 2.188)
        case .accidentalQuarterToneFlatNaturalArrowDown:
            GrandStaffGlyphBounds(minX: -0.330, minY: -2.172, maxX: 0.658, maxY: 1.344)
        case .accidentalThreeQuarterTonesSharpArrowUp:
            GrandStaffGlyphBounds(minX: -0.498, minY: -1.388, maxX: 0.602, maxY: 2.120)
        case .accidentalQuarterToneSharpArrowDown:
            GrandStaffGlyphBounds(minX: -0.610, minY: -2.136, maxX: 0.498, maxY: 1.396)
        case .accidentalFiveQuarterTonesSharpArrowUp:
            GrandStaffGlyphBounds(minX: -0.496, minY: -0.500, maxX: 0.688, maxY: 1.448)
        case .accidentalThreeQuarterTonesSharpArrowDown:
            GrandStaffGlyphBounds(minX: -0.688, minY: -1.460, maxX: 0.496, maxY: 0.488)
        case .accidentalThreeQuarterTonesFlatArrowUp:
            GrandStaffGlyphBounds(minX: -0.822, minY: -0.700, maxX: 0.822, maxY: 2.492)
        case .accidentalFiveQuarterTonesFlatArrowDown:
            GrandStaffGlyphBounds(minX: -1.066, minY: -1.672, maxX: 0.826, maxY: 1.768)
        case .accidentalArrowUp:
            GrandStaffGlyphBounds(minX: -0.370, minY: -0.500, maxX: 0.370, maxY: 1.560)
        case .accidentalArrowDown:
            GrandStaffGlyphBounds(minX: -0.370, minY: -0.508, maxX: 0.370, maxY: 1.552)
        case .accidentalQuarterToneFlatStein:
            GrandStaffGlyphBounds(minX: -0.450, minY: -0.700, maxX: 0.454, maxY: 1.756)
        case .accidentalThreeQuarterTonesFlatZimmermann:
            GrandStaffGlyphBounds(minX: -0.928, minY: -0.700, maxX: 0.932, maxY: 1.756)
        case .accidentalQuarterToneSharpStein:
            GrandStaffGlyphBounds(minX: -0.358, minY: -1.412, maxX: 0.358, maxY: 1.228)
        case .accidentalThreeQuarterTonesSharpStein:
            GrandStaffGlyphBounds(minX: -0.622, minY: -1.388, maxX: 0.634, maxY: 1.476)
        case .accidentalBuyukMucennebFlat:
            GrandStaffGlyphBounds(minX: -0.570, minY: -0.696, maxX: 0.574, maxY: 1.752)
        case .accidentalBakiyeFlat:
            GrandStaffGlyphBounds(minX: -0.578, minY: -0.700, maxX: 0.570, maxY: 1.756)
        case .accidentalKucukMucennebSharp:
            GrandStaffGlyphBounds(minX: -0.682, minY: -1.352, maxX: 0.678, maxY: 1.284)
        case .accidentalBuyukMucennebSharp:
            GrandStaffGlyphBounds(minX: -0.686, minY: -1.400, maxX: 0.678, maxY: 1.392)
        case .accidental1CommaSharp:
            GrandStaffGlyphBounds(minX: -0.768, minY: -1.392, maxX: 0.812, maxY: 2.076)
        case .accidental2CommaSharp:
            GrandStaffGlyphBounds(minX: -0.906, minY: -1.392, maxX: 0.994, maxY: 2.068)
        case .accidental3CommaSharp:
            GrandStaffGlyphBounds(minX: -0.868, minY: -1.392, maxX: 0.960, maxY: 2.044)
        case .accidental5CommaSharp:
            GrandStaffGlyphBounds(minX: -0.894, minY: -1.392, maxX: 0.934, maxY: 2.040)
        case .accidental1CommaFlat:
            GrandStaffGlyphBounds(minX: -0.504, minY: -0.700, maxX: 0.572, maxY: 1.976)
        case .accidental2CommaFlat:
            GrandStaffGlyphBounds(minX: -0.642, minY: -0.700, maxX: 0.726, maxY: 1.944)
        case .accidental3CommaFlat:
            GrandStaffGlyphBounds(minX: -0.604, minY: -0.700, maxX: 0.672, maxY: 1.912)
        case .accidental4CommaFlat:
            GrandStaffGlyphBounds(minX: -0.642, minY: -0.700, maxX: 0.726, maxY: 1.968)
        case .accidentalKoron:
            GrandStaffGlyphBounds(minX: -0.604, minY: -1.888, maxX: 0.596, maxY: 0.628)
        case .accidentalSori:
            GrandStaffGlyphBounds(minX: -0.842, minY: -1.272, maxX: 0.842, maxY: 1.312)
        default:
            nil
        }
    }

    /// Pen advances for the SMuFL strokes used to assemble compound mordents.
    func ornamentCombiningAdvance(for token: GrandStaffGlyphToken) -> Double? {
        switch token {
        case .ornamentTopLeftConvexStroke: 1.132
        case .ornamentBottomLeftConcaveStroke: 0.460
        case .ornamentZigZagLineNoRightEnd: 1.048
        case .ornamentZigZagLineWithRightEnd: 1.428
        case .ornamentMiddleVerticalStroke: 0.004
        case .ornamentTopRightConvexStroke: 1.752
        case .ornamentBottomRightConcaveStroke: 1.108
        default: nil
        }
    }

    /// Actual Bravura bounds (advance-centered) and pen advance in staff spaces.
    func lineGlyphMetrics(for token: GrandStaffGlyphToken) -> (bounds: GrandStaffGlyphBounds, advance: Double)? {
        switch token {
        case .wiggleTrillFastest: (.init(minX: -0.410, minY: 0.384, maxX: 0.378, maxY: 0.848), 0.548)
        case .wiggleTrillFasterStill: (.init(minX: -0.454, minY: 0.384, maxX: 0.374, maxY: 0.848), 0.564)
        case .wiggleTrillFaster: (.init(minX: -0.512, minY: 0.380, maxX: 0.440, maxY: 0.848), 0.688)
        case .wiggleTrillFast: (.init(minX: -0.542, minY: 0.392, maxX: 0.522, maxY: 0.836), 0.804)
        case .wiggleTrill: (.init(minX: -0.618, minY: 0.392, maxX: 0.606, maxY: 0.836), 0.948)
        case .wiggleTrillSlow: (.init(minX: -0.728, minY: 0.392, maxX: 0.684, maxY: 0.836), 1.112)
        case .wiggleTrillSlower: (.init(minX: -0.840, minY: 0.372, maxX: 0.800, maxY: 0.836), 1.360)
        case .wiggleTrillSlowerStill: (.init(minX: -1.024, minY: 0.352, maxX: 0.896, maxY: 0.836), 1.592)
        case .wiggleTrillSlowest: (.init(minX: -1.132, minY: 0.352, maxX: 1.116, maxY: 0.836), 1.976)
        case .wiggleArpeggiatoUp: (.init(minX: -0.642, minY: 0.000, maxX: 0.658, maxY: 0.476), 1.020)
        case .wiggleArpeggiatoDown: (.init(minX: -0.642, minY: 0.000, maxX: 0.658, maxY: 0.476), 1.020)
        case .wiggleArpeggiatoUpSwash: (.init(minX: -1.166, minY: -0.080, maxX: 1.142, maxY: 0.480), 2.116)
        case .wiggleArpeggiatoDownSwash: (.init(minX: -0.952, minY: 0.000, maxX: 1.004, maxY: 0.580), 1.784)
        case .wiggleArpeggiatoUpArrow: (.init(minX: -1.220, minY: -0.320, maxX: 1.032, maxY: 0.620), 2.064)
        case .wiggleArpeggiatoDownArrow: (.init(minX: -1.028, minY: -0.260, maxX: 1.224, maxY: 0.680), 2.064)
        case .wiggleGlissando: (.init(minX: -0.580, minY: 0.000, maxX: 0.644, maxY: 0.444), 0.960)
        case .wiggleVibrato: (.init(minX: -0.360, minY: 0.000, maxX: 0.364, maxY: 0.476), 0.608)
        case .wiggleVibratoWide: (.init(minX: -0.506, minY: 0.000, maxX: 0.498, maxY: 0.896), 0.820)
        case .guitarVibratoStroke: (.init(minX: -0.360, minY: 0.000, maxX: 0.364, maxY: 0.476), 0.608)
        case .guitarWideVibratoStroke: (.init(minX: -0.506, minY: 0.000, maxX: 0.498, maxY: 0.896), 0.820)
        case .wiggleWavyNarrow: (.init(minX: -1.064, minY: -1.064, maxX: 1.064, maxY: 1.064), 2.000)
        case .wiggleWavy: (.init(minX: -1.564, minY: -1.064, maxX: 1.564, maxY: 1.064), 3.000)
        case .wiggleWavyWide: (.init(minX: -2.064, minY: -1.064, maxX: 2.064, maxY: 1.064), 4.000)
        case .wiggleSquareWaveNarrow: (.init(minX: -1.064, minY: -0.564, maxX: 1.064, maxY: 0.564), 2.000)
        case .wiggleSquareWave: (.init(minX: -1.564, minY: -0.564, maxX: 1.564, maxY: 0.564), 3.000)
        case .wiggleSquareWaveWide: (.init(minX: -2.064, minY: -0.564, maxX: 2.064, maxY: 0.564), 4.000)
        case .wiggleSawtoothNarrow: (.init(minX: -1.070, minY: -1.064, maxX: 1.062, maxY: 1.064), 1.996)
        case .wiggleSawtooth: (.init(minX: -1.564, minY: -1.068, maxX: 1.564, maxY: 1.060), 2.992)
        case .wiggleSawtoothWide: (.init(minX: -2.068, minY: -1.064, maxX: 2.060, maxY: 1.064), 4.000)
        case .wiggleGlissandoGroup1: (.init(minX: -0.676, minY: 0.000, maxX: 0.688, maxY: 2.444), 1.224)
        case .wiggleGlissandoGroup2: (.init(minX: -0.326, minY: 0.000, maxX: 0.322, maxY: 3.220), 0.500)
        case .wiggleGlissandoGroup3: (.init(minX: -0.326, minY: 0.000, maxX: 0.326, maxY: 4.232), 0.500)
        case .wiggleCircularConstant: (.init(minX: -0.548, minY: -1.180, maxX: 0.552, maxY: 0.048), 1.072)
        case .wiggleCircularConstantFlipped: (.init(minX: -0.548, minY: -0.048, maxX: 0.552, maxY: 1.180), 1.072)
        case .wiggleCircularConstantLarge: (.init(minX: -1.104, minY: -2.312, maxX: 1.104, maxY: 0.048), 2.184)
        case .wiggleCircularConstantFlippedLarge: (.init(minX: -1.104, minY: -0.048, maxX: 1.104, maxY: 2.312), 2.184)
        case .wiggleCircularStart: (.init(minX: -0.960, minY: 0.516, maxX: 0.912, maxY: 2.112), 1.920)
        case .wiggleCircularLargest: (.init(minX: -2.296, minY: 0.000, maxX: 2.168, maxY: 2.192), 4.592)
        case .wiggleCircularLargerStill: (.init(minX: -1.938, minY: 0.068, maxX: 1.474, maxY: 1.924), 2.964)
        case .wiggleCircularLarger: (.init(minX: -1.578, minY: 0.096, maxX: 1.134, maxY: 1.760), 2.332)
        case .wiggleCircularLarge: (.init(minX: -1.242, minY: 0.296, maxX: 0.826, maxY: 1.756), 1.724)
        case .wiggleCircular: (.init(minX: -1.130, minY: 0.340, maxX: 0.874, maxY: 1.688), 1.836)
        case .wiggleCircularSmall: (.init(minX: -1.066, minY: 0.384, maxX: 0.530, maxY: 1.704), 1.340)
        case .wiggleCircularEnd: (.init(minX: -0.792, minY: 1.136, maxX: 0.248, maxY: 1.576), 0.648)
        case .wiggleVibratoStart: (.init(minX: -0.904, minY: 0.004, maxX: 1.056, maxY: 1.272), 1.808)
        case .wiggleVibratoSmallestFastest: (.init(minX: -0.304, minY: 0.000, maxX: 0.316, maxY: 0.368), 0.480)
        case .wiggleVibratoSmallestFasterStill: (.init(minX: -0.352, minY: 0.000, maxX: 0.344, maxY: 0.368), 0.536)
        case .wiggleVibratoSmallestFaster: (.init(minX: -0.416, minY: 0.000, maxX: 0.372, maxY: 0.368), 0.584)
        case .wiggleVibratoSmallestFast: (.init(minX: -0.454, minY: 0.000, maxX: 0.442, maxY: 0.368), 0.700)
        case .wiggleVibratoSmallestSlow: (.init(minX: -0.516, minY: 0.000, maxX: 0.508, maxY: 0.368), 0.832)
        case .wiggleVibratoSmallestSlower: (.init(minX: -0.594, minY: 0.000, maxX: 0.598, maxY: 0.368), 0.988)
        case .wiggleVibratoSmallestSlowest: (.init(minX: -0.694, minY: 0.000, maxX: 0.678, maxY: 0.368), 1.148)
        case .wiggleVibratoSmallFastest: (.init(minX: -0.364, minY: -0.056, maxX: 0.352, maxY: 0.556), 0.544)
        case .wiggleVibratoSmallFasterStill: (.init(minX: -0.410, minY: -0.056, maxX: 0.406, maxY: 0.556), 0.620)
        case .wiggleVibratoSmallFaster: (.init(minX: -0.470, minY: -0.056, maxX: 0.454, maxY: 0.556), 0.716)
        case .wiggleVibratoSmallFast: (.init(minX: -0.534, minY: -0.056, maxX: 0.522, maxY: 0.556), 0.860)
        case .wiggleVibratoSmallSlow: (.init(minX: -0.632, minY: -0.056, maxX: 0.592, maxY: 0.556), 1.008)
        case .wiggleVibratoSmallSlower: (.init(minX: -0.722, minY: -0.056, maxX: 0.706, maxY: 0.556), 1.164)
        case .wiggleVibratoSmallSlowest: (.init(minX: -0.814, minY: -0.056, maxX: 0.854, maxY: 0.556), 1.500)
        case .wiggleVibratoMediumFastest: (.init(minX: -0.458, minY: -0.164, maxX: 0.458, maxY: 0.800), 0.740)
        case .wiggleVibratoMediumFasterStill: (.init(minX: -0.522, minY: -0.164, maxX: 0.518, maxY: 0.800), 0.828)
        case .wiggleVibratoMediumFaster: (.init(minX: -0.600, minY: -0.164, maxX: 0.604, maxY: 0.800), 0.968)
        case .wiggleVibratoMediumFast: (.init(minX: -0.694, minY: -0.164, maxX: 0.702, maxY: 0.800), 1.180)
        case .wiggleVibratoMediumSlow: (.init(minX: -0.816, minY: -0.164, maxX: 0.800, maxY: 0.800), 1.384)
        case .wiggleVIbratoMediumSlower: (.init(minX: -0.968, minY: -0.164, maxX: 0.940, maxY: 0.800), 1.688)
        case .wiggleVibratoMediumSlowest: (.init(minX: -1.136, minY: -0.164, maxX: 1.104, maxY: 0.800), 2.000)
        case .wiggleVibratoLargeFastest: (.init(minX: -0.630, minY: -0.508, maxX: 0.642, maxY: 1.272), 1.044)
        case .wiggleVibratoLargeFasterStill: (.init(minX: -0.740, minY: -0.508, maxX: 0.740, maxY: 1.272), 1.264)
        case .wiggleVibratoLargeFaster: (.init(minX: -0.876, minY: -0.508, maxX: 0.848, maxY: 1.272), 1.504)
        case .wiggleVibratoLargeFast: (.init(minX: -1.020, minY: -0.508, maxX: 0.992, maxY: 1.272), 1.760)
        case .wiggleVibratoLargeSlow: (.init(minX: -1.198, minY: -0.508, maxX: 1.178, maxY: 1.272), 2.156)
        case .wiggleVibratoLargeSlower: (.init(minX: -1.424, minY: -0.508, maxX: 1.400, maxY: 1.272), 2.592)
        case .wiggleVibratoLargeSlowest: (.init(minX: -1.662, minY: -0.508, maxX: 1.670, maxY: 1.272), 3.052)
        case .wiggleVibratoLargestFastest: (.init(minX: -0.890, minY: -1.232, maxX: 0.898, maxY: 2.096), 1.540)
        case .wiggleVibratoLargestFasterStill: (.init(minX: -1.026, minY: -1.232, maxX: 1.062, maxY: 2.096), 1.884)
        case .wiggleVibratoLargestFaster: (.init(minX: -1.218, minY: -1.232, maxX: 1.226, maxY: 2.096), 2.244)
        case .wiggleVibratoLargestFast: (.init(minX: -1.456, minY: -1.232, maxX: 1.420, maxY: 2.096), 2.656)
        case .wiggleVibratoLargestSlow: (.init(minX: -1.702, minY: -1.232, maxX: 1.702, maxY: 2.096), 3.164)
        case .wiggleVIbratoLargestSlower: (.init(minX: -2.030, minY: -1.232, maxX: 2.030, maxY: 2.096), 3.828)
        case .wiggleVibratoLargestSlowest: (.init(minX: -2.416, minY: -1.232, maxX: 2.404, maxY: 2.096), 4.536)
        case .wiggleRandom1: (.init(minX: -4.000, minY: -0.832, maxX: 4.000, maxY: 1.460), 7.976)
        case .wiggleRandom2: (.init(minX: -4.000, minY: -0.884, maxX: 4.000, maxY: 1.600), 7.976)
        case .wiggleRandom3: (.init(minX: -4.000, minY: -1.128, maxX: 4.000, maxY: 1.632), 7.976)
        case .wiggleRandom4: (.init(minX: -4.000, minY: -1.496, maxX: 4.000, maxY: 2.432), 7.976)
        default: nil
        }
    }

}
