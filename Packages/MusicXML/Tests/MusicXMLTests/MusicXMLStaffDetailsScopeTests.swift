import Foundation
import MusicXML
import Testing

struct MusicXMLStaffDetailsScopeTests {
    @Test(arguments: [false, true])
    func unnumberedDetailsUseStaffOneForEmptyAndMaterializedLowerStaves(timewise: Bool) throws {
        for hasLowerNote in [false, true] {
            let score = try staffScopeScore([
                """
                <attributes><divisions>1</divisions><staves>2</staves>
                <staff-details print-object="no" print-spacing="no"><staff-type>cue</staff-type><staff-lines>3</staff-lines>
                <line-detail line="2" width="1.5" color="#80112233" line-type="dashed"/>
                <staff-size scaling="50">75</staff-size></staff-details></attributes>
                \(staffScopeNote(1))
                \(hasLowerNote ? "<backup><duration>1</duration></backup>" + staffScopeNote(2) : "")
                """
            ], timewise: timewise)
            let declaration = try #require(staffScopeDetails(score).first)
            #expect(!declaration.hasStaffNumber && declaration.staffNumber == nil)
            #expect(score.notes.count == (hasLowerNote ? 2 : 1))
            #expect(score.notes.allSatisfy { $0.sourceID != nil && $0.sourceReference != nil })
            let measure = try #require(score.measures.first?.sourceMeasureID)
            let ordinary = try MusicXMLStaffLayoutTimeline(
                measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
            for defaults in [[], [1], [1, 2], [2, 3]] {
                let timeline = try MusicXMLStaffLayoutTimeline(
                    measures: score.measures, attributes: score.writtenAttributes,
                    notes: score.notes, defaultStaffNumbers: defaults)
                let upper = timeline.definition(measure: measure, offset: 0, staff: 1)
                #expect(upper.isPresent && !upper.isVisible && !upper.reservesSpace)
                #expect(upper.kind == .cue && upper.lineCount == 3)
                #expect(upper.staffSizePercent == 75 && upper.notationSizePercent == 50)
                #expect(upper.lineStyles.count == 1)
                let line = try #require(upper.lineStyles[2])
                #expect(line.isVisible && line.hasWidth && line.width == 1.5)
                #expect(line.appearance.lineType == .dashed && line.appearance.style.color == 0x80112233)
                #expect(timeline.definition(measure: measure, offset: 0, staff: 2) == .init())
                #expect(timeline.definition(measure: measure, offset: 0, staff: 3) == .init(isPresent: false))
                for staff in 1...3 {
                    #expect(timeline.definition(measure: measure, offset: 0, staff: staff)
                        == ordinary.definition(measure: measure, offset: 0, staff: staff))
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func numberedLowerDetailsSurviveUnnumberedChangesAndRepeatVisits(timewise: Bool) throws {
        let score = try staffScopeScore([
            """
            <attributes><divisions>1</divisions><staves>2</staves>
            <staff-details number="2"><staff-type>cue</staff-type><staff-lines>3</staff-lines>
            <line-detail line="2" line-type="dashed"/><staff-size scaling="60">80</staff-size>
            </staff-details></attributes>\(staffScopeNote(1))
            """,
            """
            <barline location="left"><repeat direction="forward"/></barline>
            <attributes><staff-details print-object="no"><staff-type>editorial</staff-type>
            <staff-lines>1</staff-lines></staff-details></attributes>\(staffScopeNote(1))
            """,
            """
            \(staffScopeNote(1))
            <attributes><staff-details number="2"><staff-lines>4</staff-lines>
            <line-detail line="4" line-type="dotted"/><staff-size scaling="70">90</staff-size></staff-details>
            <staff-details><staff-lines>2</staff-lines></staff-details></attributes>
            \(staffScopeNote(1))<barline location="right"><repeat direction="backward"/></barline>
            """,
            """
            <attributes><staff-details print-object="yes" print-spacing="yes"><staff-type>regular</staff-type>
            <staff-lines>5</staff-lines><staff-size scaling="100">100</staff-size></staff-details></attributes>
            \(staffScopeNote(1))
            """
        ], timewise: timewise)
        let timeline = try MusicXMLStaffLayoutTimeline(
            measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
        let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
        #expect(expanded.didExpand && expanded.approximationReason == nil)
        #expect(expanded.score.measures.count == 6)
        #expect(expanded.score.writtenAttributes == score.writtenAttributes)
        #expect(expanded.score.source?.originalData == score.source?.originalData)
        let allVisits = try timeline.performedSpans(measures: expanded.score.measures)
            .sorted { $0.startTick < $1.startTick }
        let visits = allVisits.filter { $0.startTick < $0.endTick }
        try #require(visits.count == 8)
        #expect(visits.map(\.source.measure) == [0, 1, 2, 2, 1, 2, 2, 3].map { score.measures[$0].sourceMeasureID })
        #expect(visits.map(\.startTick) == [0, 3840, 7680, 11520, 15360, 19200, 23040, 26880])
        #expect(visits.map(\.endTick) == [3840, 7680, 11520, 15360, 19200, 23040, 26880, 30720])
        #expect(visits.map { $0.definition(1).lineCount } == [5, 1, 1, 2, 1, 1, 2, 5])
        #expect(visits.map { $0.definition(2).lineCount } == [3, 3, 3, 4, 3, 3, 4, 4])
        #expect(visits.map { $0.definition(2).staffSizePercent } == [80, 80, 80, 90, 80, 80, 90, 90])
        #expect(visits.allSatisfy { $0.definition(2).kind == .cue && $0.definition(2).isVisible })
        #expect(visits[1].definition(1).kind == .editorial && !visits[1].definition(1).isVisible)
        #expect(visits[7].definition(1).kind == .regular && visits[7].definition(1).isVisible)
        #expect(visits[7].definition(1).staffSizePercent == 100 && visits[7].definition(1).lineStyles.isEmpty)
        #expect(visits[0].definition(2).lineStyles[2]?.appearance.lineType == .dashed)
        #expect(visits[3].definition(2).lineStyles[2] == nil)
        #expect(visits[3].definition(2).lineStyles[4]?.appearance.lineType == .dotted)
        #expect(visits[4].definition(2) == visits[1].definition(2))
        #expect(visits[7].definition(2) == visits[6].definition(2))
        let entering = allVisits.filter { $0.startTick == $0.endTick }
        try #require(entering.count == 4)
        #expect(allVisits.count == visits.count + entering.count)
        #expect(entering.map(\.source.measure) == [0, 1, 1, 3].map { score.measures[$0].sourceMeasureID })
        #expect(entering.map(\.measureOccurrenceID) == [0, 1, 3, 5].map { expanded.score.measures[$0].occurrenceID })
        #expect(entering.map(\.startTick) == [0, 3840, 15360, 26880])
        #expect(entering.map(\.endTick) == [0, 3840, 15360, 26880])
        #expect(entering.map(\.staffCount) == [1, 2, 2, 2])
        let lower3 = MusicXMLStaffDefinition(lineCount: 3,
            lineStyles: [2: .init(appearance: .init(
                style: .init(sourceAttributes: .init(["line": "2", "line-type": "dashed"])), lineType: .dashed))],
            kind: .cue, staffSizePercent: 80, notationSizePercent: 60)
        let lower4 = MusicXMLStaffDefinition(lineCount: 4,
            lineStyles: [4: .init(appearance: .init(
                style: .init(sourceAttributes: .init(["line": "4", "line-type": "dotted"])), lineType: .dotted))],
            kind: .cue, staffSizePercent: 90, notationSizePercent: 70)
        let upper2 = MusicXMLStaffDefinition(isVisible: false, lineCount: 2, kind: .editorial)
        #expect(entering.map { $0.source.definitions } == [[:], [2: lower3], [2: lower3], [1: upper2, 2: lower4]])
        #expect(entering.allSatisfy {
            $0.partID == "P1" && $0.source.startOffset == 0 && $0.source.endOffset == 0
                && $0.source.sourceReference == nil && $0.symbol == nil
        })
    }

    @Test(arguments: [false, true])
    func presentInvalidStaffNumbersNeverSelectTheDefaultStaff(timewise: Bool) throws {
        let cases: [(String, Int?)] = [
            ("", nil), ("unknown", nil), ("0", 0), ("-1", -1),
            ("1.5", nil), (String(Int.max) + "0", nil)
        ]
        for (token, number) in cases {
            let score = try staffScopeScore([
                """
                <attributes><divisions>1</divisions><staves>2</staves>
                <staff-details number="1"><staff-lines>3</staff-lines></staff-details>
                <staff-details number="2"><staff-lines>4</staff-lines></staff-details></attributes>
                \(staffScopeNote(1))
                """,
                """
                <attributes><staff-details number="\(token)" print-object="no"><staff-lines>1</staff-lines>
                </staff-details></attributes>\(staffScopeNote(1))
                """,
                "<attributes><staff-details><staff-lines>2</staff-lines></staff-details></attributes>" + staffScopeNote(1)
            ], timewise: timewise)
            let details = staffScopeDetails(score)
            try #require(details.count == 4)
            #expect(details[2].hasStaffNumber && details[2].staffNumber == number)
            #expect(!details[3].hasStaffNumber && details[3].staffNumber == nil)
            let declaration = try #require(score.writtenAttributes.first {
                $0.sourceMeasureID.sourceMeasureIndex == 2
            })
            #expect(declaration.sourceReference != nil && declaration.sourceElement?.attributes["number"] == token)
            let timeline = try MusicXMLStaffLayoutTimeline(
                measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
            let invalidMeasure = score.measures[1].sourceMeasureID
            #expect(timeline.definition(measure: invalidMeasure, offset: 0, staff: 1) == .init(lineCount: 3))
            #expect(timeline.definition(measure: invalidMeasure, offset: 0, staff: 2) == .init(lineCount: 4))
            let restoredMeasure = score.measures[2].sourceMeasureID
            #expect(timeline.definition(measure: restoredMeasure, offset: 0, staff: 1) == .init(lineCount: 2))
            #expect(timeline.definition(measure: restoredMeasure, offset: 0, staff: 2) == .init(lineCount: 4))
        }
    }

    @Test(arguments: [false, true])
    func defaultStaffScopeRetainsDeclarationsWhileStaffCountIsZero(timewise: Bool) throws {
        func measures(number: String) -> [String] {
            let declarations = [
                "<divisions>1</divisions><staves>2</staves><staff-details\(number)><staff-lines>1</staff-lines></staff-details><staff-details number=\"2\"><staff-lines>4</staff-lines></staff-details>",
                "<staves>1</staves>",
                "<staves>3</staves><staff-details\(number)><staff-lines>2</staff-lines></staff-details>",
                "<staves>0</staves><staff-details\(number)><staff-lines>3</staff-lines></staff-details><staff-details number=\"2\"><staff-lines>6</staff-lines></staff-details>",
                "<staves>2</staves>",
                "<staves>\(Int.max)</staves><staff-details\(number)><staff-lines>7</staff-lines></staff-details>",
                "<staves>unknown</staves>", "<staves>-1</staves>",
                "<staves>\(Int.max)0</staves>", "<staves></staves>"
            ]
            return declarations.map { "<attributes>\($0)</attributes><forward><duration>1</duration></forward>" }
        }
        let implicit = try staffScopeScore(measures(number: ""), timewise: timewise)
        let explicit = try staffScopeScore(measures(number: " number=\"1\""), timewise: timewise)
        #expect(implicit.notes.isEmpty && explicit.notes.isEmpty)
        let implicitTimeline = try MusicXMLStaffLayoutTimeline(
            measures: implicit.measures, attributes: implicit.writtenAttributes, notes: implicit.notes)
        let explicitTimeline = try MusicXMLStaffLayoutTimeline(
            measures: explicit.measures, attributes: explicit.writtenAttributes, notes: explicit.notes)
        let counts = [2, 1, 3, 0, 2, Int.max, Int.max, Int.max, Int.max, Int.max]
        let upperLines = [1, 1, 2, 3, 3, 7, 7, 7, 7, 7]
        let lowerLines = [4, 4, 4, 6, 6, 6, 6, 6, 6, 6]
        try #require(implicit.measures.count == counts.count && explicit.measures.count == counts.count)
        for index in counts.indices {
            let measure = implicit.measures[index].sourceMeasureID
            let explicitMeasure = explicit.measures[index].sourceMeasureID
            let allSpans = try #require(implicitTimeline.spans[measure])
            let positive = allSpans.filter { $0.startOffset < $0.endOffset }
            try #require(positive.count == 1)
            let span = positive[0]
            #expect(span.staffCount == counts[index])
            #expect(span.definitions.count <= 2)
            #expect(span.definition(1).lineCount == upperLines[index])
            #expect(span.definition(2).lineCount == lowerLines[index])
            for staff in [1, 2, 3, Int.max] {
                let definition = implicitTimeline.definition(measure: measure, offset: 0, staff: staff)
                #expect(definition.isPresent == (staff <= counts[index]))
                #expect(definition == explicitTimeline.definition(measure: explicitMeasure, offset: 0, staff: staff))
            }
            #expect(span.definition(3).lineCount == 5 && span.definition(Int.max).lineCount == 5)
            let entering = allSpans.filter { $0.startOffset == $0.endOffset }
            try #require(entering.count == 1)
            #expect(allSpans.count == positive.count + entering.count)
            let point = entering[0]
            #expect(point.measure == measure && point.startOffset == 0 && point.endOffset == 0)
            #expect(point.sourceReference == nil && point.symbol == nil)
            #expect(point.staffCount == (index == 0 ? 1 : counts[index - 1]))
            let priorDefinitions: [Int: MusicXMLStaffDefinition] = index == 0 ? [:] : [
                1: .init(lineCount: upperLines[index - 1]),
                2: .init(lineCount: lowerLines[index - 1])]
            #expect(point.definitions == priorDefinitions)
        }
        let invalidCounts = implicit.writtenAttributes.filter {
            if case .staves(nil) = $0.content { return true }
            return false
        }
        #expect(invalidCounts.count == 4 && invalidCounts.allSatisfy { $0.declaredStaffCount == Int.max })
    }

    @Test(arguments: [false, true])
    func parserAlternateClassificationUsesOnlyTheDeclaredStaff(timewise: Bool) throws {
        let notes = staffScopeNote(1) + "<backup><duration>1</duration></backup>" + staffScopeNote(2)
        for kind in ["regular", "cue", "ossia", "editorial", "alternate"] {
            let score = try staffScopeScore([
                "<attributes><divisions>1</divisions><staves>2</staves><staff-details><staff-type>\(kind)</staff-type>"
                    + "</staff-details></attributes>" + notes
            ], timewise: timewise)
            try #require(score.notes.count == 2)
            let upper = try #require(score.notes.first { $0.staff == 1 })
            let lower = try #require(score.notes.first { $0.staff == 2 })
            #expect(upper.staffTypeToken == kind && upper.isSoundingNote == (kind != "alternate"))
            #expect(lower.staffTypeToken == nil && lower.isSoundingNote)
        }
        let score = try staffScopeScore([
            """
            <attributes><divisions>1</divisions><staves>2</staves>
            <staff-details number="2"><staff-type>alternate</staff-type></staff-details>
            <staff-details><staff-type>cue</staff-type></staff-details></attributes>\(notes)
            """,
            "<attributes><staff-details><staff-type>regular</staff-type></staff-details></attributes>" + notes
        ], timewise: timewise)
        let upper = score.notes.filter { $0.staff == 1 }
        let lower = score.notes.filter { $0.staff == 2 }
        #expect(upper.count == 2 && lower.count == 2 && score.notes.count == 4)
        #expect(upper.map(\.staffTypeToken) == ["cue", "regular"] && upper.allSatisfy(\.isSoundingNote))
        #expect(lower.map(\.staffTypeToken) == ["alternate", "alternate"] && lower.allSatisfy { !$0.isSoundingNote })
        #expect(score.notes.allSatisfy { $0.sourceID != nil && $0.sourceReference != nil })
    }

    @Test(arguments: [false, true])
    func programmaticStaffDetailsUseTypedScopeWithoutReinterpretingSource(timewise: Bool) throws {
        let score = try staffScopeScore([
            """
            <attributes><divisions>1</divisions><staves>2</staves>
            <staff-details number="2"><staff-lines>4</staff-lines></staff-details></attributes>\(staffScopeNote(1))
            """
        ], timewise: timewise)
        let index = try #require(score.writtenAttributes.firstIndex {
            if case .staffDetails = $0.content { return true }
            return false
        })
        let original = score.writtenAttributes[index]
        let cases: [(MusicXMLStaffDetails, Int, Int)] = [
            (.init(changes: [.lineCount(3)]), 3, 5),
            (.init(staffNumber: 1, changes: [.lineCount(3)]), 3, 5),
            (.init(staffNumber: 2, changes: [.lineCount(3)]), 5, 3),
            (.init(hasStaffNumber: true, changes: [.lineCount(3)]), 5, 5),
            (.init(staffNumber: 0, changes: [.lineCount(3)]), 5, 5),
            (.init(staffNumber: -1, changes: [.lineCount(3)]), 5, 5)
        ]
        let measure = try #require(score.measures.first?.sourceMeasureID)
        for (details, upperLines, lowerLines) in cases {
            var attributes = score.writtenAttributes
            attributes[index].content = .staffDetails(details)
            #expect(attributes[index].sourceReference == original.sourceReference)
            #expect(attributes[index].sourceElement == original.sourceElement)
            #expect(attributes[index].sourceMeasureID == original.sourceMeasureID)
            let timeline = try MusicXMLStaffLayoutTimeline(
                measures: score.measures, attributes: attributes, notes: score.notes, defaultStaffNumbers: [1, 2])
            #expect(timeline.definition(measure: measure, offset: 0, staff: 1) == .init(lineCount: upperLines))
            #expect(timeline.definition(measure: measure, offset: 0, staff: 2) == .init(lineCount: lowerLines))
            if details.staffNumber != nil { #expect(details.hasStaffNumber) }
        }
        #expect(staffScopeDetails(score).first?.staffNumber == 2)
        #expect(staffScopeDetails(score).first?.changes == [.lineCount(4)])
    }
}

private func staffScopeDetails(_ score: MusicXMLScore) -> [MusicXMLStaffDetails] {
    score.writtenAttributes.compactMap {
        if case let .staffDetails(details) = $0.content { return details }
        return nil
    }
}

private func staffScopeNote(_ staff: Int) -> String {
    "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>"
        + "<voice>\(staff)</voice><type>quarter</type><staff>\(staff)</staff></note>"
}

private func staffScopeScore(_ measures: [String], timewise: Bool) throws -> MusicXMLScore {
    let partList = "<part-list><score-part id=\"P1\"><part-name>Instrument</part-name></score-part></part-list>"
    let body = measures.enumerated().map {
        let content = timewise ? "<part id=\"P1\">\($0.element)</part>" : $0.element
        return "<measure number=\"\($0.offset + 1)\">\(content)</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let parts = timewise ? body : "<part id=\"P1\">\(body)</part>"
    let data = Data("<\(root) version=\"4.0\">\(partList)\(parts)</\(root)>".utf8)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.source?.originalData == data)
    return score
}
