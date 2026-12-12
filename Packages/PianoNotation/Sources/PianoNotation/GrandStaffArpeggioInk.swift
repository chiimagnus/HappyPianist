import Foundation
import SwiftUI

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
        let widthScale: Double
        let bounds: GrandStaffGlyphBounds
        let enclosure: Path
    }

    let upper: Endpoint
    let lower: Endpoint
    let glyphBounds: GrandStaffGlyphBounds
    let automaticRight: Double
    let absoluteX: Double?
    let relativeX: Double
    let argb: UInt32?
    var editorial: GrandStaffEditorialStyle = .init()

    func geometry(staffBottomDistance: Double) -> Geometry {
        func y(_ endpoint: Endpoint) -> Double {
            (endpoint.staffNumber >= 2 ? staffBottomDistance : 0) - endpoint.yStaffSpaces
        }
        let requestedTop = y(upper)
        let requestedBottom = y(lower)
        let height = max(2.2, requestedBottom - requestedTop)
        let bottom = (requestedTop + requestedBottom + height) / 2
        let scale = height / glyphBounds.height
        // The arpeggiation must continue to cover all owning pitches.
        // Change the transverse ink size, not its written pitch extent.
        let widthScale = editorial.scale
        let left = glyphBounds.minX * scale * widthScale
        let right = glyphBounds.maxX * scale * widthScale
        let body = CGRect(x: left, y: -bottom, width: right - left, height: height)
        let surround = editorial.enclosures.isEmpty ? Path()
            : editorial.enclosure(bounds: body, metrics: .init())
        let extent = surround.isEmpty ? body : body.union(surround.boundingRect)
        let x = (absoluteX ?? (automaticRight - (surround.isEmpty ? right : extent.maxX))) + relativeX
        let baseline = bottom + glyphBounds.minY * scale
        return Geometry(x: x, baselineY: baseline, scale: scale, widthScale: widthScale,
            bounds: .init(minX: x + (surround.isEmpty ? left : extent.minX),
                          minY: surround.isEmpty ? bottom - height : -extent.maxY,
                          maxX: x + (surround.isEmpty ? right : extent.maxX),
                          maxY: surround.isEmpty ? bottom : -extent.minY),
            enclosure: surround.isEmpty ? Path()
                : surround.applying(.init(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0)))
    }

    // The viewport chooses a bounded inter-staff gap; reserve the union of
    // possible ink, so scrolling and resizing cannot clip a cross-staff sign.
    var horizontalBounds: ClosedRange<Double> {
        let a = geometry(staffBottomDistance: GrandStaffNotationViewportLayoutService.minimumStaffBottomDistance).bounds
        let b = geometry(staffBottomDistance: GrandStaffNotationViewportLayoutService.maximumStaffBottomDistance).bounds
        return min(a.minX, b.minX)...max(a.maxX, b.maxX)
    }
}
