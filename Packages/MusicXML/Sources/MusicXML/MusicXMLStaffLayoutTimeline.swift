
/// Resolve staff declarations by written measure and musical offset, independent
/// of the sequence in which voices were serialized around backup/forward.
public struct MusicXMLStaffLayoutTimeline: Sendable {
    public struct Span: Sendable {
        public let measure: MusicXMLMeasureID
        public let startOffset: Int
        public let endOffset: Int
        /// The declaration after which this state takes effect at an equal offset.
        public let sourceReference: MusicXMLSourceReference?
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
        let notePositions = Dictionary(grouping: notes.compactMap { note -> (measure: MusicXMLMeasureID, tick: Int, path: [Int])? in
            guard let id = note.sourceID, let reference = note.sourceReference else { return nil }
            return (.init(partID: id.partID, sourceMeasureIndex: id.sourceMeasureIndex,
                sourceNumberToken: id.sourceMeasureNumberToken), note.tick, reference.partwiseElementPath)
        }, by: \.measure)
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
                var startReference: MusicXMLSourceReference?
                var attributePath: [Int]?
                func emit(from start: Int, to end: Int, includePoint: Bool = false) {
                    guard start < end || includePoint else { return }
                    result[measure.sourceMeasureID, default: []].append(.init(
                        measure: measure.sourceMeasureID, startOffset: start, endOffset: end,
                        sourceReference: startReference,
                        staffCount: staffCount, definitions: definitions, symbol: symbol))
                }
                var start = 0
                for declaration in events {
                    let offset = min(length, max(0, declaration.offsetTicks))
                    let path = declaration.sourceReference?.partwiseElementPath
                    let group = path.map { Array($0.dropLast()) }
                    if offset != start || group != attributePath {
                        let hasEarlierNote = path.map { boundary in
                            (notePositions[measure.sourceMeasureID] ?? []).contains {
                                $0.tick == measure.startTick + start && $0.path.lexicographicallyPrecedes(boundary)
                            }
                        } ?? false
                        emit(from: start, to: offset, includePoint: startReference != nil || hasEarlierNote)
                        start = offset
                    }
                    attributePath = group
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
                    startReference = declaration.sourceReference
                }
                // A point state still belongs to its written measure. It may
                // own grace notes or a right boundary without advancing time.
                emit(from: start, to: length, includePoint: true)
            }
        }
        spans = result
    }

    public struct PerformedSpan: Sendable {
        public let partID: String
        public let measureOccurrenceID: MusicXMLMeasureOccurrenceID
        public let startTick: Int
        public let endTick: Int
        public let source: Span
        public var staffCount: Int { source.staffCount }
        public var symbol: MusicXMLPartSymbol? { source.symbol }
        public func definition(_ staff: Int) -> MusicXMLStaffDefinition { source.definition(staff) }
    }

    public func performedSpans(measures: [MusicXMLMeasure]) throws -> [PerformedSpan] {
        var output: [PerformedSpan] = []
        for visit in measures {
            let states = spans[visit.sourceMeasureID] ?? []
            let length = try MusicXMLTickPosition.difference(visit.endTick, visit.startTick)
            for (index, span) in states.enumerated() {
                // A locally shorter Part keeps its final state for the whole
                // current visit, including visits expanded by another Part.
                let end = index == states.count - 1 ? length : min(span.endOffset, length)
                guard span.startOffset <= end else { continue }
                output.append(.init(partID: visit.partID, measureOccurrenceID: visit.occurrenceID,
                    startTick: try MusicXMLTickPosition.adding(visit.startTick, span.startOffset),
                    endTick: try MusicXMLTickPosition.adding(visit.startTick, end), source: span))
            }
        }
        return output
    }

    public func definition(measure: MusicXMLMeasureID, offset: Int, staff: Int,
                           sourceReference: MusicXMLSourceReference? = nil) -> MusicXMLStaffDefinition {
        guard let span = spans[measure]?.last(where: {
            guard $0.startOffset <= offset else { return false }
            guard $0.startOffset == offset, let boundary = $0.sourceReference,
                  let sourceReference else { return true }
            return !sourceReference.partwiseElementPath.lexicographicallyPrecedes(boundary.partwiseElementPath)
        }) else {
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
                staff: original.staff ?? 1, sourceReference: original.sourceReference).typeToken
            return note
        }
    }
}
