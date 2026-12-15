import Foundation

/// A written rhythm in a metronome mark. Its notes have no performed identity.
/// The SDK resolves endpoints; engraving consumers receive complete associations.
public struct MusicXMLMetronomeRhythm: Equatable, Sendable {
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
        public let normalType: MusicXMLNoteType?
        public let normalDots: Int
        public let bracket: Bool?
        public let showNumber: MusicXMLTupletDisplayMode?
        public init(span: Span, actualNotes: Int, normalNotes: Int,
                    normalType: MusicXMLNoteType? = nil, normalDots: Int = 0,
                    bracket: Bool? = nil, showNumber: MusicXMLTupletDisplayMode? = nil) {
            self.span = span; self.actualNotes = actualNotes; self.normalNotes = normalNotes
            self.normalType = normalType; self.normalDots = normalDots
            self.bracket = bracket; self.showNumber = showNumber
        }
    }
    public let notes: [MusicXMLBeatUnit]
    public let ties: [Span]
    public let beams: [Beam]
    public let tuplets: [Tuplet]
    public init(notes: [MusicXMLBeatUnit], ties: [Span] = [], beams: [Beam] = [], tuplets: [Tuplet] = []) {
        self.notes = notes; self.ties = ties; self.beams = beams; self.tuplets = tuplets
    }
}

/// MusicXML 4.0's two ordered metronome grammars. Unsupported source stays on
/// MusicXMLWrittenDirection.sourceElement without an invented partial equation.
enum MusicXMLMetronomeContent {
    struct Rate {
        let beatUnits: [MusicXMLBeatUnit]
        let perMinuteText: String
        var quarterLength: Double {
            beatUnits.reduce(0) { total, unit in
                let duration: Double = switch unit.noteType {
                case .maxima: 32; case .long: 16; case .breve: 8
                case .whole: 4; case .half: 2; case .quarter: 1; case .eighth: 0.5
                case .sixteenth: 0.25; case .thirtySecond: 0.125; case .sixtyFourth: 0.0625
                case .oneHundredTwentyEighth: 0.03125; case .twoHundredFiftySixth: 0.015625
                case .fiveHundredTwelfth: 0.0078125; case .oneThousandTwentyFourth: 0.00390625
                }
                return total + duration * (2 - pow(0.5, Double(unit.dotCount)))
            }
        }
    }
    private struct Cursor {
        let children: [MusicXMLWrittenElement]
        var index = 0
        var name: String? { index < children.count ? children[index].name : nil }
        mutating func take(_ name: String) -> MusicXMLWrittenElement? {
            guard self.name == name else { return nil }
            defer { index += 1 }
            return children[index]
        }
        var isAtEnd: Bool { index == children.count }
    }
    private enum Endpoint: String { case start, stop }
    private enum BeamRole: String {
        case begin, continuation = "continue", end, forwardHook = "forward hook", backwardHook = "backward hook"
    }
    private struct Note {
        let unit: MusicXMLBeatUnit
        let beams: [Int: BeamRole]
        let tie: Endpoint?
        let tuplet: (Endpoint, TupletValue)?
    }
    private struct TupletValue {
        let actual: Int
        let normal: Int
        let type: MusicXMLNoteType?
        let dots: Int
        let bracket: Bool?
        let showNumber: MusicXMLTupletDisplayMode?
    }

