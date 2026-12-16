import Foundation
import MusicXML
import Testing

private func transposedScore(_ bodies: [String], timewise: Bool, name: String) throws -> MusicXMLScore {
    let root = timewise ? "score-timewise" : "score-partwise"
    let measures = bodies.enumerated().map { index, body in
        let content = timewise ? "<part id=\"P1\">\(body)</part>" : body
        return "<measure number=\"\(index + 1)\">\(content)</measure>"
    }.joined()
    let contents = timewise ? measures : "<part id=\"P1\">\(measures)</part>"
    let data = Data("""
        <\(root) version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        \(contents)</\(root)>
        """.utf8)
    if let folder = ProcessInfo.processInfo.environment["TRANSPOSE_EVIDENCE"] {
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(root)-\(name).musicxml"))
    }
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.source?.originalData == data)
    return score
}

private let setup = "<divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>"
private let notes = """
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <backup><duration>1</duration></backup>
    <note><pitch><step>E</step><octave>3</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
    """
private let forward = "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
private let backward = "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"

@Test(arguments: [false, true], ["staff", "global", "decimal", "fractional", "two", "implicit", "mixed-global-first", "mixed-global-last"])
private func transposeRespectsStaffAndDecimalSyntax(timewise: Bool, scenario: String) throws {
    let first = "<transpose number=\"1\"><chromatic>-2</chromatic></transpose>"
    let second = "<transpose number=\"2\"><chromatic>3</chromatic></transpose>"
    let declarations: String
    let expected: [Double?]
    switch scenario {
    case "staff": declarations = second; expected = [nil, 3]
    case "global": declarations = "<transpose><chromatic>3</chromatic></transpose>"; expected = [3, 3]
    case "decimal": declarations = "<transpose number=\"2\"><chromatic>3.0</chromatic></transpose>"; expected = [nil, 3]
    case "fractional": declarations = "<transpose number=\"2\"><chromatic>+.50</chromatic></transpose>"; expected = [nil, 0.5]
    case "two": declarations = first + second; expected = [-2, 3]
    case "mixed-global-first":
        declarations = "<transpose><chromatic>4</chromatic></transpose>" + second; expected = [4, 3]
    case "mixed-global-last":
        declarations = second + "<transpose><chromatic>4</chromatic></transpose>"; expected = [4, 3]
    default: declarations = first; expected = [-2, nil]
    }
    let voices = scenario == "implicit" ? notes.replacingOccurrences(of: "<staff>1</staff>", with: "") : notes
    let source = try transposedScore(["<attributes>\(setup)\(declarations)</attributes>" + forward + voices + backward],
        timewise: timewise, name: scenario)
    #expect(source.notes.map { source.effectiveTranspose(for: $0)?.chromatic } == expected)
    let unfolded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(unfolded.didExpand && unfolded.approximationReason == nil)
    #expect(unfolded.score.notes.map { unfolded.score.effectiveTranspose(for: $0)?.chromatic } == expected + expected)
    #expect(unfolded.score.transposeEvents.map(\.sourceReference) ==
        source.transposeEvents.map(\.sourceReference) + source.transposeEvents.map(\.sourceReference))
    #expect(unfolded.score.transposeEvents.map(\.sourceElement) ==
        source.transposeEvents.map(\.sourceElement) + source.transposeEvents.map(\.sourceElement))
}

@Test(arguments: [false, true], ["0", "-1", "bad", "1.5", "9223372036854775808", ""])
private func malformedTransposeStaffNeverBecomesGlobal(timewise: Bool, staff: String) throws {
    let body = "<attributes>\(setup)<transpose number=\"\(staff)\"><chromatic>2</chromatic></transpose></attributes>"
    let score = try transposedScore([body + notes], timewise: timewise, name: "invalid-staff-\(staff)")
    #expect(score.notes.allSatisfy { score.effectiveTranspose(for: $0) == nil })
}

@Test(arguments: [false, true], ["none", "staff", "global", "explicit-zero", "late-global"])
private func transposeRepeatRestoresOnlyTheOriginalScope(timewise: Bool, initial: String) throws {
    let start: String = switch initial {
    case "staff": "<transpose number=\"1\"><chromatic>4</chromatic></transpose>"
    case "global": "<transpose><chromatic>4</chromatic></transpose>"
    case "explicit-zero": "<transpose number=\"1\"><chromatic>0</chromatic></transpose>"
    default: ""
    }
    let lateScope = initial == "late-global" ? "" : " number=\"2\""
    let source = try transposedScore([
        "<attributes>\(setup)\(start)</attributes>" + notes,
        forward + notes,
        "<attributes><transpose\(lateScope)><chromatic>-1</chromatic></transpose></attributes>" + notes + backward
    ], timewise: timewise, name: "restore-\(initial)")
    let unfolded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    try #require(unfolded.didExpand && unfolded.approximationReason == nil)
    let opening: [Double?] = switch initial {
    case "staff": [4, nil]
    case "global": [4, 4]
    case "explicit-zero": [0, nil]
    default: [nil, nil]
    }
    let changed: [Double?] = [initial == "late-global" ? -1 : opening[0], -1]
    let visits = opening + opening + changed + opening + changed
    #expect(unfolded.score.notes.map { unfolded.score.effectiveTranspose(for: $0)?.chromatic } == visits)
    let clears = unfolded.score.transposeEvents.filter(\.clearsTraversalState)
    #expect(clears.count == (initial == "global" ? 0 : 1))
    #expect(clears.allSatisfy { $0.sourceReference == nil && $0.sourceElement == nil && $0.scope.staff == nil })
}

