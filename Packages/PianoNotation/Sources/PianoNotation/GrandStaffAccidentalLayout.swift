import Foundation
import MusicCore

/// Independent symbol size and written position; never changes the owning pitch.
struct GrandStaffAccidentalStyle: Equatable {
    let size: ScoreNoteSize?
    let musicSizeRatio: Double?
    let position: GrandStaffWrittenPosition?

    init(attributes: [String: String] = [:], metrics: GrandStaffEngravingMetrics = .init()) {
        size = attributes["size"].flatMap(ScoreNoteSize.init(writtenToken:))
        musicSizeRatio = metrics.explicitMusicSizeRatio(attributes["font-size"])
        position = GrandStaffWrittenPosition(attributes)
    }

    func scale(noteSize: ScoreNoteSize, metrics: GrandStaffEngravingMetrics,
               inheritedMusicSize: Double? = nil) -> Double {
        metrics.noteSizeRatio(size ?? noteSize) * (musicSizeRatio ?? inheritedMusicSize ?? metrics.musicSizeRatio)
    }
}

/// One resolved origin and measured ink rectangle shared by spacing, clipping and drawing.
struct GrandStaffAccidentalLayout: Equatable {
    let xOffsetStaffSpaces: Double
    let staffStep: Double
    let scale: Double
    let bounds: GrandStaffGlyphBounds
    let hasWrittenGeometry: Bool

    init(x: Double, y: Double, scale: Double, glyphBounds: GrandStaffGlyphBounds, hasWrittenGeometry: Bool) {
        xOffsetStaffSpaces = x
        staffStep = y * 2
        self.scale = scale
        bounds = GrandStaffGlyphBounds(
            minX: x + glyphBounds.minX * scale, minY: y + glyphBounds.minY * scale,
            maxX: x + glyphBounds.maxX * scale, maxY: y + glyphBounds.maxY * scale
        )
        self.hasWrittenGeometry = hasWrittenGeometry
    }

    var writtenInkStaffSteps: [Int] { writtenInkStaffSteps(dimensions: .standard) }

    func writtenInkStaffSteps(dimensions: GrandStaffStaffGeometry.Dimensions) -> [Int] {
        guard hasWrittenGeometry else { return [] }
        return dimensions.staffSteps(lower: dimensions.globalInk(bounds.minY), upper: dimensions.globalInk(bounds.maxY))
    }
}
