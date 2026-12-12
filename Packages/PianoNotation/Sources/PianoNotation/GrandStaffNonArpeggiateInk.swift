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

    func geometry(staffBottomDistance: Double, collisionLevel: Int) -> Geometry {
        func y(_ endpoint: Endpoint) -> Double {
            (endpoint.staffNumber >= 2 ? staffBottomDistance : 0) - endpoint.yStaffSpaces
        }
        let hook = Self.hook * editorial.scale
        let lineWidth = Self.lineWidth * editorial.scale
        let a = upper.resolvedX(collisionLevel: collisionLevel), b = lower.resolvedX(collisionLevel: collisionLevel)
        let top = y(upper), bottom = y(lower)
        let body = CGRect(x: min(a, b) - lineWidth / 2, y: -max(top, bottom) - lineWidth / 2,
            width: abs(a - b) + hook + lineWidth, height: abs(bottom - top) + lineWidth)
        let surround = editorial.enclosures.isEmpty ? Path() : editorial.enclosure(bounds: body, metrics: .init())
        let padding = surround.isEmpty || upper.isAbsoluteX || lower.isAbsoluteX ? 0
            : max(0, surround.boundingRect.maxX - body.maxX)
        return Geometry(upperX: a - padding, lowerX: b - padding,
                        upperY: top, lowerY: bottom, hook: hook, lineWidth: lineWidth,
                        enclosure: surround.isEmpty ? Path() :
                            surround.applying(.init(a: 1, b: 0, c: 0, d: -1, tx: -padding, ty: 0)))
    }

    func horizontalBounds(collisionLevel: Int) -> ClosedRange<Double> {
        let bounds = geometry(staffBottomDistance: 0, collisionLevel: collisionLevel).bounds
        guard !editorial.enclosures.isEmpty else { return bounds.minX...bounds.maxX }
        let a = geometry(staffBottomDistance: GrandStaffNotationViewportLayoutService.minimumStaffBottomDistance,
            collisionLevel: collisionLevel).bounds
        let b = geometry(staffBottomDistance: GrandStaffNotationViewportLayoutService.maximumStaffBottomDistance,
            collisionLevel: collisionLevel).bounds
        return min(bounds.minX, a.minX, b.minX)...max(bounds.maxX, a.maxX, b.maxX)
    }
}

extension GrandStaffNotationMark {
    var verticalMarkHorizontalBounds: ClosedRange<Double>? {
        arpeggioInk?.horizontalBounds ?? nonArpeggiateInk?.horizontalBounds(collisionLevel: collisionLevel)
    }

    func verticalMarkBounds(staffBottomDistance: Double) -> GrandStaffGlyphBounds? {
        arpeggioInk?.geometry(staffBottomDistance: staffBottomDistance).bounds
            ?? nonArpeggiateInk?.geometry(staffBottomDistance: staffBottomDistance, collisionLevel: collisionLevel).bounds
    }
}
