import MusicCore
import SwiftUI

/// Resolved graphical label, never used by the performance scheduler.
struct GrandStaffTupletDisplay: Equatable {
    struct Portion: Equatable {
        let number: Int?
        let noteType: ScoreNoteType?
        let dotCount: Int

        var isEmpty: Bool { number == nil && noteType == nil }
    }

    struct Label: Equatable {
        struct Run: Equatable {
            let path: Path
            let argb: UInt32?
        }
        let runs: [Run]
        let bounds: CGRect
    }

    let actual: Portion
    let normal: Portion
    let lineShape: ScoreTupletLineShape?
    let isVisible: Bool
    private(set) var label: Label?
    private(set) var editorial = GrandStaffEditorialStyle()
    private(set) var leadingEnclosure = Path()
    private(set) var trailingEnclosure = Path()

    init(tuplet: ScoreTuplet, rhythm: ScoreWrittenRhythm?, metrics: GrandStaffEngravingMetrics = .init()) {
        let numberMode = tuplet.showNumber
        let typeMode = tuplet.showType
        let modification = rhythm?.timeModification
        func portion(_ source: ScoreTupletPortion?, defaultNumber: Int?, defaultType: ScoreNoteType?,
                     defaultDots: Int, showNumber: Bool, showType: Bool) -> Portion {
            let number: Int?
            let type: ScoreNoteType?
            let dots: Int
            if let source {
                number = source.hasNumber ? source.number : defaultNumber
                type = source.hasType ? source.noteType : defaultType
                dots = source.hasType || source.dotCount > 0 ? source.dotCount : defaultDots
            } else {
                number = defaultNumber
                type = defaultType
                dots = defaultDots
            }
            return Portion(number: showNumber ? number : nil, noteType: showType ? type : nil,
                           dotCount: showType && type != nil ? dots : 0)
        }
        actual = portion(tuplet.actual, defaultNumber: modification?.actualNotes,
                         defaultType: rhythm?.resolvedNoteType, defaultDots: rhythm?.dotCount ?? 0,
                         showNumber: numberMode != .none, showType: typeMode != .none)
        let normalType = modification?.hasNormalType == true ? modification?.normalType : rhythm?.resolvedNoteType
        let normalDots = modification?.hasNormalType != true ? rhythm?.dotCount ?? 0 : modification?.normalDotCount ?? 0
        normal = portion(tuplet.normal, defaultNumber: modification?.normalNotes,
                         defaultType: normalType, defaultDots: normalDots,
                         showNumber: numberMode == .both, showType: typeMode == .both)
        lineShape = tuplet.lineShape
        isVisible = tuplet.isPrintObjectVisible
        label = Self.measureLabel(actual: actual, normal: normal, source: tuplet, metrics: metrics)
    }

    private static func measureLabel(actual: Portion, normal: Portion, source: ScoreTuplet,
                                     metrics: GrandStaffEngravingMetrics) -> Label? {
        var runs: [Label.Run] = []
        var bounds = CGRect.null
        var pen = 0.0
        func append(_ text: String, attributes: ScoreWrittenStyle, music: Bool, gap: Double = 0) {
            var style = music ? attributes : metrics.wordAttributes(attributes)
            if !music && !style.declaredFields.contains(.fontWeight) { style.fontWeight = .bold }
            let ink = GrandStaffWrittenTextInk.measure(text, attributes: style, musicFont: music,
                referenceEmStaffSpaces: music ? 2.2 : 1.1, metrics: metrics)
            guard !ink.path.isEmpty else { return }
            pen += gap
            let path = Path(ink.path).applying(.init(translationX: pen, y: 0))
            bounds = bounds.union(path.boundingRect)
            runs.append(.init(path: path, argb: attributes.color))
            pen += ink.advance
        }
        func portion(_ portion: Portion, source: ScoreTupletPortion?) {
            if let number = portion.number {
                append(String(number), attributes: source?.numberStyle ?? .init(), music: false)
            }
            if let type = portion.noteType {
                append(type.tupletUnitGlyph.glyph, attributes: source?.typeStyle ?? .init(),
                    music: true, gap: portion.number == nil ? 0 : 0.25)
                let dotAttributes = source?.dotStyles ?? []
                for index in 0..<portion.dotCount {
                    let attributes = dotAttributes.indices.contains(index) ? dotAttributes[index] : .init()
                    append(GrandStaffGlyphToken.metAugmentationDot.glyph, attributes: attributes, music: true)
                }
            }
        }
        portion(actual, source: source.actual)
        if !actual.isEmpty && !normal.isEmpty {
            append(":", attributes: .init(), music: false)
        }
        portion(normal, source: source.normal)
        guard !bounds.isNull, !runs.isEmpty else { return nil }
        return .init(runs: runs, bounds: bounds)
    }

    func styled(_ style: GrandStaffEditorialStyle, end: GrandStaffEditorialStyle,
                metrics: GrandStaffEngravingMetrics) -> Self {
        guard style != .init() || end != .init() else { return self }
        var result = self
        result.editorial = style
        if let label {
            let transform = CGAffineTransform(scaleX: style.scale, y: style.scale)
            var runs = style.scale == 1 ? label.runs
                : label.runs.map { Label.Run(path: $0.path.applying(transform), argb: $0.argb) }
            var bounds = runs.reduce(into: CGRect.null) { $0 = $0.union($1.path.boundingRect) }
            let enclosure = style.enclosure(bounds: bounds, metrics: metrics)
            if !enclosure.isEmpty {
                runs.append(.init(path: enclosure, argb: runs.first?.argb))
                bounds = bounds.union(enclosure.boundingRect)
            }
            result.label = .init(runs: runs, bounds: bounds)
        } else {
            result.leadingEnclosure = style.endpointEnclosure(height: style.scale, side: .left, metrics: metrics)
            result.trailingEnclosure = end.endpointEnclosure(height: style.scale, side: .right, metrics: metrics)
        }
        return result
    }

    var isEmpty: Bool { actual.isEmpty && normal.isEmpty }
    /// An outside label occupies its whole height above/below the bracket.
    /// The stable canvas reserves this envelope before a viewport is chosen.
    var outwardLabelExtent: Double {
        max(label.map { Double($0.bounds.height) + 0.25 } ?? 0,
            [leadingEnclosure, trailingEnclosure].filter { !$0.isEmpty }.map { Double($0.boundingRect.height) / 2 }.max() ?? 0)
    }
}

extension ScoreNoteType {
    var tupletUnitGlyph: GrandStaffGlyphToken {
        switch self {
        case .maxima: .mensuralWhiteMaxima
        case .long: .mensuralWhiteLonga
        case .breve: .metNoteDoubleWhole
        case .whole: .metNoteWhole
        case .half: .metNoteHalfUp
        case .quarter: .metNoteQuarterUp
        case .eighth: .metNoteEighthUp
        case .sixteenth: .metNoteSixteenthUp
        case .thirtySecond: .metNoteThirtySecondUp
        case .sixtyFourth: .metNoteSixtyFourthUp
        case .oneHundredTwentyEighth: .metNoteOneHundredTwentyEighthUp
        case .twoHundredFiftySixth: .metNoteTwoHundredFiftySixthUp
        case .fiveHundredTwelfth: .metNoteFiveHundredTwelfthUp
        case .oneThousandTwentyFourth: .metNoteOneThousandTwentyFourthUp
        }
    }
}
