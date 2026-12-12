import MusicCore

/// Resolved ink at one written boundary. Spacing and the renderer consume
/// the same strokes, including independent styles on the two staves.
struct GrandStaffBarlineAppearance: Equatable, Sendable {
    struct Layer: Equatable, Sendable {
        let ink: GrandStaffBarlineInk
        let argb: UInt32?
        let offset: Double
    }

    struct Wing: Equatable, Sendable {
        let offset: Double
        let width: Double
        let direction: ScoreWrittenBarline.RepeatDirection
        let curved: Bool
        let argb: UInt32?

        static let reach = 1.65
        static let rise = 1.2

        var side: Double { direction == .forward ? 1 : -1 }
        var horizontalExtent: Double {
            max(abs(offset), abs(offset + side * Self.reach)) + width / 2
        }
    }

    let layers: [Layer]
    let forward: Bool
    let backward: Bool
    var wings: [Wing] = []
    var repeatDotFontRatio: Double = 1

    var repeatDotOffset: Double { strokeExtent + 0.35 * repeatDotFontRatio }

    var strokeExtent: Double {
        layers.map { abs($0.offset) + $0.ink.horizontalExtent }.max() ?? 0
    }

    var horizontalExtent: Double {
        max(strokeExtent + (forward || backward ? 0.65 * repeatDotFontRatio : 0),
            wings.map(\.horizontalExtent).max() ?? 0)
    }

    var isVisible: Bool { !layers.isEmpty || forward || backward }
}

enum GrandStaffBarlineLayout {
    struct Boundary: Equatable, Sendable {
        let staffNumber: Int?
        let appearance: GrandStaffBarlineAppearance
    }

    static func prepare(
        implicitTicks: Set<Int>,
        written: [ScoreWrittenBarline],
        marks: [ScoreNotationProjection.Mark],
        metrics: GrandStaffEngravingMetrics = .init()
    ) -> [Int: [Boundary]] {
        let writtenByTick = Dictionary(grouping: written, by: \.tick)
        let repeats = Dictionary(grouping: marks.filter {
            $0.kind == .repeatForward || $0.kind == .repeatBackward
        }, by: \.tick)
        let ticks = implicitTicks.union(writtenByTick.keys).union(repeats.keys)
        return Dictionary(uniqueKeysWithValues: ticks.map { tick in
            let declarations = writtenByTick[tick] ?? []
            let repeatMarks = repeats[tick] ?? []
            func staffAppearance(_ staff: Int) -> GrandStaffBarlineAppearance? {
                let local = declarations.filter { $0.staff == nil || $0.staff == staff }
                let localMarks = repeatMarks.filter { $0.staff == nil || $0.staff == staff }
                guard implicitTicks.contains(tick) || !local.isEmpty || !localMarks.isEmpty else { return nil }
                let forward = local.contains { $0.repeatDirection == .forward }
                    || localMarks.contains { $0.kind == .repeatForward }
                let backward = local.contains { $0.repeatDirection == .backward }
                    || localMarks.contains { $0.kind == .repeatBackward }

                // A left/right declaration that contains only an ending does
                // not erase the explicit style at the same shared boundary.
                let explicit = local.filter { $0.styleToken != nil || $0.repeatDirection != nil }
                var inks: [GrandStaffBarlineAppearance.Layer] = []
                for source in explicit {
                    let layer = GrandStaffBarlineAppearance.Layer(
                        ink: .init(style: source.style, metrics: metrics),
                        argb: GrandStaffWrittenColor.argb(source.colorToken), offset: 0)
                    if !layer.ink.strokes.isEmpty && !inks.contains(layer) {
                        inks.append(layer)
                    }
                }
                if explicit.isEmpty {
                    let style: ScoreWrittenBarline.Style = forward ? .heavyLight : backward ? .lightHeavy : .regular
                    inks = [.init(ink: .init(style: style, metrics: metrics), argb: nil, offset: 0)]
                }
                // Opposing standard repeats share their thick center stroke.
                if forward && backward,
                   (explicit.isEmpty || (inks.count == 2
                    && inks[0].argb == inks[1].argb
                    && inks.contains(where: { $0.ink == .init(style: .lightHeavy, metrics: metrics) })
                    && inks.contains(where: { $0.ink == .init(style: .heavyLight, metrics: metrics) }))) {
                    inks = [.init(ink: .joinedRepeats(metrics: metrics), argb: inks.first?.argb, offset: 0)]
                } else if inks.count > 1 {
                    // Preserve distinct explicit boundary appearances without
                    // drawing coincident strokes over one another.
                    let gap = 0.4
                    let width = inks.reduce(0.0) { $0 + 2 * $1.ink.horizontalExtent }
                        + Double(inks.count - 1) * gap
                    var x = -width / 2
                    inks = inks.map { layer in
                        let extent = layer.ink.horizontalExtent
                        defer { x += 2 * extent + gap }
                        return .init(ink: layer.ink, argb: layer.argb, offset: x + extent)
                    }
                }
                var wings: [GrandStaffBarlineAppearance.Wing] = []
                for source in local {
                    let shape = source.repeatWing
                    guard shape != .none, let direction = source.repeatDirection else { continue }
                    let argb = GrandStaffWrittenColor.argb(source.colorToken)
                    let sourceInk = GrandStaffBarlineInk(style: source.style, metrics: metrics)
                    let merged = source.style == .lightHeavy || source.style == .heavyLight
                    guard let layer = inks.first(where: {
                        $0.argb == argb && ($0.ink == sourceInk || (merged && $0.ink == .joinedRepeats(metrics: metrics)))
                    }) else { continue }
                    let side: Double = direction == .forward ? 1 : -1
                    let full = layer.ink.strokes.filter { $0.range == .full }
                    guard let primary = full.max(by: {
                        $0.width == $1.width ? side * $0.offset > side * $1.offset : $0.width < $1.width
                    }) else { continue }
                    var strokes = [primary]
                    if shape == .doubleStraight || shape == .doubleCurved,
                       let secondary = full.filter({ $0 != primary }).max(by: { side * $0.offset < side * $1.offset }) {
                        strokes.append(secondary)
                    }
                    for stroke in strokes {
                        let wing = GrandStaffBarlineAppearance.Wing(offset: layer.offset + stroke.offset,
                            width: stroke.width, direction: direction,
                            curved: shape == .curved || shape == .doubleCurved, argb: layer.argb)
                        if !wings.contains(wing) { wings.append(wing) }
                    }
                }
                return .init(layers: inks, forward: forward, backward: backward, wings: wings,
                    repeatDotFontRatio: forward || backward ? metrics.musicSizeRatio : 1)
            }

            let upper = staffAppearance(1)
            let lower = staffAppearance(2)
            if let upper, upper == lower {
                return (tick, [Boundary(staffNumber: nil, appearance: upper)])
            }
            return (tick, [upper.map { Boundary(staffNumber: 1, appearance: $0) },
                           lower.map { Boundary(staffNumber: 2, appearance: $0) }].compactMap { $0 })
        })
    }
}
