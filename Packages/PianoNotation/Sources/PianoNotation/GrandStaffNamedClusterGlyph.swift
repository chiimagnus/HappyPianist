import MusicCore

enum GrandStaffNamedClusterKind: Equatable {
    enum Role: Equatable { case bottom, middle, top }
    case primitive(rounded: Bool, filled: Bool)
    case fixed(steps: Int)
    case component(family: String, role: Role)
}

extension ScoreNamedClusterGlyph {
    var kind: GrandStaffNamedClusterKind {
        switch self {
        case .noteheadClusterSquareWhite: .primitive(rounded: false, filled: false)
        case .noteheadClusterSquareBlack: .primitive(rounded: false, filled: true)
        case .noteheadClusterRoundWhite: .primitive(rounded: true, filled: false)
        case .noteheadClusterRoundBlack: .primitive(rounded: true, filled: true)
        default:
            if rawValue.hasSuffix("2nd") {
                .fixed(steps: 1)
            } else if rawValue.hasSuffix("3rd") {
                .fixed(steps: 2)
            } else if rawValue.hasSuffix("Bottom") {
                .component(family: String(rawValue.dropLast("Bottom".count)), role: .bottom)
            } else if rawValue.hasSuffix("Middle") {
                .component(family: String(rawValue.dropLast("Middle".count)), role: .middle)
            } else {
                .component(family: String(rawValue.dropLast("Top".count)), role: .top)
            }
        }
    }

    var glyphToken: GrandStaffGlyphToken? {
        GrandStaffGlyphToken(rawValue: rawValue)
    }

    /// Fixed glyphs are registered to the lowest pitch. Complete component
    /// declarations assemble a continuous measured body over the written span.
    func assembly(
        span: GrandStaffNoteheadInk.ClusterSpan?, staffStep: Int,
        noteSize: ScoreNoteSize, metrics: GrandStaffEngravingMetrics
    ) -> GrandStaffEnclosedGlyph? {
        guard let token = glyphToken else { return nil }
        let scale = metrics.glyphScale(size: noteSize)
        let low = Double((span?.minimumStaffStep ?? staffStep) - staffStep) / (2 * scale)
        var components: [GrandStaffEnclosedGlyph.Component] = [.init(token: token, x: 0, y: 0, scale: 1)]
        if let span {
            switch kind {
            case .primitive: return nil
            case .fixed:
                components = [.init(token: token, x: 0, y: low, scale: 1)]
            case let .component(family, _):
                guard let bottom = GrandStaffGlyphToken(rawValue: family + "Bottom"),
                      let middle = GrandStaffGlyphToken(rawValue: family + "Middle"),
                      let top = GrandStaffGlyphToken(rawValue: family + "Top") else { return nil }
                let high = Double(span.maximumStaffStep - staffStep) / (2 * scale)
                // Keep the caps registered to the written end pitches, including
                // cue sizes. Intermediate pieces overlap rather than leaving seams.
                let intervals = max(1, Int(((high - low) / 0.5).rounded(.up)))
                components = (0...intervals).map { index in
                    let glyph = index == 0 ? bottom : index == intervals ? top : middle
                    return .init(token: glyph, x: 0, y: low + (high - low) * Double(index) / Double(intervals), scale: 1)
                }
            }
        }
        var extent: GrandStaffGlyphBounds?
        for component in components {
            guard let bounds = metrics.bounds(for: component.token) else { return nil }
            let shifted = GrandStaffGlyphBounds(minX: bounds.minX, minY: bounds.minY + component.y,
                                               maxX: bounds.maxX, maxY: bounds.maxY + component.y)
            extent = extent.map {
                .init(minX: min($0.minX, shifted.minX), minY: min($0.minY, shifted.minY),
                      maxX: max($0.maxX, shifted.maxX), maxY: max($0.maxY, shifted.maxY))
            } ?? shifted
        }
        guard let extent else { return nil }
        return .init(bounds: extent, components: components)
    }
}
