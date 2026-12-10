import MusicCore

/// Resolved graphical label, never used by the performance scheduler.
struct GrandStaffTupletDisplay: Equatable {
    struct Portion: Equatable {
        let number: Int?
        let noteType: ScoreNoteType?
        let dotCount: Int

        var isEmpty: Bool { number == nil && noteType == nil }
    }

    let actual: Portion
    let normal: Portion
    let lineShapeToken: String?
    let isVisible: Bool

    init(tuplet: ScoreTuplet, rhythm: ScoreWrittenRhythm?) {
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
    }

    var isEmpty: Bool { actual.isEmpty && normal.isEmpty }
    var isSingleNumber: Bool { actual.number != nil && actual.noteType == nil && normal.isEmpty }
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