    static func decode(_ element: MusicXMLWrittenElement) -> MusicXMLPointContent? {
        parsed(element)?.point
    }
    static func rate(_ element: MusicXMLWrittenElement) -> Rate? {
        parsed(element)?.rate
    }
    private static func parsed(_ element: MusicXMLWrittenElement) -> (point: MusicXMLPointContent, rate: Rate?)? {
        guard hasOnlyXMLWhitespace(element.text) else { return nil }
        let parentheses = MusicXMLLexical.yesNo(MusicXMLLexical.xmlToken(element.attributes["parentheses"]))
        guard element.attributes["parentheses"] == nil || parentheses != nil else { return nil }
        var cursor = Cursor(children: element.children)
        var runs: [MusicXMLPointRun] = []
        var label = ""
        var rateContent: Rate?
        func append(_ rhythm: MusicXMLMetronomeRhythm) {
            if rhythm.notes.count == 1 && rhythm.ties.isEmpty && rhythm.beams.isEmpty && rhythm.tuplets.isEmpty {
                runs.append(.beat(rhythm.notes[0]))
            } else { runs.append(.rhythm(rhythm)) }
            label += rhythm.notes.map(unitLabel).joined(separator: " ")
        }
        if cursor.name == "beat-unit" {
            guard let first = beatGroup(&cursor) else { return nil }
            append(first); runs.append(.text(" = ")); label += " = "
            if let rate = cursor.take("per-minute") {
                guard rate.children.isEmpty else { return nil }
                var style = MusicXMLStyle(attributes: rate.attributes)
                // xs:string preserves authored spacing and permits an empty value.
                style.preservesWhitespace = true
                runs.append(.text(rate.text, style: style)); label += rate.text
                rateContent = .init(beatUnits: first.notes, perMinuteText: rate.text)
            } else {
                guard let second = beatGroup(&cursor) else { return nil }
                append(second)
            }
        } else {
            let arrows = cursor.take("metronome-arrows")
            guard arrows.map(isEmpty) ?? true else { return nil }
            if arrows != nil { runs.append(.metronomeArrow(isLeading: true)); label += "← " }
            guard let first = noteGroup(&cursor) else { return nil }
            append(first)
            if let relation = cursor.take("metronome-relation") {
                // The XSD base is string, but 4.0 defines only equals and empty.
                guard relation.children.isEmpty, relation.text.isEmpty || relation.text == "equals",
                      let second = noteGroup(&cursor) else { return nil }
                runs.append(.text(" = ")); label += " = "; append(second)
            }
            if arrows != nil { runs.append(.metronomeArrow(isLeading: false)); label += " →" }
        }
        guard cursor.isAtEnd else { return nil }
        if parentheses == true {
            runs.insert(.text("("), at: 0); runs.append(.text(")")); label = "(" + label + ")"
        }
        return (point: .init(kind: .tempo, text: label, runs: runs), rate: rateContent)
    }

