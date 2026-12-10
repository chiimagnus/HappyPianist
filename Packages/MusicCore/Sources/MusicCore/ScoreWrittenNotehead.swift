/// Canonical standalone SMuFL noteheads. Enclosure parts, note-name text,
/// and cluster components have separate written semantics.
public enum ScoreNamedNoteheadGlyph: String, CaseIterable, Equatable, Sendable {
    case noteheadDoubleWhole
    case noteheadDoubleWholeSquare
    case noteheadWhole
    case noteheadHalf
    case noteheadBlack
    case noteheadNull
    case noteheadXDoubleWhole
    case noteheadXWhole
    case noteheadXHalf
    case noteheadXBlack
    case noteheadXOrnate
    case noteheadXOrnateEllipse
    case noteheadPlusDoubleWhole
    case noteheadPlusWhole
    case noteheadPlusHalf
    case noteheadPlusBlack
    case noteheadCircleXDoubleWhole
    case noteheadCircleXWhole
    case noteheadCircleXHalf
    case noteheadCircleX
    case noteheadDoubleWholeWithX
    case noteheadWholeWithX
    case noteheadHalfWithX
    case noteheadVoidWithX
    case noteheadSquareWhite
    case noteheadSquareBlack
    case noteheadTriangleUpDoubleWhole
    case noteheadTriangleUpWhole
    case noteheadTriangleUpHalf
    case noteheadTriangleUpWhite
    case noteheadTriangleUpBlack
    case noteheadTriangleLeftWhite
    case noteheadTriangleLeftBlack
    case noteheadTriangleRightWhite
    case noteheadTriangleRightBlack
    case noteheadTriangleDownDoubleWhole
    case noteheadTriangleDownWhole
    case noteheadTriangleDownHalf
    case noteheadTriangleDownWhite
    case noteheadTriangleDownBlack
    case noteheadTriangleUpRightWhite
    case noteheadTriangleUpRightBlack
    case noteheadMoonWhite
    case noteheadMoonBlack
    case noteheadTriangleRoundDownWhite
    case noteheadTriangleRoundDownBlack
    case noteheadParenthesis
    case noteheadSlashedBlack1
    case noteheadSlashedBlack2
    case noteheadSlashedHalf1
    case noteheadSlashedHalf2
    case noteheadSlashedWhole1
    case noteheadSlashedWhole2
    case noteheadSlashedDoubleWhole1
    case noteheadSlashedDoubleWhole2
    case noteheadDiamondDoubleWhole
    case noteheadDiamondWhole
    case noteheadDiamondHalf
    case noteheadDiamondHalfWide
    case noteheadDiamondBlack
    case noteheadDiamondBlackWide
    case noteheadDiamondWhite
    case noteheadDiamondWhiteWide
    case noteheadDiamondDoubleWholeOld
    case noteheadDiamondWholeOld
    case noteheadDiamondHalfOld
    case noteheadDiamondBlackOld
    case noteheadDiamondHalfFilled
    case noteheadCircledBlack
    case noteheadCircledHalf
    case noteheadCircledWhole
    case noteheadCircledDoubleWhole
    case noteheadCircledBlackLarge
    case noteheadCircledHalfLarge
    case noteheadCircledWholeLarge
    case noteheadCircledDoubleWholeLarge
    case noteheadCircledXLarge
    case noteheadLargeArrowUpDoubleWhole
    case noteheadLargeArrowUpWhole
    case noteheadLargeArrowUpHalf
    case noteheadLargeArrowUpBlack
    case noteheadLargeArrowDownDoubleWhole
    case noteheadLargeArrowDownWhole
    case noteheadLargeArrowDownHalf
    case noteheadLargeArrowDownBlack
    case noteheadCircleSlash
    case noteheadHeavyX
    case noteheadHeavyXHat
    case noteheadWholeFilled
    case noteheadHalfFilled
    case noteheadDiamondOpen
    case noteheadSlashVerticalEnds
    case noteheadSlashHorizontalEnds
    case noteheadSlashWhiteWhole
    case noteheadSlashWhiteHalf
    case noteheadSlashDiamondWhite
    case noteheadSlashVerticalEndsSmall
    case noteheadSlashX
    case noteheadSlashVerticalEndsMuted
    case noteheadSlashHorizontalEndsMuted
    case noteheadSlashWhiteMuted
    case noteheadSlashWhiteDoubleWhole
    case noteheadRoundBlackLarge
    case noteheadRoundWhiteLarge
    case noteheadRoundWhiteWithDotLarge
    case noteheadRoundBlack
    case noteheadRoundWhite
    case noteheadRoundWhiteWithDot
    case noteheadRoundBlackSlashedLarge
    case noteheadRoundWhiteSlashedLarge
    case noteheadRoundBlackSlashed
    case noteheadRoundWhiteSlashed
    case noteheadSquareBlackLarge
    case noteheadSquareBlackWhite
    case noteheadRoundBlackDoubleSlashed
    case noteheadRoundWhiteDoubleSlashed
    case noteShapeRoundWhite
    case noteShapeRoundBlack
    case noteShapeSquareWhite
    case noteShapeSquareBlack
    case noteShapeTriangleRightWhite
    case noteShapeTriangleRightBlack
    case noteShapeTriangleLeftWhite
    case noteShapeTriangleLeftBlack
    case noteShapeDiamondWhite
    case noteShapeDiamondBlack
    case noteShapeTriangleUpWhite
    case noteShapeTriangleUpBlack
    case noteShapeMoonWhite
    case noteShapeMoonBlack
    case noteShapeTriangleRoundWhite
    case noteShapeTriangleRoundBlack
    case noteShapeKeystoneWhite
    case noteShapeKeystoneBlack
    case noteShapeQuarterMoonWhite
    case noteShapeQuarterMoonBlack
    case noteShapeIsoscelesTriangleWhite
    case noteShapeIsoscelesTriangleBlack
    case noteShapeMoonLeftWhite
    case noteShapeMoonLeftBlack
    case noteShapeArrowheadLeftWhite
    case noteShapeArrowheadLeftBlack
    case noteShapeTriangleRoundLeftWhite
    case noteShapeTriangleRoundLeftBlack
    case noteShapeRoundDoubleWhole
    case noteShapeSquareDoubleWhole
    case noteShapeTriangleRightDoubleWhole
    case noteShapeTriangleLeftDoubleWhole
    case noteShapeDiamondDoubleWhole
    case noteShapeTriangleUpDoubleWhole
    case noteShapeMoonDoubleWhole
    case noteShapeTriangleRoundDoubleWhole
    case noteShapeKeystoneDoubleWhole
    case noteShapeQuarterMoonDoubleWhole
    case noteShapeIsoscelesTriangleDoubleWhole
    case noteShapeMoonLeftDoubleWhole
    case noteShapeArrowheadLeftDoubleWhole
    case noteShapeTriangleRoundLeftDoubleWhole
}

/// An explicit glyph name refines the written shape; unsupported names never
/// silently degrade to the ordinary shape or pitch-derived appearance.
public enum ScoreWrittenNotehead: Equatable, Sendable {
    case shape(ScoreNoteheadShape)
    case named(ScoreNamedNoteheadGlyph)
    case namedCluster(ScoreNamedClusterGlyph)

    public init?(sourceToken: String?, smuflName: String? = nil) {
        if let smuflName {
            if let glyph = ScoreNamedNoteheadGlyph(rawValue: smuflName) {
                self = .named(glyph)
            } else if let cluster = ScoreNamedClusterGlyph(rawValue: smuflName) {
                self = .namedCluster(cluster)
            } else {
                return nil
            }
        } else {
            guard let shape = ScoreNoteheadShape(sourceToken: sourceToken) else { return nil }
            self = .shape(shape)
        }
    }
}
