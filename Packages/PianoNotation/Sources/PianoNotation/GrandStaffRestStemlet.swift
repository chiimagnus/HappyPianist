import Foundation

/// A rest's short shaft is written ink, not a chord member or a sounded note.
struct GrandStaffRestStemlet: Equatable {
    let direction: GrandStaffStemDirection
    let beamID: String?
    let written: GrandStaffWrittenStem?
    let glyphBounds: GrandStaffGlyphBounds
    let scale: Double

    func horizontalBounds(metrics: GrandStaffEngravingMetrics) -> ClosedRange<Double> {
        let halfStroke = metrics.stemThickness / 2
        return written?.horizontalBounds(automatic: 0, halfStroke: halfStroke)
            ?? -halfStroke...halfStroke
    }

    var xOffset: Double { written?.tipX(automatic: 0) ?? 0 }

    var outwardSign: Double { direction == .up ? -1 : 1 }

    func restEdge(centerY: CGFloat, lineSpacing: CGFloat) -> CGFloat {
        centerY + (direction == .up ? -glyphBounds.maxY : -glyphBounds.minY) * scale * lineSpacing
    }

    func length(metrics: GrandStaffEngravingMetrics) -> Double {
        metrics.restStemletLength * scale
    }

    func requestedTipY(automatic: CGFloat, centerY: CGFloat, staffTopY: CGFloat,
                       lineSpacing: CGFloat) -> CGFloat {
        guard let written else { return automatic }
        return -written.tipY(automatic: -automatic / lineSpacing,
            noteCenter: -centerY / lineSpacing, staffTop: -staffTopY / lineSpacing,
            direction: direction) * lineSpacing
    }

    func standaloneGeometry(center: CGPoint, staffTopY: CGFloat, lineSpacing: CGFloat,
                            metrics: GrandStaffEngravingMetrics) -> GrandStaffChordLayoutService.StemGeometry {
        let startY = restEdge(centerY: center.y, lineSpacing: lineSpacing) + outwardSign * 0.25 * lineSpacing
        let automatic = startY + outwardSign * length(metrics: metrics) * lineSpacing
        let requested = requestedTipY(automatic: automatic, centerY: center.y,
                                      staffTopY: staffTopY, lineSpacing: lineSpacing)
        let tipY = direction == .up ? min(startY, requested) : max(startY, requested)
        return .init(start: CGPoint(x: center.x, y: startY),
                     end: CGPoint(x: center.x + xOffset * lineSpacing, y: tipY))
    }
}
