import Foundation
import SwiftUI

/// A vertical written arpeggio sign; both endpoints use the owning staff's
/// coordinates. The same measured ink drives spacing, clipping and rendering.
struct GrandStaffArpeggioInk: Equatable {
    struct Endpoint: Equatable {
        let staffNumber: Int
        let yStaffSpaces: Double
    }

    /// Local x travels from the tip into the chord. Local y runs left to right.
    /// SMuFL places the up arrow after the last wave and the down arrow before
    /// the first. Align the tip by its ink edge, keeping all overhangs at joins.
    struct Run: Equatable {
        let down: Bool
        let arrow: Path?
        let tile: Path
        let waveStart: Double
        let period: Double
        let width: Double

        init?(_ token: GrandStaffGlyphToken, metrics: GrandStaffEngravingMetrics) {
            let isDown = token == .arpeggiatoDown
            let wave: GrandStaffGlyphToken = isDown ? .wiggleArpeggiatoDown : .wiggleArpeggiatoUp
            let cap: GrandStaffGlyphToken = isDown ? .wiggleArpeggiatoDownArrow : .wiggleArpeggiatoUpArrow
            guard let waveMetrics = metrics.lineGlyphMetrics(for: wave) else { return nil }
            let capMetrics = token == .arpeggiato ? nil : metrics.lineGlyphMetrics(for: cap)
            let bounds = capMetrics?.bounds ?? waveMetrics.bounds
            func path(_ glyph: GrandStaffGlyphToken, pen: Double) -> Path {
                let outline = GrandStaffWrittenTextInk.measure(glyph.glyph, attributes: .init(), musicFont: true,
                    referenceEmStaffSpaces: 4, metrics: metrics.withMusicSizeRatio(1)).path
                let transform = CGAffineTransform(a: isDown ? 1 : -1, b: 0, c: 0, d: -1,
                    tx: pen, ty: bounds.maxY)
                return Path(outline).applying(transform)
            }
            tile = path(wave, pen: isDown ? 0 : waveMetrics.advance)
            down = isDown
            width = bounds.height
            period = waveMetrics.advance
            if let capMetrics {
                // Catalog x bounds are advance-centered, Core Text paths are not.
                let tip = (isDown ? capMetrics.bounds.minX : capMetrics.bounds.maxX) + capMetrics.advance / 2
                arrow = path(cap, pen: isDown ? -tip : tip)
                waveStart = isDown ? capMetrics.advance - tip : tip
            } else {
                arrow = nil
                waveStart = 0
            }
        }
    }

    struct Geometry: Equatable {
        let body: CGRect
        let scale: Double
        let bounds: GrandStaffGlyphBounds
        let enclosure: Path
    }

    let upper: Endpoint
    let lower: Endpoint
    let run: Run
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
        let scale = editorial.scale * inkScale
        guard scale > 0 else { return nil }
        // Leave room for an unscaled arrow even on a second or a single note.
        let height = max(2.2 * inkScale, (run.arrow?.boundingRect.width ?? 0) * scale,
                         requestedBottom - requestedTop)
        let center = (requestedTop + requestedBottom) / 2
        let width = run.width * scale
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([requestedTop, requestedBottom,
            width, height, scale, (absoluteX ?? automaticRight) + relativeX]) else { return nil }
        let body = CGRect(x: 0, y: -height / 2, width: width, height: height)
        let surround = editorial.enclosures.isEmpty ? Path()
            : editorial.enclosure(bounds: body, metrics: .init())
        let extent = surround.isEmpty ? body : body.union(surround.boundingRect)
        let x = (absoluteX ?? (automaticRight - extent.maxX)) + relativeX
        return Geometry(body: body.offsetBy(dx: x, dy: center), scale: scale,
            bounds: .init(minX: x + extent.minX, minY: center - extent.maxY,
                          maxX: x + extent.maxX, maxY: center - extent.minY),
            enclosure: surround.isEmpty ? Path()
                : surround.applying(.init(a: 1, b: 0, c: 0, d: -1, tx: x, ty: center)))
    }
}
