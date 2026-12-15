import MusicCore
import Testing

@Test
func staffAndGroupStateQueriesStayWithinActualVisits() {
    typealias Layout = ScoreStaffLayout
    var measures: [ScoreMeasureSpan] = []
    var spans: [Layout.StaffSpan] = []
    var groups: [Layout.GroupSpan] = [
        .init(identity: .neutral, memberPartIDs: [], staffNumbers: [3],
              startTick: 0, endTick: 600_000, symbol: nil)
    ]
    let normal = Layout.Definition(lineCount: 5)
    let hidden = Layout.Definition(isVisible: false, lineCount: 1)
    let absent = Layout.Definition(isPresent: false)
    spans.append(.init(staffNumber: 3, startTick: 0, endTick: 600_000, definition: normal))
    let identity = Layout.GroupSpan.Identity.partGroup(sourceOrdinal: 0, number: "1")
    for visit in 0..<1200 {
        let start = visit * 480
        let a = ScoreMeasureSpan(partID: "P1", measureNumber: visit % 6 + 1,
            sourceMeasureIndex: visit % 6, sourceMeasureNumberToken: nil,
            occurrenceIndex: visit, startTick: start, endTick: start + 480)
        let b = ScoreMeasureSpan(partID: "P2", measureNumber: visit % 6 + 1,
            sourceMeasureIndex: visit % 6, sourceMeasureNumberToken: nil,
            occurrenceIndex: visit, startTick: start + 5, endTick: start + 125)
        measures += [a, b]
        let first = ScoreSourceLocation(measure: a.occurrenceID, elementPath: [1])
        let later = ScoreSourceLocation(measure: a.occurrenceID, elementPath: [3])
        let other = ScoreSourceLocation(measure: b.occurrenceID, elementPath: [1])
        spans += [
            .init(staffNumber: 1, partID: "P1", startTick: start, endTick: start + 480,
                  definition: normal, sourceLocation: first),
            .init(staffNumber: 1, partID: "P1", startTick: start + 240, endTick: start + 480,
                  definition: hidden, sourceLocation: later),
            .init(staffNumber: 2, partID: "P2", startTick: start + 5, endTick: start + 125,
                  definition: visit.isMultiple(of: 2) ? normal : absent, sourceLocation: other)
        ]
        groups += [
            .init(identity: identity, memberPartIDs: ["P1", "P2"], staffNumbers: [1, 2],
                  startTick: start, endTick: start + 480,
                  symbol: .init(kind: .brace, topStaff: 1, bottomStaff: 2), sourceLocation: first),
            .init(identity: identity, memberPartIDs: ["P1", "P2"], staffNumbers: [],
                  startTick: start + 360, endTick: start + 480, symbol: nil, sourceLocation: later)
        ]
    }
    let layout = Layout(staffSpans: spans, groupSpans: groups, measureSpans: measures)
    for a in measures where a.partID == "P1" {
        let start = a.startTick
        let before = ScoreSourceLocation(measure: a.occurrenceID, elementPath: [0])
        let first = ScoreSourceLocation(measure: a.occurrenceID, elementPath: [1])
        let middle = ScoreSourceLocation(measure: a.occurrenceID, elementPath: [2])
        let last = ScoreSourceLocation(measure: a.occurrenceID, elementPath: [3])
        #expect(layout.definition(staffNumber: 1, atTick: start, atSource: before) == nil)
        #expect(layout.definition(staffNumber: 1, atTick: start, atSource: first) == normal)
        #expect(layout.definition(staffNumber: 1, atTick: start + 240, atSource: middle) == normal)
        #expect(layout.definition(staffNumber: 1, atTick: start + 240, atSource: last) == hidden)
        #expect(layout.definition(staffNumber: 2, atTick: start + 400, atSource: last)
            == (a.occurrenceIndex.isMultiple(of: 2) ? normal : absent))
        #expect(layout.definition(staffNumber: 3, atTick: start + 240, atSource: middle) == normal)
        let early = layout.groups(atTick: start + 100, atSource: middle)
        #expect(early.map(\.identity) == [.neutral, identity])
        #expect(early.last?.staffNumbers == (a.occurrenceIndex.isMultiple(of: 2) ? [1, 2] : [1]))
        #expect(layout.groups(atTick: start + 400, atSource: last).map(\.identity) == [.neutral])
    }
    let missing = ScoreMeasureSpan(partID: "unknown", measureNumber: 1, sourceMeasureIndex: 0,
        sourceMeasureNumberToken: nil, occurrenceIndex: 0, startTick: 0, endTick: 480)
    let source = ScoreSourceLocation(measure: missing.occurrenceID, elementPath: [1])
    #expect(layout.definition(staffNumber: 1, atTick: 0, atSource: source) == nil)
    #expect(layout.definition(staffNumber: 3, atTick: 0, atSource: source) == normal)
    #expect(layout.groups(atTick: 0, atSource: source).map(\.identity) == [.neutral])
    #expect(layout.definition(staffNumber: 1, atTick: 240) == hidden)
}

