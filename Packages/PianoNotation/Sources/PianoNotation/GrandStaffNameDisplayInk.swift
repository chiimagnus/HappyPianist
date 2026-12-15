import CoreGraphics
import MusicCore

/// Shared shaping for part and group labels, including explicitly empty displays.
struct GrandStaffNameDisplayInk: Equatable {
    struct Run: Equatable {
        let ink: GrandStaffWrittenTextInk
        let style: ScoreWrittenStyle
        let x: Double
    }
    let staffNumbers: [Int]
    let runs: [Run]
    let leftExtent: Double

    static func make(_ name: ScorePrintLayout.NameDisplay?, staffNumbers: [Int],
                     automaticRight: Double = 0, metrics: GrandStaffEngravingMetrics) -> Self? {
        guard let name, name.isVisible else { return nil }
        let shaped: [(ink: GrandStaffWrittenTextInk, style: ScoreWrittenStyle, automaticBaseline: Bool)] = name.runs.compactMap { run in
            let text: String
            if run.isAccidental {
                guard let glyph = run.accidental?.glyph else { return nil }
                text = glyph
            } else { text = run.text }
            let automaticBaseline = run.style.verticalAlignment == nil && !run.style.declaredFields.contains(.verticalAlignment)
            var attributes = run.isAccidental ? metrics.wordAttributes(run.style) : run.style
            if automaticBaseline { attributes.verticalAlignment = .baseline }
            let referenceEm: Double
            let normalization: Double
            if run.isAccidental {
                // Accidental text belongs to the label's text size. Numeric
                // point sizes keep the same absolute music-font calibration.
                if case .points = attributes.fontSize {
                    referenceEm = 4; normalization = 1
                } else {
                    referenceEm = 0.85
                    normalization = metrics.musicFontRatio(attributes.fontSize) /
                        metrics.wordFontRatio(attributes.fontSize, referenceEmStaffSpaces: referenceEm)
                }
            } else { referenceEm = 0.85; normalization = 1 }
            let ratio = run.isAccidental ? metrics.musicFontRatio(attributes.fontSize) / normalization
                : metrics.wordFontRatio(metrics.wordAttributes(attributes).fontSize, referenceEmStaffSpaces: referenceEm)
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([referenceEm * ratio]) else { return nil }
            return (GrandStaffWrittenTextInk.measure(text, attributes: attributes,
                musicFont: run.isAccidental, referenceEmStaffSpaces: referenceEm, metrics: metrics,
                normalizedBy: normalization), run.style, automaticBaseline)
        }
        guard shaped.contains(where: { !$0.ink.path.isEmpty }) else { return nil }
        let baselineBounds = shaped.filter { $0.automaticBaseline && !$0.ink.path.isEmpty }
            .reduce(CGRect.null) { $0.union($1.ink.path.boundingBoxOfPath) }
        let sharedAlignmentY = baselineBounds.isNull ? 0 : baselineBounds.midY
        var pen = automaticRight - 0.5 - shaped.reduce(0.0) { $0 + $1.ink.advance }
        let runs: [Run] = shaped.compactMap { run in
            let automatic = pen + run.ink.alignmentPoint.x
            pen += run.ink.advance
            guard !run.ink.path.isEmpty else { return nil }
            let anchor = GrandStaffWrittenPosition(run.style)?.x(automatic: automatic, origin: 0) ?? automatic
            let x = anchor - run.ink.alignmentPoint.x
            let box = run.ink.path.boundingBoxOfPath
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([x, x + box.minX, x + box.maxX]) else { return nil }
            let ink = run.automaticBaseline ? GrandStaffWrittenTextInk(path: run.ink.path,
                advance: run.ink.advance, alignmentPoint: .init(x: run.ink.alignmentPoint.x, y: sharedAlignmentY)) : run.ink
            return .init(ink: ink, style: run.style, x: x)
        }
        guard !runs.isEmpty else { return nil }
        let left = runs.map { -($0.x + $0.ink.path.boundingBoxOfPath.minX) }.max() ?? 0
        return .init(staffNumbers: staffNumbers, runs: runs, leftExtent: max(0, left))
    }

    /// Global staff spaces relative to the frame origin, with positive y upwards.
    func placedRuns(in frame: GrandStaffStaffGeometry.Frame) -> [(path: CGPath, color: UInt32?)] {
        let visible = staffNumbers.filter { frame.staff($0).prints }
        guard let first = visible.first, let last = visible.last, frame.isRepresentable else { return [] }
        let top = Double((frame.staff(first).top - frame.origin) / frame.unit)
        let bottom = Double((frame.staff(last).bottom - frame.origin) / frame.unit)
        let automaticY = -(bottom - top) / 2
        return runs.compactMap { run in
            let y = GrandStaffWrittenPosition(run.style)?.y(automatic: automaticY, origin: 0) ?? automaticY
            let baseline = -top + y - run.ink.alignmentPoint.y
            let box = run.ink.path.boundingBoxOfPath
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([baseline, baseline + box.minY, baseline + box.maxY]) else { return nil }
            var transform = CGAffineTransform(translationX: run.x, y: baseline)
            return run.ink.path.copy(using: &transform).map { ($0, run.style.color) }
        }
    }
}
