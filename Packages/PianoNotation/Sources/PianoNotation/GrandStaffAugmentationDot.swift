import Foundation
import MusicCore

/// Resolved ink for one written dot. Coordinates are in staff spaces relative
/// to the rhythmic column and half-spaces above the staff's bottom line.
struct GrandStaffAugmentationDot: Equatable, Sendable {
    let xOffsetStaffSpaces: Double
    let staffStep: Double
    let scale: Double
    let argb: UInt32?
    let hasWrittenGeometry: Bool

    static func layout(
        count: Int,
        attributes: [ScoreWrittenStyle],
        staffStep: Int,
        automaticStep: Int,
        referenceLeft: Double,
        referenceRight: Double,
        noteSizeScale: Double,
        metrics: GrandStaffEngravingMetrics,
        inheritedMusicSize: Double? = nil,
        inheritedARGB: UInt32? = nil,
        dimensions: GrandStaffStaffGeometry.Dimensions = .standard
    ) -> [Self] {
        guard count > 0, let bounds = metrics.bounds(for: .augmentationDot) else { return [] }
        let inheritedFont = inheritedMusicSize ?? metrics.musicSizeRatio
        let noteScale = noteSizeScale * inheritedFont
        var additionalAdvance = 0.0
        return (0 ..< count).compactMap { index -> Self? in
            let source = index < attributes.count ? attributes[index] : .init()
            let font = metrics.musicFontRatio(source.fontSize, inherited: inheritedMusicSize)
            let scale = noteSizeScale * font
            let position = GrandStaffWrittenPosition(source)
            let automaticX = referenceRight + metrics.dotNoteheadGap - bounds.minX * scale
                + Double(index) * metrics.dotSpacing + additionalAdvance
            // Preserve the established unstyled rhythm spacing; larger dots
            // reserve their additional width before the following automatic dot.
            additionalAdvance += max(0, bounds.width * (scale - noteScale))
            var step = automaticStep
            if staffStep.isMultiple(of: 2) {
                switch source.placement {
                case .above: step = staffStep + 1
                case .below: step = staffStep - 1
                default: break
                }
            }
            let x = dimensions.localX(position, automatic: automaticX, origin: referenceLeft)
            let y = dimensions.localY(position, automaticStep: step)
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([
                x + bounds.minX * scale, x + bounds.maxX * scale,
                y + bounds.minY * scale, y + bounds.maxY * scale].map(dimensions.globalInk)) else { return nil }
            return Self(
                xOffsetStaffSpaces: x,
                staffStep: 2 * y,
                scale: scale,
                argb: source.color ?? inheritedARGB,
                hasWrittenGeometry: position != nil || font != inheritedFont || metrics.musicSizeRatio != 1
                    || inheritedMusicSize != nil || dimensions != .standard
            )
        }
    }

    func inkBounds(metrics: GrandStaffEngravingMetrics) -> GrandStaffGlyphBounds? {
        guard let bounds = metrics.bounds(for: .augmentationDot) else { return nil }
        return .init(minX: xOffsetStaffSpaces + bounds.minX * scale,
                     minY: staffStep / 2 + bounds.minY * scale,
                     maxX: xOffsetStaffSpaces + bounds.maxX * scale,
                     maxY: staffStep / 2 + bounds.maxY * scale)
    }

    func writtenInkStaffSteps(metrics: GrandStaffEngravingMetrics, dimensions: GrandStaffStaffGeometry.Dimensions = .standard) -> [Int] {
        guard hasWrittenGeometry, let bounds = inkBounds(metrics: metrics) else { return [] }
        return dimensions.staffSteps(lower: dimensions.globalInk(bounds.minY), upper: dimensions.globalInk(bounds.maxY))
    }
}
