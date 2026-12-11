import MusicCore
import MusicXML

/// Resolve layout state in written score order, then project the effective
/// state through every actual measure visit (including noncontinuous jumps).
enum WrittenStaffLayoutProjection {
    static func make(source: MusicXMLScore, performed: MusicXMLScore,
                     displayStaff: (String, Int) -> Int) -> ScoreStaffLayout {
        let timeline = MusicXMLStaffLayoutTimeline(measures: source.measures,
            attributes: source.writtenAttributes, notes: source.notes)
        guard !timeline.spans.isEmpty else { return .init() }
        let visits = Dictionary(grouping: performed.measures, by: \.sourceMeasureID)
        var staves: [ScoreStaffLayout.StaffSpan] = []
        var groups: [ScoreStaffLayout.GroupSpan] = []
        for (measure, spans) in timeline.spans {
            let part = measure.partID
            let supportedStaves = displayStaff(part, 1) == displayStaff(part, 2) ? [1] : [1, 2]
            for span in spans {
                for visit in visits[measure] ?? [] {
                    let end = min(span.endOffset, visit.endTick - visit.startTick)
                    guard span.startOffset < end else { continue }
                    let a = visit.startTick + span.startOffset, b = visit.startTick + end
                    for staff in supportedStaves {
                        staves.append(.init(staffNumber: displayStaff(part, staff),
                            startTick: a, endTick: b, definition: span.definition(staff)))
                    }
                    if let symbol = span.symbol, let group = groupSymbol(symbol,
                        staffCount: span.staffCount, partID: part, displayStaff: displayStaff) {
                        groups.append(.init(partID: part, startTick: a, endTick: b, symbol: group))
                    }
                }
            }
        }

        // Merge equal adjacent states in performed order. A standard two-staff
        // declaration must not add a per-measure cost to ordinary piano scores.
        var compactStaves: [ScoreStaffLayout.StaffSpan] = []
        for staff in [1, 2] {
            let sorted = staves.filter { $0.staffNumber == staff }.sorted { $0.startTick < $1.startTick }
            var last: ScoreStaffLayout.StaffSpan?
            for span in sorted {
                if let previous = last, previous.endTick == span.startTick, previous.definition == span.definition {
                    last = .init(staffNumber: staff, startTick: previous.startTick, endTick: span.endTick,
                                 definition: span.definition)
                } else {
                    if let previous = last { compactStaves.append(previous) }
                    last = span
                }
            }
            if let last { compactStaves.append(last) }
        }
        var compactGroups: [ScoreStaffLayout.GroupSpan] = []
        for part in Set(groups.map(\.partID)).sorted() {
            let sorted = groups.filter { $0.partID == part }.sorted { $0.startTick < $1.startTick }
            for span in sorted {
                if let last = compactGroups.last, last.partID == part, last.endTick == span.startTick,
                   last.symbol == span.symbol {
                    compactGroups[compactGroups.count - 1] = .init(partID: part, startTick: last.startTick,
                        endTick: span.endTick, symbol: span.symbol)
                } else { compactGroups.append(span) }
            }
        }
        let changed = compactStaves.contains { $0.definition != .init() } || !compactGroups.isEmpty
        return changed ? .init(staffSpans: compactStaves, groupSpans: compactGroups) : .init()
    }

    private static func groupSymbol(_ element: MusicXMLWrittenElement, staffCount: Int, partID: String,
                                    displayStaff: (String, Int) -> Int) -> ScoreStaffLayout.GroupSymbol? {
        guard let kind = ScoreStaffLayout.GroupSymbol.Kind(rawValue: element.text),
              let top = Int(element.attributes["top-staff"] ?? "1"),
              let bottom = Int(element.attributes["bottom-staff"] ?? String(staffCount)),
              top > 0, top <= bottom, bottom <= staffCount else { return nil }
        let mappedTop = displayStaff(partID, top), mappedBottom = displayStaff(partID, bottom)
        guard (1...2).contains(mappedTop), (1...2).contains(mappedBottom) else { return nil }
        return .init(kind: kind, topStaff: min(mappedTop, mappedBottom), bottomStaff: max(mappedTop, mappedBottom),
                     attributes: element.attributes)
    }
}
