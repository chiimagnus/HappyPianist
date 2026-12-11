import MusicCore

/// Shared stroke geometry for spacing and drawing, in staff spaces.
struct GrandStaffBarlineInk: Equatable, Sendable {
    enum VerticalRange: Equatable, Sendable {
        case full, tick, short
    }

    struct Stroke: Equatable, Sendable {
        let offset: Double
        let width: Double
        let type: ScoreWrittenLineType
        let range: VerticalRange
    }

    let strokes: [Stroke]

    private init(strokes: [Stroke]) {
        self.strokes = strokes
    }

    static func joinedRepeats(metrics: GrandStaffEngravingMetrics = .init()) -> Self {
        let thin = metrics.lineWidth("light barline", fallback: 0.16)
        let thick = metrics.lineWidth("heavy barline", fallback: 0.50)
        let offset = (thin + thick) / 2 + 0.40
        return .init(strokes: [
            .init(offset: -offset, width: thin, type: .solid, range: .full),
            .init(offset: 0, width: thick, type: .solid, range: .full),
            .init(offset: offset, width: thin, type: .solid, range: .full)
        ])
    }

    init(style: ScoreWrittenBarline.Style, metrics: GrandStaffEngravingMetrics = .init()) {
        let thin = metrics.lineWidth("light barline", fallback: 0.16)
        let thick = metrics.lineWidth("heavy barline", fallback: 0.50)
        let gap = 0.40

        func single(_ width: Double, _ type: ScoreWrittenLineType = .solid,
                    _ range: VerticalRange = .full) -> [Stroke] {
            [.init(offset: 0, width: width, type: type, range: range)]
        }

        func pair(_ left: Double, _ right: Double) -> [Stroke] {
            // Center the complete ink bounds, rather than the two centerlines.
            return [
                .init(offset: -(gap + right) / 2, width: left, type: .solid, range: .full),
                .init(offset: (gap + left) / 2, width: right, type: .solid, range: .full)
            ]
        }

        strokes = switch style {
        case .regular: single(thin)
        case .dotted: single(thin, .dotted)
        case .dashed: single(thin, .dashed)
        case .heavy: single(thick)
        case .lightLight: pair(thin, thin)
        case .lightHeavy: pair(thin, thick)
        case .heavyLight: pair(thick, thin)
        case .heavyHeavy: pair(thick, thick)
        case .tick: single(thin, .solid, .tick)
        case .short: single(thin, .solid, .short)
        case .none: []
        }
    }

    var horizontalExtent: Double {
        strokes.map { abs($0.offset) + $0.width / 2 }.max() ?? 0
    }
}
