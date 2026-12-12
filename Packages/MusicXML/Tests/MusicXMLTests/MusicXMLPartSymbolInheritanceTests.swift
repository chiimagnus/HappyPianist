import Foundation
import MusicXML
import Testing

struct MusicXMLPartSymbolInheritanceTests {
    @Test(arguments: [false, true])
    func invalidPartSymbolsKeepTheCompleteInheritedDeclaration(timewise: Bool) throws {
        for kind in [MusicXMLPartSymbol.Kind.square, .bracket] {
            for invalid in ["unknown", ""] {
                let score = try parsePartSymbols([
                    """
                    <attributes><divisions>1</divisions><staves>2</staves>
                    <part-symbol top-staff="1" bottom-staff="2" default-x="1.25" color="#80112233">\(kind.rawValue)</part-symbol></attributes>
                    \(partSymbolNote)
                    """,
                    "<attributes><part-symbol>\(invalid)</part-symbol></attributes>" + partSymbolNote,
                    partSymbolNote
                ], timewise: timewise)
                let declarations = partSymbolDeclarations(score)
                #expect(declarations.count == 2)
                #expect(declarations.last?.content == .partSymbol(nil))
                #expect(declarations.last?.sourceElement?.text == invalid)
                #expect(declarations.last?.sourceReference != nil)

                let timeline = try MusicXMLStaffLayoutTimeline(
                    measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
                let first = try #require(timeline.spans[score.measures[0].sourceMeasureID]?.first?.symbol)
                #expect(first.kind == kind)
                #expect(first.topStaff == 1 && first.bottomStaff == 2)
                #expect(first.hasTopStaff && first.hasBottomStaff)
                #expect(first.style.position.defaultX == 1.25 && first.style.color == 0x80112233)
                #expect(declarations.first?.content == .partSymbol(first))
                for measure in score.measures {
                    let spans = try #require(timeline.spans[measure.sourceMeasureID])
                    #expect(spans.count == 1)
                    #expect(spans.first?.symbol == first)
                    #expect(spans.first?.symbol?.resolvedRange(staffCount: 2) == 1...2)
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func sameOffsetPartSymbolsUseOnlyValidDeclarationsInDocumentOrder(timewise: Bool) throws {
        let cases: [([String], MusicXMLPartSymbol.Kind?)] = [
            (["square", "unknown"], .square),
            (["square", ""], .square),
            (["unknown", "square"], .square),
            (["", "bracket"], .bracket),
            (["square", "unknown", "bracket"], .bracket),
            (["square", "none", "unknown"], .some(.none)),
            (["square", "unknown", "none"], .some(.none)),
            (["unknown", ""], nil),
            (["square", "none", "bracket"], .bracket),
            (["brace", "unknown"], .brace),
            (["line", ""], .line)
        ]
        for (tokens, expected) in cases {
            let symbols = tokens.map { "<part-symbol>\($0)</part-symbol>" }.joined()
            let score = try parsePartSymbols([
                "<attributes><divisions>1</divisions><staves>2</staves>\(symbols)</attributes>" + partSymbolNote
            ], timewise: timewise)
            let declarations = partSymbolDeclarations(score)
            #expect(declarations.map { $0.sourceElement?.text } == tokens.map(Optional.some))
            #expect(declarations.allSatisfy { $0.offsetTicks == 0 })
            #expect(declarations.map(\.sourceOrdinal) == declarations.map(\.sourceOrdinal).sorted())
            let timeline = try MusicXMLStaffLayoutTimeline(
                measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
            let spans = try #require(timeline.spans[score.measures[0].sourceMeasureID])
            #expect(spans.count == 1)
            #expect(spans.first?.symbol?.kind == expected)
            if expected == .some(.none) {
                #expect(spans.first?.symbol != nil)
            }
        }
    }

    @Test(arguments: [false, true])
    func inheritedAndExplicitNoneSymbolsFollowRepeatedMeasureVisits(timewise: Bool) throws {
        for invalid in ["unknown", ""] {
            let score = try parsePartSymbols([
                """
                <attributes><divisions>1</divisions><staves>2</staves><part-symbol>square</part-symbol></attributes>
                <barline location="left"><repeat direction="forward"/></barline>\(partSymbolNote)
                """,
                "<attributes><part-symbol>\(invalid)</part-symbol></attributes>" + partSymbolNote
                    + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>",
                "<attributes><part-symbol>none</part-symbol></attributes>" + partSymbolNote,
                "<attributes><part-symbol>bracket</part-symbol></attributes>" + partSymbolNote
            ], timewise: timewise)
            let timeline = try MusicXMLStaffLayoutTimeline(
                measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
            let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
            #expect(expanded.didExpand && expanded.approximationReason == nil)
            #expect(expanded.score.measures.count == 6)
            let visits = try timeline.performedSpans(measures: expanded.score.measures)
                .sorted { $0.startTick < $1.startTick }
            let sourceOrder = [0, 1, 0, 1, 2, 3]
            #expect(visits.map(\.source.measure) == sourceOrder.map { score.measures[$0].sourceMeasureID })
            #expect(visits.map(\.startTick) == Array(0..<6).map { $0 * 3840 })
            #expect(visits.map(\.endTick) == Array(1...6).map { $0 * 3840 })
            let expected: [MusicXMLPartSymbol.Kind?] = [.square, .square, .square, .square, .some(.none), .bracket]
            #expect(visits.map { $0.symbol?.kind } == expected)
            #expect(visits[4].symbol != nil)
            #expect(visits[1].symbol == visits[0].symbol && visits[3].symbol == visits[2].symbol)
            #expect(partSymbolDeclarations(score).map { $0.sourceElement?.text } == ["square", invalid, "none", "bracket"])
        }
    }
}

private let partSymbolNote =
    "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"

private func partSymbolDeclarations(_ score: MusicXMLScore) -> [MusicXMLWrittenAttribute] {
    score.writtenAttributes.filter {
        if case .partSymbol = $0.content { return true }
        return false
    }
}

private func parsePartSymbols(_ measures: [String], timewise: Bool) throws -> MusicXMLScore {
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body: String
    if timewise {
        body = measures.enumerated().map {
            "<measure number=\"\($0.offset + 1)\"><part id=\"P1\">\($0.element)</part></measure>"
        }.joined()
    } else {
        body = "<part id=\"P1\">" + measures.enumerated().map {
            "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>"
        }.joined() + "</part>"
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    return try MusicXMLParser(ticksPerQuarter: 3840)
        .parse(data: Data("<\(root) version=\"4.0\">\(partList)\(body)</\(root)>".utf8))
}
