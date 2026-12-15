import CoreGraphics
import MusicCore
import SwiftUI

/// A measured single-note slide, with its note-side endpoint at the origin.
/// Coordinates are score-global staff spaces, positive y upward; paper and scrolling share the path.
struct GrandStaffPitchGestureInk: Equatable {
    let path: Path
    let bounds: GrandStaffGlyphBounds
    let precedesNote: Bool
    let dimensions: GrandStaffStaffGeometry.Dimensions

    init?(appearance: ScoreArticulationAppearance, metrics: GrandStaffEngravingMetrics,
          dimensions: GrandStaffStaffGeometry.Dimensions = .standard) {
        guard dimensions.inkScale > 0, let kind = appearance.writtenArticulation,
              let gesture = appearance.pitchGesture else { return nil }
        // The format does not prescribe defaults for these optional declarations.
        let shape = gesture.shape ?? .curved
        let lineType = gesture.lineType ?? .solid
        let precedes: Bool
        let farIsAbove: Bool
        switch kind {
        case .scoop: precedes = true; farIsAbove = false
        case .plop: precedes = true; farIsAbove = true
        case .doit: precedes = false; farIsAbove = true
        case .falloff: precedes = false; farIsAbove = false
        default: return nil
        }
        let scale = metrics.musicFontRatio(appearance.style.fontSize) * metrics.editorialScale(appearance.editorial)
            * dimensions.inkScale
        // Invalid products are not an omitted size declaration.
        guard scale.isFinite, scale > 0 else { return nil }
        // MusicXML names qualitative lengths, without prescribing numeric dimensions.
        let length: Double = switch gesture.length ?? .medium { case .short: 1.2; case .medium: 1.8; case .long: 2.7 }
        let far = CGPoint(x: (precedes ? -1 : 1) * length,
                          y: (farIsAbove ? 1 : -1) * length * 0.65)
        let start = precedes ? far : .zero
        let end = precedes ? .zero : far
        let control = CGPoint(x: far.x / 2, y: shape == .curved ? 0 : far.y / 2)
        let geometry = GrandStaffCurveGeometry(start: start, end: end, quadraticControl: control)
        let centerline = CGMutablePath()
        centerline.move(to: start)
        if lineType == .wavy {
            for point in geometry.wavePoints(spacing: 1).dropFirst() { centerline.addLine(to: point) }
        } else if shape == .curved {
            centerline.addQuadCurve(to: end, control: control)
        } else {
            centerline.addLine(to: end)
        }
        let stroke: CGPath
        switch lineType {
        case .dashed:
            // Normalize global distances into this unit path. A dash/gap longer
            // than the entire path is equivalent to the bounded value below.
            let budget = abs(far.x) + abs(far.y)
            func normalized(_ value: Double?, fallback: Double) -> Double? {
                guard let value else { return fallback }
                guard value.isFinite, value > 0 else { return nil }
                let global = value / 10
                guard global > 0 else { return nil }
                // Comparing before division also handles a tiny positive scale
                // without overflowing a physically equivalent full-path dash.
                if global >= budget * scale { return budget }
                let local = global / scale
                return local.isFinite && local > 0 ? local : nil
            }
            guard let dash = normalized(gesture.dashLength, fallback: 0.45),
                  let space = normalized(gesture.spaceLength, fallback: 0.3) else { return nil }
            // A finite source decimal can still request an unbounded number of
            // native segments. Match the shared curve sampler's work budget.
            guard dash + space >= budget / 8192 else { return nil }
            stroke = centerline.copy(dashingWithPhase: 0, lengths: [dash, space])
        case .dotted:
            stroke = centerline.copy(dashingWithPhase: 0, lengths: [0.001, 0.35])
        case .solid, .wavy:
            stroke = centerline
        }
        let path = CGMutablePath()
        path.addPath(stroke.copy(strokingWithWidth: 0.12,
            lineCap: lineType == .dashed ? .butt : .round, lineJoin: .round, miterLimit: 2))
        path.addPath(metrics.editorialEnclosurePath(bounds: path.boundingBoxOfPath,
            editorial: appearance.editorial).cgPath)
        let unitBox = path.boundingBoxOfPath
        let coordinates = [unitBox.minX, unitBox.minY, unitBox.maxX, unitBox.maxY, unitBox.width, unitBox.height]
            .map { $0 * scale }
        // Canvas dimensions eventually use native Int pixels. Check that both
        // endpoints and their difference remain representable before transforming
        // the path; this is a platform bound, not a limit on declared font size.
        guard coordinates.allSatisfy({ value in
            value.isFinite && Int(exactly: ceil(abs(value) * 2 * GrandStaffNotationViewportLayoutService.maximumLineSpacing)) != nil
        }) else { return nil }
        let globalPath = Path(path).applying(.init(scaleX: scale, y: scale))
        let box = globalPath.boundingRect
        guard !box.isEmpty, !box.isNull,
              [box.minX, box.minY, box.maxX, box.maxY, box.width, box.height].allSatisfy(\.isFinite) else { return nil }
        self.path = globalPath
        self.bounds = .init(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY)
        self.precedesNote = precedes
        self.dimensions = dimensions
    }
}
