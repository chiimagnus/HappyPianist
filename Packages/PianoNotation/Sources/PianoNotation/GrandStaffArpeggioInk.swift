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
    var automaticRight: Double
    let absoluteX: Double?
    let relativeX: Double
    let argb: UInt32?
    var editorial: GrandStaffEditorialStyle = .init()
    var inkScale: Double = 1
    var layoutOrder: Int = 0
    var horizontalBounds: ClosedRange<Double>?

    func geometry(staffBottom: (Int) -> Double) -> Geometry? {
        func y(_ endpoint: Endpoint) -> Double {
            staffBottom(endpoint.staffNumber) - endpoint.yStaffSpaces
        }
        let requestedTop = y(upper)
        let requestedBottom = y(lower)
        guard inkScale > 0 else { return nil }
        let height = max(2.2 * inkScale, requestedBottom - requestedTop)
        let center = (requestedTop + requestedBottom) / 2
        let bottom = center + height / 2
        let scale = height / glyphBounds.height
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([requestedTop, requestedBottom, height,
            scale, (absoluteX ?? automaticRight) + relativeX]) else { return nil }
        // The arpeggiation must continue to cover all owning pitches.
        // Change the transverse ink size, not its written pitch extent.
        let widthScale = editorial.scale * inkScale
        let left = glyphBounds.minX * widthScale
        let right = glyphBounds.maxX * widthScale
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([left, right, right - left, widthScale]) else { return nil }
        let body = CGRect(x: left, y: -height / 2, width: right - left, height: height)
        let surround = editorial.enclosures.isEmpty ? Path()
            : editorial.enclosure(bounds: body, metrics: .init())
        let extent = surround.isEmpty ? body : body.union(surround.boundingRect)
        let x = (absoluteX ?? (automaticRight - (surround.isEmpty ? right : extent.maxX))) + relativeX
        let baseline = bottom + glyphBounds.minY * scale
        return Geometry(x: x, baselineY: baseline, scale: scale, widthScale: widthScale,
            bounds: .init(minX: x + (surround.isEmpty ? left : extent.minX),
                          minY: surround.isEmpty ? bottom - height : center - extent.maxY,
                          maxX: x + (surround.isEmpty ? right : extent.maxX),
                          maxY: surround.isEmpty ? bottom : center - extent.minY),
            enclosure: surround.isEmpty ? Path()
                : surround.applying(.init(a: 1, b: 0, c: 0, d: -1, tx: x, ty: center)))
    }

}
