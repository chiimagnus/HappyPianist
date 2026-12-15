/// Source-authored rhythm inside a direction, independent of score notes and playback.
public struct ScoreMetronomeRhythm: Equatable, Sendable {
    public struct Note: Equatable, Sendable {
        public let noteType: ScoreNoteType
        public let dotCount: Int
        public init(noteType: ScoreNoteType, dotCount: Int = 0) {
            self.noteType = noteType; self.dotCount = dotCount
        }
    }
    public struct Span: Equatable, Sendable {
        public let start: Int
        public let end: Int
        public init(start: Int, end: Int) { self.start = start; self.end = end }
    }
    public struct Beam: Equatable, Sendable {
        public enum Hook: Sendable { case forward, backward }
        public let span: Span
        public let level: Int
        public let hook: Hook?
        public init(span: Span, level: Int, hook: Hook? = nil) {
            self.span = span; self.level = level; self.hook = hook
        }
    }
    public struct Tuplet: Equatable, Sendable {
        public let span: Span
        public let actualNotes: Int
        public let normalNotes: Int
        public let normalType: ScoreNoteType?
        public let normalDots: Int
        public let bracket: Bool?
        public let showNumber: ScoreTupletDisplayMode?
        public init(span: Span, actualNotes: Int, normalNotes: Int,
                    normalType: ScoreNoteType? = nil, normalDots: Int = 0,
                    bracket: Bool? = nil, showNumber: ScoreTupletDisplayMode? = nil) {
            self.span = span; self.actualNotes = actualNotes; self.normalNotes = normalNotes
            self.normalType = normalType; self.normalDots = normalDots
            self.bracket = bracket; self.showNumber = showNumber
        }
    }
    public let notes: [Note]
    public let ties: [Span]
    public let beams: [Beam]
    public let tuplets: [Tuplet]
    public init(notes: [Note], ties: [Span] = [], beams: [Beam] = [], tuplets: [Tuplet] = []) {
        self.notes = notes; self.ties = ties; self.beams = beams; self.tuplets = tuplets
    }
}
