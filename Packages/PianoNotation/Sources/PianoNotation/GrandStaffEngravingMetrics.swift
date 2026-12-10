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

struct GrandStaffEngravingMetrics: Equatable {
    // All values are expressed in staff spaces; the viewport applies the display scale once.
    let smuflEmSize = 4.0
    let staffLineThickness = 0.13
    let stemThickness = 0.12
    let ordinaryMarkScale = 0.72
    let markNoteGap = 1.15
    let markCollisionStride = 1.35
    let articulationStemClearance = 0.20
    let hairpinThickness = 0.16
    let beamThickness = 0.50
    let beamSpacing = 0.75
    let ledgerLineThickness = 0.16
    let ledgerLineExtension = 0.40
    let defaultStemLength = 3.50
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
        switch size {
        case .full: 1
        case .cue: 0.70
        case .graceCue: 0.50
        case .large: 1.25
        }
    }

    /// Minimum clearance from the stem endpoint's note center for a mark whose
    /// already-scaled horizontal ink intersects the stem on its outward side.
    func stemTipClearance(
        inkMinX: Double, inkMaxX: Double, placement: GrandStaffNotationPlacement,
        item: GrandStaffNotationItem, chord: GrandStaffNotationChord?,
        stemEndItem: GrandStaffNotationItem?, isBeamed: Bool
    ) -> Double? {
        guard let chord, chord.stem.isVisible, chord.noteType.grandStaffHasStem,
              let end = stemEndItem, end.staffNumber == item.staffNumber,
              (placement == .above && chord.stem.direction == .up)
                || (placement == .below && chord.stem.direction == .down)
        else { return nil }
        let scale = glyphScale(size: chord.noteSize)
        let stemX = chord.stem.xOffset * noteheadColumnWidth * scale
        let halfStroke = stemThickness / 2
        guard inkMinX <= stemX + halfStroke, inkMaxX >= stemX - halfStroke else { return nil }
        return chord.tremoloStemLength(beamed: isBeamed, metrics: self) * scale
            + halfStroke + articulationStemClearance
    }

    func bounds(for token: GrandStaffGlyphToken) -> GrandStaffGlyphBounds? {
        switch token {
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
        case .augmentationDot:
            GrandStaffGlyphBounds(minX: -0.20, minY: -0.20, maxX: 0.20, maxY: 0.20)
        case .accidentalFlat:
            GrandStaffGlyphBounds(minX: -0.452, minY: -0.70, maxX: 0.452, maxY: 1.756)
        case .accidentalNatural:
            GrandStaffGlyphBounds(minX: -0.336, minY: -1.34, maxX: 0.336, maxY: 1.364)
        case .accidentalSharp:
            GrandStaffGlyphBounds(minX: -0.498, minY: -1.392, maxX: 0.498, maxY: 1.40)
        case .accidentalDoubleSharp:
            GrandStaffGlyphBounds(minX: -0.494, minY: -0.50, maxX: 0.494, maxY: 0.508)
        case .accidentalDoubleFlat:
            GrandStaffGlyphBounds(minX: -0.822, minY: -0.70, maxX: 0.822, maxY: 1.748)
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

}
