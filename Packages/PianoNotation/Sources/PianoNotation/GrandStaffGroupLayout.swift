import CoreGraphics
import MusicCore

/// Automatic columns use actual visible ink. Explicit source positions remain authoritative.
struct GrandStaffGroupLayout: Equatable {
    struct Entry: Equatable {
        let group: ScoreStaffLayout.GroupSpan
        let automaticX: Double
        let drawsSymbol: Bool
        let name: GrandStaffNameDisplayInk?
    }
    let entries: [Entry]
    let leading: Double

    init(frame: GrandStaffStaffGeometry.Frame, abbreviations: Bool, metrics: GrandStaffEngravingMetrics) {
        guard frame.isRepresentable else { entries = []; leading = 0; return }
        struct Candidate {
            let group: ScoreStaffLayout.GroupSpan
            let index: Int
            let span: Double
            let drawsSymbol: Bool
            let top: Double
            let bottom: Double
            let symbolBounds: ClosedRange<Double>
        }
        let candidates = frame.state.groups.enumerated().compactMap { index, group -> Candidate? in
            let visible = group.staffNumbers.filter { frame.staff($0).prints }
            guard let first = visible.first, let last = visible.last else { return nil }
            let top = Double((frame.staff(first).top - frame.origin) / frame.unit)
            let bottom = Double((frame.staff(last).bottom - frame.origin) / frame.unit)
            let kind = group.symbol?.kind ?? .none
            let dy = -(group.symbol.flatMap { GrandStaffWrittenPosition($0.style) }?.y(automatic: 0, origin: 0) ?? 0)
            let drawsSymbol = visible.count > 1 && kind != .none &&
                GrandStaffStaffGeometry.Dimensions.canRepresent([top + dy, bottom + dy])
            let symbolBounds: ClosedRange<Double>
            if !drawsSymbol { symbolBounds = 0...0 }
            else if kind == .brace {
                // The existing connector renderer fits a four-space em to the
                // staff span; its font size does not inherit the music-note ratio.
                let ink = GrandStaffWrittenTextInk.measure(GrandStaffGlyphToken.brace.glyph,
                    attributes: .init(), musicFont: true, referenceEmStaffSpaces: 4,
                    metrics: metrics.withMusicSizeRatio(1))
                let box = ink.path.boundingBoxOfPath
                let scale = (bottom - top) / 3.988
                guard !ink.path.isEmpty,
                      GrandStaffStaffGeometry.Dimensions.canRepresent([box.minX * scale, box.maxX * scale]) else { return nil }
                symbolBounds = (box.minX * scale)...(box.maxX * scale)
            } else {
                let half = metrics.lineWidth(.bracket, fallback: kind == .line ? 0.12 : 0.22) / 2
                symbolBounds = (-half)...((kind == .line ? 0 : kind == .square ? 0.55 : 0.72) + half)
            }
            let display = abbreviations ? group.abbreviation : group.name
            let name = GrandStaffNameDisplayInk.make(display, staffNumbers: group.staffNumbers, metrics: metrics)
            let nameBounds = name?.placedRuns(in: frame).map { $0.path.boundingBoxOfPath } ?? []
            guard drawsSymbol || !nameBounds.isEmpty else { return nil }
            let upper = ([drawsSymbol ? top + dy : nil].compactMap { $0 } + nameBounds.map { -$0.maxY }).min()!
            let lower = ([drawsSymbol ? bottom + dy : nil].compactMap { $0 } + nameBounds.map { -$0.minY }).max()!
            return .init(group: group, index: index, span: bottom - top, drawsSymbol: drawsSymbol,
                top: upper, bottom: lower, symbolBounds: symbolBounds)
        }.sorted { lhs, rhs in
            if lhs.span != rhs.span { return lhs.span < rhs.span }
            if case .part = lhs.group.identity, case .partGroup = rhs.group.identity { return true }
            if case .partGroup = lhs.group.identity, case .part = rhs.group.identity { return false }
            if case let .partGroup(a, _) = lhs.group.identity, case let .partGroup(b, _) = rhs.group.identity { return a > b }
            return lhs.index < rhs.index
        }
        var occupied: [(top: Double, bottom: Double, left: Double)] = []
        var result: [Entry] = []
        var minX = 0.0
        for candidate in candidates {
            let group = candidate.group
            let collisions = occupied.filter { $0.top <= candidate.bottom && candidate.top <= $0.bottom }
            let automatic = collisions.map { $0.left - 0.5 - candidate.symbolBounds.upperBound }.min() ?? 0
            let x = group.symbol.flatMap { GrandStaffWrittenPosition($0.style) }?.x(automatic: automatic, origin: 0) ?? automatic
            let name = GrandStaffNameDisplayInk.make(abbreviations ? group.abbreviation : group.name,
                staffNumbers: group.staffNumbers, automaticRight: x + candidate.symbolBounds.lowerBound, metrics: metrics)
            let placed = name?.placedRuns(in: frame) ?? []
            let left = min(x + candidate.symbolBounds.lowerBound, placed.map { $0.path.boundingBoxOfPath.minX }.min() ?? x)
            occupied.append((candidate.top, candidate.bottom, left))
            result.append(.init(group: group, automaticX: automatic, drawsSymbol: candidate.drawsSymbol, name: name))
            minX = min(minX, left)
        }
        entries = result
        if result.count == 1, let only = result.first, only.name == nil {
            let x = only.group.symbol.flatMap { GrandStaffWrittenPosition($0.style) }?.x(automatic: 0, origin: 0) ?? 0
            leading = max(0, -x)
        } else { leading = -minX }
    }
}
