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
        attributes: [[String: String]],
        staffStep: Int,
        automaticStep: Int,
        referenceLeft: Double,
        referenceRight: Double,
        noteScale: Double,
        metrics: GrandStaffEngravingMetrics,
        inheritedARGB: UInt32? = nil
    ) -> [Self] {
        guard count > 0, let bounds = metrics.bounds(for: .augmentationDot) else { return [] }
        var additionalAdvance = 0.0
        return (0 ..< count).map { index in
            let source = index < attributes.count ? attributes[index] : [:]
            let ratio = GrandStaffWrittenFontSize.ratio(source["font-size"])
            let scale = noteScale * ratio
            let position = GrandStaffWrittenPosition(source)
            let automaticX = referenceRight + metrics.dotNoteheadGap - bounds.minX * scale
                + Double(index) * metrics.dotSpacing + additionalAdvance
            // Preserve the established unstyled rhythm spacing; larger dots
            // reserve their additional width before the following automatic dot.
            additionalAdvance += max(0, bounds.width * (scale - noteScale))
            var step = automaticStep
            if staffStep.isMultiple(of: 2) {
                switch source["placement"] {
                case "above": step = staffStep + 1
                case "below": step = staffStep - 1
                default: break
                }
            }
            return Self(
                xOffsetStaffSpaces: position?.x(automatic: automaticX, origin: referenceLeft) ?? automaticX,
                staffStep: 2 * (position?.y(automatic: Double(step) / 2, origin: 4) ?? Double(step) / 2),
                scale: scale,
                argb: GrandStaffWrittenColor.argb(source["color"]) ?? inheritedARGB,
                hasWrittenGeometry: position != nil || ratio != 1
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

    func writtenInkStaffSteps(metrics: GrandStaffEngravingMetrics) -> [Int] {
        guard hasWrittenGeometry, let bounds = inkBounds(metrics: metrics) else { return [] }
        return [floor(bounds.minY * 2), ceil(bounds.maxY * 2)].compactMap { Int(exactly: $0) }
    }
}