@Test(arguments: [false, true], [false, true])
private func transposeAtRepeatEntryRespectsGraceBeforeSameTickDeclaration(timewise: Bool, inheritsGlobal: Bool) throws {
    let opening = inheritsGlobal ? "<transpose><chromatic>4</chromatic></transpose>" : ""
    let grace = "<note><grace/><pitch><step>F</step><octave>3</octave></pitch><type>eighth</type><staff>2</staff></note>"
    let source = try transposedScore([
        "<attributes>\(setup)\(opening)</attributes>" + notes,
        forward + grace + "<attributes><transpose number=\"2\"><chromatic>8</chromatic></transpose></attributes>" + notes,
        "<attributes><transpose number=\"2\"><chromatic>2</chromatic></transpose></attributes>" + notes + backward,
    ], timewise: timewise, name: "grace-at-entry-\(inheritsGlobal)")
    let expected: Double? = inheritsGlobal ? 4 : nil
    let firstGrace = source.notes.first(where: \.isGrace)
    let writtenGrace = try #require(firstGrace)
    #expect(source.effectiveTranspose(for: writtenGrace)?.chromatic == expected)
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    try #require(expanded.didExpand && expanded.approximationReason == nil)
    let actual = expanded.score
    let graces = actual.notes.filter(\.isGrace)
    #expect(graces.count == 2)
    #expect(graces.map { actual.effectiveTranspose(for: $0)?.chromatic } == [expected, expected])
    let changed = actual.notes.filter { !$0.isGrace && $0.staff == 2 && $0.sourceID?.measureID.sourceMeasureIndex == 2 }
    #expect(changed.count == 2)
    #expect(changed.map { actual.effectiveTranspose(for: $0)?.chromatic } == [8, 8])
}

@Test(arguments: [false, true], ["<double above=\"yes\"/>", "<double above=\"no\"/>", "<double/>", ""])
private func transposeRetainsDiatonicOctaveAndDoubling(timewise: Bool, doubling: String) throws {
    let expected: MusicXMLOctaveDirection? = switch doubling {
    case "<double above=\"yes\"/>": .up
    case "": nil
    default: .down
    }
    let body = "<attributes>\(setup)<transpose number=\" +2 \" id=\"bassTransposition\">"
        + "<diatonic> +1 </diatonic><chromatic> -0.5 </chromatic><octave-change> -1 </octave-change>"
        + doubling + "</transpose></attributes>"
    let source = try transposedScore([body + forward + notes + backward], timewise: timewise,
        name: "doubling-\(expected?.rawValue ?? "none")-\(doubling.contains("above"))")
    let event = try #require(source.transposeEvents.first)
    #expect(source.transposeEvents.count == 1)
    #expect(event.scope.staff == 2)
    #expect(event.diatonic == 1 && event.chromatic == -0.5 && event.octaveChange == -1)
    #expect(event.doubling == expected)
    #expect(event.sourceElement?.attributes["id"] == "bassTransposition")
    #expect(event.sourceReference?.originalElementPath != nil)
    let unfolded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    try #require(unfolded.didExpand && unfolded.approximationReason == nil)
    #expect(unfolded.score.transposeEvents.map(\.doubling) == [expected, expected])
    #expect(unfolded.score.transposeEvents.map(\.measureOccurrenceID) == unfolded.score.measures.map { Optional($0.occurrenceID) })
    #expect(unfolded.score.notes.map(\.writtenPitch) == source.notes.map(\.writtenPitch) + source.notes.map(\.writtenPitch))
}

@Test(arguments: [false, true], ["1e-2", "NaN", "INF", "", "1 2", "--1", "\u{A0}2", "0." + String(repeating: "0", count: 400) + "1"])
private func invalidOrUnrepresentableChromaticDoesNotBecomeZero(timewise: Bool, token: String) throws {
    let initial = "<transpose number=\"2\"><chromatic>4</chromatic></transpose>"
    let invalid = "<transpose number=\"2\"><chromatic>\(token)</chromatic></transpose>"
    let source = try transposedScore(["<attributes>\(setup)\(initial)</attributes>" + notes,
                                     "<attributes>\(invalid)</attributes>" + notes],
        timewise: timewise, name: "invalid-chromatic-\(token.count)-\(token.prefix(3))")
    #expect(source.transposeEvents.count == 1)
    #expect(source.notes.map { source.effectiveTranspose(for: $0)?.chromatic } == [nil, 4, nil, 4])
}
