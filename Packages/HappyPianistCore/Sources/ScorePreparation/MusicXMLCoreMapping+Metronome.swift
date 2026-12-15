import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func metronomeRhythm(_ value: MusicXMLMetronomeRhythm) -> ScoreMetronomeRhythm {
        func span(_ source: MusicXMLMetronomeRhythm.Span) -> ScoreMetronomeRhythm.Span {
            .init(start: source.start, end: source.end)
        }
        return .init(notes: value.notes.map { .init(noteType: noteType($0.noteType), dotCount: $0.dotCount) },
            ties: value.ties.map(span),
            beams: value.beams.map { .init(span: span($0.span), level: $0.level,
                hook: $0.hook.map { $0 == .forward ? .forward : .backward }) },
            tuplets: value.tuplets.map { source in
                let show: ScoreTupletDisplayMode? = source.showNumber.map {
                    switch $0 { case .actual: .actual; case .both: .both; case .none: .none }
                }
                return .init(span: span(source.span), actualNotes: source.actualNotes, normalNotes: source.normalNotes,
                    normalType: source.normalType.map(noteType), normalDots: source.normalDots,
                    bracket: source.bracket, showNumber: show)
            })
    }
}
