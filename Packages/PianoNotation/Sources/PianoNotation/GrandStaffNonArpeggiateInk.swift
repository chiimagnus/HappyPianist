import Foundation
import SwiftUI

/// The written endpoints of one bracket; independent coordinates resolve into
/// one continuous ink path, shared by spacing, viewport and drawing.
struct GrandStaffNonArpeggiateInk: Equatable {
    struct Endpoint: Equatable {
        let staffNumber: Int
        let yStaffSpaces: Double
        let x: Double
        let isAbsoluteX: Bool

        func resolvedX(collisionLevel: Int) -> Double {
            x - (isAbsoluteX ? 0 : Double(collisionLevel) * 0.7)
        }
    }

    struct Geometry: Equatable {
        let upperX: Double
        let lowerX: Double
        let upperY: Double
        let lowerY: Double
        let hook: Double
        let lineWidth: Double
        let enclosure: Path

        var bounds: GrandStaffGlyphBounds {
            let halfStroke = lineWidth / 2
            let left = min(upperX, lowerX) - halfStroke
            let right = max(upperX, lowerX) + hook + halfStroke
            let top = min(upperY, lowerY) - halfStroke
            let bottom = max(upperY, lowerY) + halfStroke
            guard !enclosure.isEmpty else {
                return .init(minX: left, minY: top, maxX: right, maxY: bottom)
            }
            let extent = enclosure.boundingRect
            return .init(minX: min(left, extent.minX), minY: min(top, extent.minY),
                         maxX: max(right, extent.maxX), maxY: max(bottom, extent.maxY))
        }
    }

    static let hook = 0.45
    static let lineWidth = 0.10
    let upper: Endpoint
    let lower: Endpoint
    let argb: UInt32?
    var editorial: GrandStaffEditorialStyle = .init()
    var inkScale: Double = 1
    var horizontalBounds: ClosedRange<Double>?

    func geometry(staffBottom: (Int) -> Double, collisionLevel: Int) -> Geometry? {
        func y(_ endpoint: Endpoint) -> Double {
            staffBottom(endpoint.staffNumber) - endpoint.yStaffSpaces
        }
        guard inkScale > 0 else { return nil }
        let hook = Self.hook * editorial.scale * inkScale
        let lineWidth = Self.lineWidth * editorial.scale * inkScale
        let a = upper.resolvedX(collisionLevel: collisionLevel), b = lower.resolvedX(collisionLevel: collisionLevel)
        let top = y(upper), bottom = y(lower)
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([a, b, top, bottom, bottom - top,
            hook, lineWidth]) else { return nil }
        let center = (top + bottom) / 2
        let body = CGRect(x: min(a, b) - lineWidth / 2, y: -abs(bottom - top) / 2 - lineWidth / 2,
            width: abs(a - b) + hook + lineWidth, height: abs(bottom - top) + lineWidth)
        let surround = editorial.enclosures.isEmpty ? Path() : editorial.enclosure(bounds: body, metrics: .init())
        let padding = surround.isEmpty || upper.isAbsoluteX || lower.isAbsoluteX ? 0
            : max(0, surround.boundingRect.maxX - body.maxX)
        return Geometry(upperX: a - padding, lowerX: b - padding,
                        upperY: top, lowerY: bottom, hook: hook, lineWidth: lineWidth,
                        enclosure: surround.isEmpty ? Path() :
                            surround.applying(.init(a: 1, b: 0, c: 0, d: -1, tx: -padding, ty: center)))
    }

}

extension GrandStaffNotationMark {
    var verticalMarkHorizontalBounds: ClosedRange<Double>? {
        arpeggioInk?.horizontalBounds ?? nonArpeggiateInk?.horizontalBounds
    }

    func verticalMarkBounds(staffBottom: (Int) -> Double) -> GrandStaffGlyphBounds? {
        arpeggioInk?.geometry(staffBottom: staffBottom)?.bounds
            ?? nonArpeggiateInk?.geometry(staffBottom: staffBottom, collisionLevel: collisionLevel)?.bounds
    }
}
