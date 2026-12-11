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
    let lineShapeToken: String?
    let isVisible: Bool
    let label: Label?

    init(tuplet: ScoreTuplet, rhythm: ScoreWrittenRhythm?, metrics: GrandStaffEngravingMetrics = .init()) {
        let numberMode = ScoreTupletDisplayMode(rawValue: tuplet.showNumberToken ?? "actual") ?? .none
        let typeMode = ScoreTupletDisplayMode(rawValue: tuplet.showTypeToken ?? "none") ?? .none
        let modification = rhythm?.timeModification
        func portion(_ source: ScoreTupletPortion?, defaultNumber: Int?, defaultType: ScoreNoteType?,
                     defaultDots: Int, showNumber: Bool, showType: Bool) -> Portion {
            let number = source?.numberToken.map { Int($0).flatMap { $0 >= 0 ? $0 : nil } } ?? defaultNumber
            let type = source?.typeToken.map(ScoreNoteType.init(rawValue:)) ?? defaultType
            let dots = source.map { $0.typeToken != nil || $0.dotCount > 0 ? $0.dotCount : defaultDots } ?? defaultDots
            return Portion(number: showNumber ? number : nil, noteType: showType ? type : nil,
                           dotCount: showType && type != nil ? dots : 0)
        }
        actual = portion(tuplet.actual, defaultNumber: modification?.actualNotes,
                         defaultType: rhythm?.resolvedNoteType, defaultDots: rhythm?.dotCount ?? 0,
                         showNumber: numberMode != .none, showType: typeMode != .none)
        let normalType = modification?.normalTypeToken.map(ScoreNoteType.init(rawValue:)) ?? rhythm?.resolvedNoteType
        let normalDots = modification?.normalTypeToken == nil ? rhythm?.dotCount ?? 0 : modification?.normalDotCount ?? 0
        normal = portion(tuplet.normal, defaultNumber: modification?.normalNotes,
                         defaultType: normalType, defaultDots: normalDots,
                         showNumber: numberMode == .both, showType: typeMode == .both)
        lineShapeToken = tuplet.lineShapeToken
        isVisible = tuplet.isPrintObjectVisible
        label = Self.measureLabel(actual: actual, normal: normal, source: tuplet, metrics: metrics)
    }

    private static func measureLabel(actual: Portion, normal: Portion, source: ScoreTuplet,
                                     metrics: GrandStaffEngravingMetrics) -> Label? {
        var runs: [Label.Run] = []
        var bounds = CGRect.null
        var pen = 0.0
        func append(_ text: String, attributes: [String: String], music: Bool, gap: Double = 0) {
            var style = music ? attributes : metrics.wordAttributes(attributes)
            if !music { style["font-weight"] = style["font-weight"] ?? "bold" }
            let ink = GrandStaffWrittenTextInk.measure(text, attributes: style, musicFont: music,
                referenceEmStaffSpaces: music ? 2.2 : 1.1, metrics: metrics)
            guard !ink.path.isEmpty else { return }
            pen += gap
            let path = Path(ink.path).applying(.init(translationX: pen, y: 0))
            bounds = bounds.union(path.boundingRect)
            runs.append(.init(path: path, argb: GrandStaffWrittenColor.argb(attributes["color"])))
            pen += ink.advance
        }
        func portion(_ portion: Portion, source: ScoreTupletPortion?) {
            if let number = portion.number {
                append(String(number), attributes: source?.numberAttributes ?? [:], music: false)
            }
            if let type = portion.noteType {
                append(type.tupletUnitGlyph.glyph, attributes: source?.typeAttributes ?? [:],
                    music: true, gap: portion.number == nil ? 0 : 0.25)
                let dotAttributes = source?.dotAttributes ?? []
                for index in 0..<portion.dotCount {
                    let attributes = dotAttributes.indices.contains(index) ? dotAttributes[index] : [:]
                    append(GrandStaffGlyphToken.metAugmentationDot.glyph, attributes: attributes, music: true)
                }
            }
        }
        portion(actual, source: source.actual)
        if !actual.isEmpty && !normal.isEmpty {
            append(":", attributes: [:], music: false)
        }
        portion(normal, source: source.normal)
        guard !bounds.isNull, !runs.isEmpty else { return nil }
        return .init(runs: runs, bounds: bounds)
    }

    var isEmpty: Bool { actual.isEmpty && normal.isEmpty }
    /// An outside label occupies its whole height above/below the bracket.
    /// The stable canvas reserves this envelope before a viewport is chosen.
    var outwardLabelExtent: Double { label.map { $0.bounds.height + 0.25 } ?? 0 }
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
