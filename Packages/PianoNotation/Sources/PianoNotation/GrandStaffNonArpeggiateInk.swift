import Foundation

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

        var bounds: GrandStaffGlyphBounds {
            let halfStroke = GrandStaffNonArpeggiateInk.lineWidth / 2
            return .init(minX: min(upperX, lowerX) - halfStroke,
                         minY: min(upperY, lowerY) - halfStroke,
                         maxX: max(upperX, lowerX) + GrandStaffNonArpeggiateInk.hook + halfStroke,
                         maxY: max(upperY, lowerY) + halfStroke)
        }
    }

    static let hook = 0.45
    static let lineWidth = 0.10
    let upper: Endpoint
    let lower: Endpoint
    let argb: UInt32?

    func geometry(staffBottomDistance: Double, collisionLevel: Int) -> Geometry {
        func y(_ endpoint: Endpoint) -> Double {
            (endpoint.staffNumber >= 2 ? staffBottomDistance : 0) - endpoint.yStaffSpaces
        }
        return Geometry(upperX: upper.resolvedX(collisionLevel: collisionLevel),
                        lowerX: lower.resolvedX(collisionLevel: collisionLevel),
                        upperY: y(upper), lowerY: y(lower))
    }

    func horizontalBounds(collisionLevel: Int) -> ClosedRange<Double> {
        let bounds = geometry(staffBottomDistance: 0, collisionLevel: collisionLevel).bounds
        return bounds.minX...bounds.maxX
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
