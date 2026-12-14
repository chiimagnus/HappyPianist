
/// Resolve staff declarations by written measure and musical offset, independent
/// of the sequence in which voices were serialized around backup/forward.
public struct MusicXMLStaffLayoutTimeline: Sendable {
    public struct Span: Sendable {
        public let measure: MusicXMLMeasureID
        public let startOffset: Int
        public let endOffset: Int
        public let staffCount: Int
        public let definitions: [Int: MusicXMLStaffDefinition]
        public let symbol: MusicXMLPartSymbol?

        public func definition(_ staff: Int) -> MusicXMLStaffDefinition {
            var result = definitions[staff] ?? .init()
            result.isPresent = staff > 0 && staff <= staffCount
            return result
        }
    }

    public let spans: [MusicXMLMeasureID: [Span]]

    public init(measures: [MusicXMLMeasure], attributes: [MusicXMLWrittenAttribute],
                notes: [MusicXMLNoteEvent], defaultStaffNumbers: [Int] = [1]) throws {
        let relevant = attributes.filter {
            switch $0.content { case .staves, .staffDetails, .partSymbol: true; default: false }
        }
        let byPart = Dictionary(grouping: relevant) { $0.sourceMeasureID.partID }
        let byMeasure = Dictionary(grouping: relevant, by: \.sourceMeasureID)
        let measureParts = Dictionary(grouping: measures, by: \.partID)
        let noteParts = Dictionary(grouping: notes, by: \.partID)
        var result: [MusicXMLMeasureID: [Span]] = [:]
        for (part, partMeasures) in measureParts {
            let declarations = byPart[part] ?? []
            // Only materialized staff numbers require individual state. The
            // count remains an exact source value, even for an empty staff.
            let staffNumbers = Set(defaultStaffNumbers + [1] + (noteParts[part] ?? []).map { $0.staff ?? 1 }
                + declarations.compactMap {
                    if case let .staffDetails(details) = $0.content { return details.staffNumber }
                    return nil
                }).filter { $0 > 0 }
            // MusicXML defaults to one staff. Future notes, details and caller
            // materialization hints cannot change the effective source count.
            var staffCount = 1
            var definitions: [Int: MusicXMLStaffDefinition] = [:]
            var symbol: MusicXMLPartSymbol?
            for measure in partMeasures.sorted(by: {
                $0.sourceMeasureIndex < $1.sourceMeasureIndex
            }) {
                let length = try MusicXMLTickPosition.difference(measure.endTick, measure.startTick)
                guard length >= 0 else { continue }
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
                    switch declaration.content {
                    case let .staves(count):
                        if let count { staffCount = count }
                    case let .partSymbol(declared):
                        if let declared { symbol = declared }
                    case let .staffDetails(details):
                        let affected: Set<Int>
                        if details.hasStaffNumber {
                            affected = details.staffNumber.map { staffNumbers.contains($0) ? [$0] : [] } ?? []
                        } else { affected = [1] }
                        for staff in affected { definitions[staff] = Self.applying(details, to: definitions[staff] ?? .init()) }
                    default: break
                    }
                }
                emit(from: start, to: length)
            }
        }
        spans = result
    }

    public struct PerformedSpan: Sendable {
        public let partID: String
        public let startTick: Int
        public let endTick: Int
        public let source: Span
        public var staffCount: Int { source.staffCount }
        public var symbol: MusicXMLPartSymbol? { source.symbol }
        public func definition(_ staff: Int) -> MusicXMLStaffDefinition { source.definition(staff) }
    }

    public func performedSpans(measures: [MusicXMLMeasure]) throws -> [PerformedSpan] {
        let visits = Dictionary(grouping: measures, by: \.sourceMeasureID)
        var output: [PerformedSpan] = []
        for (measure, spans) in spans {
            for span in spans {
                for visit in visits[measure] ?? [] {
                    let end = min(span.endOffset, try MusicXMLTickPosition.difference(visit.endTick, visit.startTick))
                    guard span.startOffset < end else { continue }
                    output.append(.init(partID: measure.partID,
                        startTick: try MusicXMLTickPosition.adding(visit.startTick, span.startOffset),
                        endTick: try MusicXMLTickPosition.adding(visit.startTick, end), source: span))
                }
            }
        }
        return output
    }

    public func definition(measure: MusicXMLMeasureID, offset: Int, staff: Int) -> MusicXMLStaffDefinition {
        guard let span = spans[measure]?.last(where: { $0.startOffset <= offset }) else {
            var result = MusicXMLStaffDefinition()
            result.isPresent = staff == 1
            return result
        }
        return span.definition(staff)
    }

    private static func applying(_ details: MusicXMLStaffDetails,
                                 to prior: MusicXMLStaffDefinition) -> MusicXMLStaffDefinition {
        var next = prior
        if let visible = details.isVisible { next.isVisible = visible }
        if let reserves = details.reservesSpace { next.reservesSpace = reserves }
        for change in details.changes {
            switch change {
            case let .kind(kind): next.kind = kind
            case let .lineCount(count):
                next.lineCount = count
                next.lineStyles = [:]
            case let .line(number, appearance):
                if number > 0, number <= next.lineCount { next.lineStyles[number] = appearance }
            case let .size(percent, notationPercent):
                next.staffSizePercent = percent; next.notationSizePercent = notationPercent
            }
        }
        return next
    }

    /// Alternate staves represent an additional written view of the previous
    /// staff, never another sounding performance. Preserve the written notes.
    func classify(_ notes: [MusicXMLNoteEvent], measures: [MusicXMLMeasure]) throws -> [MusicXMLNoteEvent] {
        guard !spans.isEmpty else { return notes }
        let starts = Dictionary(measures.map { ($0.sourceMeasureID, $0.startTick) }, uniquingKeysWith: min)
        return try notes.map { original in
            guard let id = original.sourceID else { return original }
            let measure = MusicXMLMeasureID(partID: id.partID, sourceMeasureIndex: id.sourceMeasureIndex,
                sourceNumberToken: id.sourceMeasureNumberToken)
            guard let start = starts[measure] else { return original }
            var note = original
            note.staffTypeToken = definition(measure: measure, offset: try MusicXMLTickPosition.difference(original.tick, start),
                staff: original.staff ?? 1).typeToken
            return note
        }
    }
}