@Test
func staffStateIndexPreservesMixedAndNeutralDeclarations() {
    typealias Layout = ScoreStaffLayout
    let measure = ScoreMeasureSpan(partID: "P1", measureNumber: 1,
        sourceMeasureIndex: 0, sourceMeasureNumberToken: nil, occurrenceIndex: 0,
        startTick: 0, endTick: 0)
    let first = ScoreSourceLocation(measure: measure.occurrenceID, elementPath: [1])
    let last = ScoreSourceLocation(measure: measure.occurrenceID, elementPath: [3])
    let normal = Layout.Definition(lineCount: 5)
    let changed = Layout.Definition(lineCount: 4)
    let neutral = Layout.Definition(lineCount: 3)
    let spans: [Layout.StaffSpan] = [
        .init(staffNumber: 1, startTick: 0, endTick: 0, definition: normal, sourceLocation: first),
        .init(staffNumber: 1, startTick: 0, endTick: 1, definition: neutral),
        .init(staffNumber: 1, startTick: 0, endTick: 0, definition: changed, sourceLocation: last)
    ]
    let groups: [Layout.GroupSpan] = [
        .init(identity: .part("P1"), memberPartIDs: ["P1"], staffNumbers: [1],
              startTick: 0, endTick: 0, symbol: nil, sourceLocation: first),
        .init(identity: .neutral, memberPartIDs: [], staffNumbers: [2], startTick: 0, endTick: 1, symbol: nil),
        .init(identity: .part("P1"), memberPartIDs: ["P1"], staffNumbers: [],
              startTick: 0, endTick: 0, symbol: nil, sourceLocation: last)
    ]
    for measures in [[], [measure]] {
        let layout = Layout(staffSpans: spans, groupSpans: groups, measureSpans: measures)
        #expect(layout.definition(staffNumber: 1, atTick: 0, atSource: first) == neutral)
        #expect(layout.definition(staffNumber: 1, atTick: 0, atSource: last) == changed)
        #expect(layout.groups(atTick: 0, atSource: first).map(\.identity) == [.part("P1"), .neutral])
        #expect(layout.groups(atTick: 0, atSource: last).map(\.identity) == [.neutral])
    }
}

@Test
func staffPartIndexRetainsAllOwnersAndOnlyUniqueStaffAssignments() {
    let owners: [(Int, String?)] = [(4, "R"), (1, "R"), (1, "R"), (2, "L"),
        (4, "L"), (2, nil), (3, nil), (5, "L"), (5, "R")]
    let spans: [ScoreStaffLayout.StaffSpan] = owners.enumerated().map { index, owner in
        .init(staffNumber: owner.0, partID: owner.1, startTick: index,
              endTick: index + 1, definition: .init())
    }
    for values in [spans, Array(spans.reversed())] {
        let layout = ScoreStaffLayout(staffSpans: values)
        #expect(layout.uniquePartByStaff == [1: "R", 2: "L"])
        #expect(layout.staffNumbers(inPart: "R") == [1, 4, 5])
        #expect(layout.staffNumbers(inPart: "L") == [2, 4, 5])
        #expect(layout.staffNumbers(inPart: "unknown").isEmpty)
    }
    let empty = ScoreStaffLayout()
    #expect(empty.uniquePartByStaff.isEmpty && empty.staffNumbers(inPart: "R").isEmpty)
}
