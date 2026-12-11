import MusicCore

/// Resolve staff declarations by written measure and musical offset, independent
/// of the sequence in which voices were serialized around backup/forward.
public struct MusicXMLStaffLayoutTimeline: Sendable {
    public struct Span: Sendable {
        public let measure: ScoreSourceMeasureID
        public let startOffset: Int
        public let endOffset: Int
        public let staffCount: Int
        public let definitions: [Int: ScoreStaffLayout.Definition]
        public let symbol: MusicXMLWrittenElement?

        public func definition(_ staff: Int) -> ScoreStaffLayout.Definition {
            var result = definitions[staff] ?? .init()
            result.isPresent = staff <= staffCount
            return result
        }
    }

    public let spans: [ScoreSourceMeasureID: [Span]]

    public init(measures: [ScoreMeasureSpan], attributes: [MusicXMLWrittenAttribute],
                notes: [MusicXMLNoteEvent]) {
        let relevant = attributes.filter {
            ["staves", "staff-details", "part-symbol"].contains($0.element.name)
        }
        let byPart = Dictionary(grouping: relevant) { $0.sourceMeasureID.partID }
        let byMeasure = Dictionary(grouping: relevant, by: \.sourceMeasureID)
        let measureParts = Dictionary(grouping: measures, by: \.partID)
        let noteParts = Dictionary(grouping: notes, by: \.partID)
        var result: [ScoreSourceMeasureID: [Span]] = [:]
        for (part, declarations) in byPart {
            // Only materialized staff numbers require individual state. The
            // count remains an exact source value, even for an empty staff.
            let staffNumbers = Set([1, 2] + (noteParts[part] ?? []).map { $0.staff ?? 1 }
                + declarations.compactMap { $0.element.attributes["number"].flatMap(Int.init) })
                .filter { $0 > 0 }
            var staffCount = max(2, staffNumbers.max() ?? 2)
            var definitions: [Int: ScoreStaffLayout.Definition] = [:]
            var symbol: MusicXMLWrittenElement?
            for measure in (measureParts[part] ?? []).sorted(by: {
                $0.sourceMeasureIndex < $1.sourceMeasureIndex
            }) {
                let length = measure.endTick - measure.startTick
                guard length > 0 else { continue }
                let events = (byMeasure[measure.sourceMeasureID] ?? []).sorted {
                    if $0.offsetTicks != $1.offsetTicks { return $0.offsetTicks < $1.offsetTicks }
                    return $0.sourceOrdinal < $1.sourceOrdinal
                }
                func emit(from start: Int, to end: Int) {
                    guard start < end else { return }
                    result[measure.sourceMeasureID, default: []].append(.init(
                        measure: measure.sourceMeasureID, startOffset: start, endOffset: end,
                        staffCount: staffCount, definitions: definitions, symbol: symbol))
                }
                var start = 0
                for declaration in events {
                    let offset = min(length, max(0, declaration.offsetTicks))
                    emit(from: start, to: offset)
                    start = offset
                    let element = declaration.element
                    switch element.name {
                    case "staves":
                        if let count = Int(element.text), count >= 0 { staffCount = count }
                    case "part-symbol":
                        if ScoreStaffLayout.GroupSymbol.Kind(rawValue: element.text) != nil { symbol = element }
                    case "staff-details":
                        let affected: Set<Int>
                        if let number = element.attributes["number"] {
                            affected = Int(number).map { staffNumbers.contains($0) ? [$0] : [] } ?? []
                        } else {
                            affected = staffNumbers.filter { $0 <= staffCount }
                        }
                        for staff in affected {
                            definitions[staff] = Self.applying(element, to: definitions[staff] ?? .init())
                        }
                    default: break
                    }
                }
                emit(from: start, to: length)
            }
        }
        spans = result
    }

    public func definition(measure: ScoreSourceMeasureID, offset: Int, staff: Int) -> ScoreStaffLayout.Definition {
        guard let span = spans[measure]?.last(where: { $0.startOffset <= offset }) else { return .init() }
        return span.definition(staff)
    }

    private static func applying(_ element: MusicXMLWrittenElement,
                                 to prior: ScoreStaffLayout.Definition) -> ScoreStaffLayout.Definition {
        var next = prior
        if let token = element.attributes["print-object"], ["yes", "no"].contains(token) {
            next.isVisible = token == "yes"
        }
        if let token = element.attributes["print-spacing"], ["yes", "no"].contains(token) {
            next.reservesSpace = token == "yes"
        }
        for child in element.children {
            switch child.name {
            case "staff-type":
                if ["regular", "cue", "ossia", "editorial", "alternate"].contains(child.text) {
                    next.typeToken = child.text
                }
            case "staff-lines":
                if let count = Int(child.text), count >= 0 {
                    next.lineCount = count
                    next.lineAttributes = [:]
                }
            case "line-detail":
                if let number = child.attributes["line"].flatMap(Int.init),
                   number > 0, number <= next.lineCount {
                    next.lineAttributes[number] = child.attributes
                }
            case "staff-size":
                if let percent = Double(child.text), percent.isFinite, percent >= 0 {
                    next.staffSizePercent = percent
                    next.notationSizePercent = child.attributes["scaling"].flatMap(Double.init)
                        .flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
                }
            default: break // Fretted-instrument tuning and capo remain source facts.
            }
        }
        return next
    }

    /// Alternate staves represent an additional written view of the previous
    /// staff, never another sounding performance. Preserve the written notes.
    func classify(_ notes: [MusicXMLNoteEvent], measures: [ScoreMeasureSpan]) -> [MusicXMLNoteEvent] {
        guard !spans.isEmpty else { return notes }
        let starts = Dictionary(measures.map { ($0.sourceMeasureID, $0.startTick) }, uniquingKeysWith: min)
        return notes.map { original in
            guard let id = original.sourceID else { return original }
            let measure = ScoreSourceMeasureID(partID: id.partID, sourceMeasureIndex: id.sourceMeasureIndex,
                sourceNumberToken: id.sourceMeasureNumberToken)
            guard let start = starts[measure] else { return original }
            var note = original
            note.staffTypeToken = definition(measure: measure, offset: original.tick - start,
                staff: original.staff ?? 1).typeToken
            return note
        }
    }
}
