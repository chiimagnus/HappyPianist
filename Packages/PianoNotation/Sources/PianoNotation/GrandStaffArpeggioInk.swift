import Foundation

/// A vertical written arpeggio sign; both endpoints use the owning staff's
/// coordinates. The same measured ink drives spacing, clipping and rendering.
struct GrandStaffArpeggioInk: Equatable {
    struct Endpoint: Equatable {
        let staffNumber: Int
        let yStaffSpaces: Double
    }

    struct Geometry: Equatable {
        let x: Double
        let baselineY: Double
        let scale: Double
        let bounds: GrandStaffGlyphBounds
    }

    let upper: Endpoint
    let lower: Endpoint
    let glyphBounds: GrandStaffGlyphBounds
    let automaticRight: Double
    let absoluteX: Double?
    let relativeX: Double
    let argb: UInt32?

    func geometry(staffBottomDistance: Double) -> Geometry {
        func y(_ endpoint: Endpoint) -> Double {
            (endpoint.staffNumber >= 2 ? staffBottomDistance : 0) - endpoint.yStaffSpaces
        }
        let requestedTop = y(upper)
        let requestedBottom = y(lower)
        let height = max(2.2, requestedBottom - requestedTop)
        let bottom = (requestedTop + requestedBottom + height) / 2
        let scale = height / glyphBounds.height
        let x = (absoluteX ?? (automaticRight - glyphBounds.maxX * scale)) + relativeX
        let baseline = bottom + glyphBounds.minY * scale
        return Geometry(x: x, baselineY: baseline, scale: scale,
            bounds: .init(minX: x + glyphBounds.minX * scale, minY: bottom - height,
                          maxX: x + glyphBounds.maxX * scale, maxY: bottom))
    }

    // The viewport chooses a bounded inter-staff gap; reserve the union of
    // possible ink, so scrolling and resizing cannot clip a cross-staff sign.
    var horizontalBounds: ClosedRange<Double> {
        let a = geometry(staffBottomDistance: GrandStaffNotationViewportLayoutService.minimumStaffBottomDistance).bounds
        let b = geometry(staffBottomDistance: GrandStaffNotationViewportLayoutService.maximumStaffBottomDistance).bounds
        return min(a.minX, b.minX)...max(a.maxX, b.maxX)
    }
}