    private static func unitLabel(_ unit: MusicXMLBeatUnit) -> String {
        let name: String = switch unit.noteType {
        case .whole: "𝅝"; case .half: "𝅗𝅥"; case .quarter: "♩"; case .eighth: "♪"
        default: unit.noteType.rawValue
        }
        return name + String(repeating: ".", count: unit.dotCount)
    }
    private static func hasOnlyXMLWhitespace(_ text: String) -> Bool {
        (MusicXMLLexical.xmlToken(text) ?? "").isEmpty
    }
    private static func isEmpty(_ element: MusicXMLWrittenElement) -> Bool {
        element.children.isEmpty && hasOnlyXMLWhitespace(element.text)
    }
    private static func unit(_ cursor: inout Cursor, type: String, dot: String) -> MusicXMLBeatUnit? {
        guard let element = cursor.take(type), element.children.isEmpty,
              let noteType = MusicXMLNoteType(rawValue: element.text) else { return nil }
        var dots = 0
        while let element = cursor.take(dot) {
            guard isEmpty(element) else { return nil }; dots += 1
        }
        return .init(noteType: noteType, dotCount: dots)
    }
    private static func beatGroup(_ cursor: inout Cursor) -> MusicXMLMetronomeRhythm? {
        guard let first = unit(&cursor, type: "beat-unit", dot: "beat-unit-dot") else { return nil }
        var notes = [first]
        while let tied = cursor.take("beat-unit-tied") {
            guard hasOnlyXMLWhitespace(tied.text) else { return nil }
            var child = Cursor(children: tied.children)
            guard let note = unit(&child, type: "beat-unit", dot: "beat-unit-dot"), child.isAtEnd else { return nil }
            notes.append(note)
        }
        return .init(notes: notes, ties: notes.indices.dropFirst().map { .init(start: $0 - 1, end: $0) })
    }
    private static func note(_ element: MusicXMLWrittenElement) -> Note? {
        guard hasOnlyXMLWhitespace(element.text) else { return nil }
        var cursor = Cursor(children: element.children)
        guard let unit = unit(&cursor, type: "metronome-type", dot: "metronome-dot") else { return nil }
        var beams: [Int: BeamRole] = [:]
        while let beam = cursor.take("metronome-beam") {
            let level = beam.attributes["number"].map { MusicXMLLexical.xmlToken($0).flatMap(Int.init) } ?? 1
            guard let level, (1...8).contains(level), beams[level] == nil, beam.children.isEmpty,
                  let role = BeamRole(rawValue: beam.text) else { return nil }
            beams[level] = role
        }
        var tie: Endpoint?
        if let element = cursor.take("metronome-tied") {
            guard isEmpty(element), let value = MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(Endpoint.init(rawValue:))
            else { return nil }
            tie = value
        }
        var tuplet: (Endpoint, TupletValue)?
        if let element = cursor.take("metronome-tuplet") {
            guard let role = MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(Endpoint.init(rawValue:)),
                  let value = tupletValue(element) else { return nil }
            tuplet = (role, value)
        }
        guard cursor.isAtEnd else { return nil }
        return .init(unit: unit, beams: beams, tie: tie, tuplet: tuplet)
    }
    private static func tupletValue(_ element: MusicXMLWrittenElement) -> TupletValue? {
        guard hasOnlyXMLWhitespace(element.text) else { return nil }
        var cursor = Cursor(children: element.children)
        func count(_ child: MusicXMLWrittenElement?) -> Int? {
            guard let child, child.children.isEmpty,
                  let value = MusicXMLLexical.xmlToken(child.text).flatMap(Int.init), value >= 0 else { return nil }
            return value
        }
        guard let actual = count(cursor.take("actual-notes")),
              let normal = count(cursor.take("normal-notes")) else { return nil }
        var normalUnit: MusicXMLBeatUnit?
        if cursor.name == "normal-type" {
            guard let value = unit(&cursor, type: "normal-type", dot: "normal-dot") else { return nil }
            normalUnit = value
        }
        let bracket = MusicXMLLexical.yesNo(MusicXMLLexical.xmlToken(element.attributes["bracket"]))
        let show = MusicXMLLexical.xmlToken(element.attributes["show-number"]).flatMap(MusicXMLTupletDisplayMode.init(rawValue:))
        guard cursor.isAtEnd, element.attributes["bracket"] == nil || bracket != nil,
              element.attributes["show-number"] == nil || show != nil else { return nil }
        return .init(actual: actual, normal: normal, type: normalUnit?.noteType, dots: normalUnit?.dotCount ?? 0,
            bracket: bracket, showNumber: show)
    }
    private static func noteGroup(_ cursor: inout Cursor) -> MusicXMLMetronomeRhythm? {
        var notes: [Note] = []
        while let element = cursor.take("metronome-note") {
            guard let value = note(element) else { return nil }; notes.append(value)
        }
        guard !notes.isEmpty else { return nil }
        var ties: [MusicXMLMetronomeRhythm.Span] = []
        var beams: [MusicXMLMetronomeRhythm.Beam] = []
        var tuplets: [MusicXMLMetronomeRhythm.Tuplet] = []
        var openTie: Int?
        var openBeams: [Int: Int] = [:]
        var openTuplets: [(Int, TupletValue)] = []
        for (index, note) in notes.enumerated() {
            guard openBeams.keys.allSatisfy({ note.beams[$0] != nil }) else { return nil }
            for level in note.beams.keys.sorted() {
                switch note.beams[level]! {
                case .begin:
                    guard openBeams[level] == nil else { return nil }; openBeams[level] = index
                case .continuation:
                    guard openBeams[level] != nil else { return nil }
                case .end:
                    guard let start = openBeams.removeValue(forKey: level), start < index else { return nil }
                    beams.append(.init(span: .init(start: start, end: index), level: level))
                case .forwardHook, .backwardHook:
                    guard openBeams[level] == nil else { return nil }
                    beams.append(.init(span: .init(start: index, end: index), level: level,
                        hook: note.beams[level] == .forwardHook ? .forward : .backward))
                }
            }
            if let role = note.tie {
                switch role {
                case .start:
                    guard openTie == nil else { return nil }; openTie = index
                case .stop:
                    guard let start = openTie, start < index else { return nil }
                    ties.append(.init(start: start, end: index)); openTie = nil
                }
            }
            if let (role, value) = note.tuplet {
                switch role {
                case .start: openTuplets.append((index, value))
                case .stop:
                    guard let (start, first) = openTuplets.popLast(), start < index,
                          first.actual == value.actual, first.normal == value.normal,
                          first.type == nil || value.type == nil || (first.type == value.type && first.dots == value.dots)
                    else { return nil }
                    tuplets.append(.init(span: .init(start: start, end: index), actualNotes: first.actual,
                        normalNotes: first.normal, normalType: first.type ?? value.type,
                        normalDots: first.type != nil ? first.dots : value.dots,
                        bracket: first.bracket ?? value.bracket, showNumber: first.showNumber ?? value.showNumber))
                }
            }
        }
        guard openTie == nil, openBeams.isEmpty, openTuplets.isEmpty else { return nil }
        return .init(notes: notes.map(\.unit), ties: ties, beams: beams, tuplets: tuplets)
    }
}
