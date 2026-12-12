import Foundation
@testable import MusicXML
import Testing
import ZIPFoundation

private let wedgeSourceBody = """
<attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
<barline location="left"><repeat direction="forward"/></barline>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>3</voice><type>quarter</type><staff>2</staff></note>
<direction placement="above"><direction-type><wedge type="crescendo" number="1" spread="0" niente="yes" line-type="dashed" dash-length="4" space-length="2" default-x="15" default-y="18" relative-x="3" relative-y="-2" color="#112233" id="w1"/></direction-type><direction-type><wedge type="diminuendo" number="2" spread="16"/></direction-type><offset sound="no">-1</offset><voice>3</voice><staff>2</staff></direction>
<direction placement="above"><direction-type><wedge type="continue" number="1" spread="8"/></direction-type><offset sound="yes">0.5</offset><voice>3</voice><staff>2</staff></direction>
<note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>3</voice><type>quarter</type><staff>2</staff></note>
<direction placement="above"><direction-type><wedge type="stop" number="1" spread="14"/></direction-type><direction-type><wedge type="stop" number="2" niente="yes"/></direction-type><voice>3</voice><staff>2</staff></direction>
<barline location="right"><repeat direction="backward"/></barline>
"""

private func wedgeSourceXML(timewise: Bool) -> String {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    if timewise {
        return "<score-timewise version=\"4.0\">\(header)<measure number=\"a\"><part id=\"P1\">\(wedgeSourceBody)</part></measure></score-timewise>"
    }
    return "<score-partwise version=\"4.0\">\(header)<part id=\"P1\"><measure number=\"a\">\(wedgeSourceBody)</measure></part></score-partwise>"
}

@Test(arguments: Array(0..<8))
func wedgeSourceRetainsAllEndpointsStylesScopesAndSeparateClocks(variant: Int) throws {
    let timewise = variant & 1 != 0
    let utf16 = variant & 2 != 0
    let compressed = variant & 4 != 0
    let document = wedgeSourceXML(timewise: timewise)
    let data = try #require(document.data(using: utf16 ? .utf16 : .utf8))
    let score: MusicXMLScore
    if compressed {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>".utf8)
            .write(to: folder.appending(path: "META-INF/container.xml"))
        try data.write(to: folder.appending(path: "score.xml"))
        let url = folder.appending(path: "source.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: folder, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: folder, compressionMethod: .deflate)
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(fileURL: url)
    } else {
        score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    }
    let q = 3840
    let events = score.wedgeEvents
    try #require(events.count == 5)
    #expect(events.map(\.kind) == [.crescendoStart, .diminuendoStart, .continue, .stop, .stop])
    #expect(events.map(\.tick) == [q, q, q + q / 4, 2*q, 2*q])
    #expect(events.map(\.writtenTick) == [q / 2, q / 2, q + q / 4, 2*q, 2*q])
    #expect(events.allSatisfy { $0.scope == MusicXMLScope(partID: "P1", staff: 2, voice: 3) })
    #expect(events.allSatisfy { $0.voiceToken == "3" && $0.sourceID?.sourceMeasureNumberToken == "a" })
    #expect(events.map(\.sourceElementOrdinal) == [0, 1, 0, 0, 1])
    #expect(Set(events.compactMap(\.endpointID)).count == 5)
    #expect(events[0].appearance == MusicXMLWedgeAppearance(
        placementToken: "above", spreadToken: "0", nienteToken: "yes",
        lineTypeToken: "dashed", dashLengthToken: "4", spaceLengthToken: "2",
        defaultXToken: "15", defaultYToken: "18", relativeXToken: "3",
        relativeYToken: "-2", colorToken: "#112233", sourceElementID: "w1"
    ))
    #expect(events[2].appearance.line.style.sourceAttributes.sourceValue(for: "spread") == "8")
    #expect(events[4].appearance.line.style.sourceAttributes.sourceValue(for: "niente") == "yes")
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.wedgeEvents == events)
    #expect(score.filtering(toPartIDs: []).wedgeEvents.isEmpty)

    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    try #require(expanded.wedgeEvents.count == 10)
    #expect(Set(expanded.wedgeEvents.compactMap(\.endpointID)).count == 10)
    for pass in 0...1 {
        let occurrence = expanded.wedgeEvents.filter { $0.performedOccurrenceIndex == pass }
        try #require(occurrence.count == 5)
        #expect(occurrence.map(\.writtenTick) == events.map { $0.writtenTick + pass * 2*q })
        #expect(occurrence.map(\.tick) == events.map { $0.tick + pass * 2*q })
        #expect(occurrence.map(\.appearance) == events.map(\.appearance))
        #expect(occurrence.map(\.sourceID) == events.map(\.sourceID))
    }
}

@Test
func wedgeSourceRetainsUnsupportedTypeAndLexicalVoiceWithoutInventingMeaning() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
    <direction><direction-type><wedge type="future" number="17"/></direction-type><voice>upper</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="crescendo" number="01"/></direction-type><voice>upper</voice><staff>1</staff></direction>
    <note><rest/><duration>1</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let events = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8)).wedgeEvents
    try #require(events.count == 2)
    #expect(events[0].kind == .unsupported("future"))
    #expect(events[0].numberToken == "17")
    #expect(events[1].numberToken == "01")
    #expect(events[1].normalizedNumberToken == "1")
    #expect(events.allSatisfy { $0.voiceToken == "upper" && $0.scope.voice == nil })
    #expect(events[1].pairKey.voice == "upper")
}

@Test
func directionOffsetDoesNotTrapOnUnrepresentableTicks() {
    let resolver = MusicXMLDirectionOffsetResolver(ticksPerQuarter: 3840)
    #expect(resolver.offsetTicks(rawDivisions: Double.greatestFiniteMagnitude, divisions: 1) == nil)
    #expect(resolver.offsetTicks(rawDivisions: -Double.greatestFiniteMagnitude, divisions: 1) == nil)
    #expect(resolver.offsetTicks(rawDivisions: Double(Int.max), divisions: 1) == nil)
    #expect(resolver.absoluteTick(directionStartTick: Int.max, offsetTicks: 1) == Int.max)
    #expect(resolver.absoluteTick(directionStartTick: 0, offsetTicks: Int.min) == 0)
}

@Test
func overlappingNumberReuseSurvivesActualDirectionOffsetsAndRepeatedVisits() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
    <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <direction><direction-type><wedge type="stop" number="1"/></direction-type><offset sound="yes">12</offset><voice>1</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="continue" number="1" spread="8"/></direction-type><offset sound="yes">4</offset><voice>1</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="crescendo" number="1"/></direction-type><voice>1</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="diminuendo" number="1"/></direction-type><offset sound="yes">4</offset><voice>1</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="stop" number="1"/></direction-type><offset sound="yes">16</offset><voice>1</voice><staff>1</staff></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>16</duration><voice>1</voice><type>whole</type><staff>1</staff></note>
    <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    let q = 3840
    let sourcePairs = MusicXMLWedgePairing(events: source.wedgeEvents)
    #expect(sourcePairs.issues.isEmpty)
    try #require(sourcePairs.spans.count == 2)
    #expect(sourcePairs.spans.map(\.startIndex) == [2, 3])
    #expect(sourcePairs.spans.map(\.stopIndex) == [0, 4])
    #expect(sourcePairs.spans[0].continuationIndices == [1])

    let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let pairing = MusicXMLWedgePairing(events: performed.wedgeEvents)
    #expect(pairing.issues.isEmpty)
    try #require(pairing.spans.count == 4)
    #expect(pairing.spans.map { performed.wedgeEvents[$0.startIndex].tick } == [0, q, 4*q, 5*q])
    #expect(pairing.spans.map { performed.wedgeEvents[$0.stopIndex].tick } == [3*q, 4*q, 7*q, 8*q])
    #expect(pairing.spans.map { $0.continuationIndices.count } == [1, 0, 1, 0])
}

@Test
func dalSegnoDoesNotPairAnAbandonedStartWithAnUnrelatedRevisitedStop() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">
    <measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
    <direction><direction-type><wedge type="crescendo" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
    <measure number="2"><direction><direction-type><segno/></direction-type><sound segno="S1"/></direction>
    <direction><direction-type><wedge type="stop" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
    <measure number="3"><direction><direction-type><wedge type="diminuendo" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <direction><direction-type><words>D.S.</words></direction-type><sound dalsegno="S1"/></direction></measure>
    <measure number="4"><direction><direction-type><wedge type="stop" number="1"/></direction-type><staff>1</staff></direction>
    <note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
    </part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    #expect(MusicXMLWedgePairing(events: source.wedgeEvents).spans.count == 2)
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.approximationReason == nil)
    let score = expansion.score
    #expect(score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "E", "D", "E", "F"])
    try #require(score.wedgeEvents.count == 6)
    let pairing = MusicXMLWedgePairing(events: score.wedgeEvents)
    try #require(pairing.spans.count == 2)
    let q = 3840
    #expect(pairing.spans.map { score.wedgeEvents[$0.startIndex].tick } == [0, 4*q])
    #expect(pairing.spans.map { score.wedgeEvents[$0.stopIndex].tick } == [q, 5*q])
    #expect(pairing.issues.map(\.reason.rawValue).sorted() == [
        "wedge-start-without-stop", "wedge-stop-without-start"
    ])
    #expect(pairing.issues.map { score.wedgeEvents[$0.index].performedOccurrenceIndex }.sorted() == [2, 3])
}

private func traversalScore(_ measures: [String]) throws -> MusicXMLScore {
    let body = measures.enumerated().map { index, music in
        let attributes = index == 0 ? "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>" : ""
        return "<measure number=\"\(index + 1)\">\(attributes)\(music)</measure>"
    }.joined()
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">\(body)</part></score-partwise>
    """
    return try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
}

private let traversalNote = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
private let traversalRepeatStart = "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
private func traversalRepeatStop(times: Int = 2) -> String {
    "<barline location=\"right\"><repeat direction=\"backward\" times=\"\(times)\"/></barline>"
}
private func traversalWedge(_ kind: String) -> String {
    "<direction><direction-type><wedge type=\"\(kind)\" number=\"1\"/></direction-type><staff>1</staff></direction>"
}

@Test(arguments: [2, 3], [2, 3])
func nestedRepeatsPreserveEachHairpinVisit(outer: Int, inner: Int) throws {
    let score = try traversalScore([
        traversalRepeatStart + traversalNote,
        traversalRepeatStart + traversalWedge("crescendo") + traversalNote,
        traversalNote + traversalWedge("stop") + traversalRepeatStop(times: inner),
        traversalNote + traversalRepeatStop(times: outer)
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(result.approximationReason == nil)
    let events = result.score.wedgeEvents
    let pairing = MusicXMLWedgePairing(events: events)
    #expect(pairing.issues.isEmpty)
    try #require(pairing.spans.count == outer * inner)
    let q = 3840
    let starts = (0..<outer).flatMap { outerPass in
        (0..<inner).map { (outerPass * (2 * inner + 2) + 1 + 2 * $0) * q }
    }
    #expect(pairing.spans.map { events[$0.startIndex].tick } == starts)
    #expect(pairing.spans.map { events[$0.stopIndex].tick } == starts.map { $0 + 2*q })
    #expect(Set(events.compactMap(\.performedSpanGroup)).count == outer * inner)
    #expect(Set(events.compactMap(\.endpointID)).count == 2 * outer * inner)
    #expect(pairing.spans.allSatisfy {
        events[$0.startIndex].sourceID?.sourceMeasureNumberToken == "2"
            && events[$0.stopIndex].sourceID?.sourceMeasureNumberToken == "3"
    })
}

@Test
func alternateEndingDoesNotReconnectAnUnvisitedStop() throws {
    let score = try traversalScore([
        traversalRepeatStart + traversalWedge("crescendo") + traversalNote,
        "<barline location=\"left\"><ending number=\"1\" type=\"start\"/></barline>"
            + traversalNote + traversalWedge("stop")
            + "<barline location=\"right\"><ending number=\"1\" type=\"stop\"/><repeat direction=\"backward\"/></barline>",
        "<barline location=\"left\"><ending number=\"2\" type=\"start\"/></barline>"
            + traversalWedge("diminuendo") + traversalNote + traversalWedge("stop")
            + "<barline location=\"right\"><ending number=\"2\" type=\"stop\"/></barline>"
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(result.approximationReason == nil)
    let events = result.score.wedgeEvents
    let pairing = MusicXMLWedgePairing(events: events)
    #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "1", "3"])
    try #require(pairing.spans.count == 2)
    #expect(pairing.spans.map { events[$0.startIndex].sourceID?.sourceMeasureNumberToken } == ["1", "3"])
    #expect(pairing.spans.map { events[$0.stopIndex].sourceID?.sourceMeasureNumberToken } == ["2", "3"])
    #expect(pairing.issues.count == 1)
    #expect(pairing.issues.first?.reason == .missingStop)
    #expect(pairing.issues.first.map { events[$0.index].performedOccurrenceIndex } == 2)
}

@Test
func repeatExpansionThenDaCapoKeepsSeparatePerformedAssociations() throws {
    let score = try traversalScore([
        traversalRepeatStart + traversalWedge("crescendo") + traversalNote,
        traversalNote + traversalWedge("stop") + traversalRepeatStop(),
        traversalNote + "<direction><direction-type><words>D.C.</words></direction-type><sound dacapo=\"yes\"/></direction>"
    ])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(result.approximationReason == nil)
    let events = result.score.wedgeEvents
    let pairing = MusicXMLWedgePairing(events: events)
    #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "1", "2", "3", "1", "2", "1", "2", "3"])
    #expect(pairing.issues.isEmpty)
    try #require(pairing.spans.count == 4)
    let q = 3840
    #expect(pairing.spans.map { events[$0.startIndex].tick } == [0, 2*q, 5*q, 7*q])
    #expect(pairing.spans.map { events[$0.stopIndex].tick } == [2*q, 4*q, 7*q, 9*q])
    #expect(Set(events.compactMap(\.performedSpanGroup)).count == 4)
}

@Test
func forwardCodaJumpKeepsSameSourceAssociationButOmitsUnvisitedContinuation() throws {
    let score = try traversalScore([
        traversalWedge("crescendo") + traversalNote,
        traversalNote + "<direction><direction-type><words>To Coda</words></direction-type><sound tocoda=\"C1\" time-only=\"1\"/></direction>",
        traversalWedge("continue") + traversalNote,
        "<direction><direction-type><coda/></direction-type><sound coda=\"C1\"/></direction>" + traversalNote + traversalWedge("stop")
    ])
    #expect(MusicXMLWedgePairing(events: score.wedgeEvents).spans.first?.continuationIndices.count == 1)
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(result.approximationReason == nil)
    let events = result.score.wedgeEvents
    let pairing = MusicXMLWedgePairing(events: events)
    #expect(result.score.measures.map(\.sourceMeasureNumberToken) == ["1", "2", "4"])
    #expect(pairing.issues.isEmpty)
    try #require(pairing.spans.count == 1)
    #expect(pairing.spans[0].continuationIndices.isEmpty)
    #expect(events[pairing.spans[0].stopIndex].tick == 3 * 3840)
}

@Test
func extremeDirectionOffsetAndRepeatUseTheSameSaturatingMusicalCoordinate() throws {
    // This value is still representable as ticks, but adding a repeated
    // measure's start would exceed Int.max.
    let q = 3840
    let target = Double(Int.max).nextDown.nextDown
    let offset = target / Double(q)
    let source = try traversalScore([
        traversalRepeatStart + traversalWedge("crescendo") + traversalNote
            + "<direction><direction-type><wedge type=\"stop\" number=\"1\"/></direction-type>"
            + "<direction-type><words>test</words></direction-type><offset sound=\"yes\">\(offset)</offset><staff>1</staff></direction>"
            + traversalRepeatStop()
    ])
    #expect(source.wedgeEvents.last?.tick == Int.max)
    #expect(source.wordsEvents.last?.tick == Int.max)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    #expect(expanded.wedgeEvents.count == 4)
    #expect(expanded.wedgeEvents.filter { $0.kind == .stop }.map(\.tick) == [Int.max, Int.max])
    #expect(expanded.wedgeEvents.filter { $0.kind == .stop }.map(\.writtenTick) == [Int.max, Int.max])
    #expect(MusicXMLWedgePairing(events: expanded.wedgeEvents).spans.count == 2)
}

@Test(arguments: [2, 3], [2, 3])
func hairpinEnclosingInnerRepeatSurvivesInteriorBackwardVisits(outer: Int, inner: Int) throws {
    let source = try traversalScore([
        traversalRepeatStart + traversalWedge("crescendo") + traversalNote,
        traversalRepeatStart + traversalWedge("continue") + traversalNote,
        traversalNote + traversalRepeatStop(times: inner),
        traversalNote + traversalWedge("stop") + traversalRepeatStop(times: outer)
    ])
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.approximationReason == nil)
    let events = expansion.score.wedgeEvents
    let pairing = MusicXMLWedgePairing(events: events)
    #expect(pairing.issues.isEmpty)
    try #require(pairing.spans.count == outer)
    let q = 3840
    let duration = (2 * inner + 2) * q
    #expect(pairing.spans.map { events[$0.startIndex].tick } == (0..<outer).map { $0 * duration })
    #expect(pairing.spans.map { events[$0.stopIndex].tick } == (1...outer).map { $0 * duration })
    #expect(pairing.spans.map { $0.continuationIndices.count } == Array(repeating: inner, count: outer))
    #expect(Set(events.compactMap(\.performedSpanGroup)).count == outer)
    for (pass, span) in pairing.spans.enumerated() {
        #expect(span.continuationIndices.map { events[$0].tick }
                == (0..<inner).map { pass * duration + (1 + 2 * $0) * q })
    }
}

@Test(arguments: ["CRESCENDO", "STOP", "Continue", "", "future"])
func unsupportedWedgeTypesRetainTheSourceTokenWithoutInventingEndpoints(_ token: String) throws {
    let score = try traversalScore([
        traversalWedge(token) + traversalNote
    ])
    let event = try #require(score.wedgeEvents.first)
    #expect(event.kind == .unsupported(token))
    #expect(MusicXMLWedgePairing(events: score.wedgeEvents).issues.map(\.reason) == [.unsupportedType])
}

@Test
func malformedAppearanceAttributesRemainSourceFactsDuringFilteringAndExpansion() throws {
    let score = try traversalScore([
        traversalRepeatStart
            + "<direction placement=\"sideways\"><direction-type><wedge type=\"crescendo\" number=\"1\" niente=\"maybe\" line-type=\"broken\" dash-length=\"-4\" space-length=\"0x1p2\" default-x=\"1e300\" default-y=\"NaN\" relative-x=\"-3.2.1\" relative-y=\"INF\" color=\"#GGGGGG\" id=\"raw-start\"/></direction-type><staff>1</staff></direction>"
            + traversalNote
            + "<direction><direction-type><wedge type=\"stop\" number=\"1\" spread=\"-1\"/></direction-type><staff>1</staff></direction>"
            + traversalRepeatStop()
    ])
    let appearance = try #require(score.wedgeEvents.first?.appearance)
    #expect(appearance == .init(placementToken: "sideways", nienteToken: "maybe", lineTypeToken: "broken",
        dashLengthToken: "-4", spaceLengthToken: "0x1p2", defaultXToken: "1e300", defaultYToken: "NaN",
        relativeXToken: "-3.2.1", relativeYToken: "INF", colorToken: "#GGGGGG", sourceElementID: "raw-start"))
    let filtered = score.filtering(toPartIDs: ["P1"])
    #expect(filtered.wedgeEvents == score.wedgeEvents)
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: filtered)
    #expect(expanded.wedgeEvents.map(\.appearance) == score.wedgeEvents.map(\.appearance) + score.wedgeEvents.map(\.appearance))
    #expect(MusicXMLWedgePairing(events: expanded.wedgeEvents).spans.count == 2)
}

@Test
func mixedDamagedCrossStaffNumberReusePreservesEachSourceSpanAfterRepeat() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1">
    <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <direction><direction-type><wedge type="crescendo" number="1"/></direction-type><voice>1</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="stop" number="1"/></direction-type><offset sound="yes">8</offset><voice>1</voice><staff>2</staff></direction>
    <direction><direction-type><wedge type="diminuendo" number="1"/></direction-type><offset sound="yes">4</offset><voice>1</voice><staff>2</staff></direction>
    <direction><direction-type><wedge type="stop" number="1"/></direction-type><offset sound="yes">12</offset><voice>1</voice><staff>1</staff></direction>
    <direction><direction-type><wedge type="crescendo" number="1"/></direction-type><offset sound="yes">16</offset><voice>1</voice><staff>1</staff></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>16</duration><voice>1</voice><type>whole</type><staff>1</staff></note>
    <barline location="right"><repeat direction="backward"/></barline>
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    let association = MusicXMLWedgePairing(events: source.wedgeEvents)
    #expect(association.spans.map(\.startIndex) == [0, 2])
    #expect(association.spans.map(\.stopIndex) == [1, 3])
    #expect(association.issues.map(\.index) == [4])
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let performed = MusicXMLWedgePairing(events: expanded.wedgeEvents)
    let q = 3840
    #expect(performed.spans.map { expanded.wedgeEvents[$0.startIndex].tick } == [0, q, 4*q, 5*q])
    #expect(performed.spans.map { expanded.wedgeEvents[$0.stopIndex].tick } == [2*q, 3*q, 6*q, 7*q])
    #expect(performed.issues.map(\.index) == [4, 9])
    #expect(performed.issues.allSatisfy { $0.reason == .missingStop })
}

@Test
func absentAndWhitespaceWedgeTypeRemainDistinguishable() throws {
    let source = try traversalScore([
        "<direction><direction-type><wedge/></direction-type></direction>"
            + traversalWedge(" crescendo ") + traversalNote + traversalWedge(" stop ")
    ])
    #expect(source.wedgeEvents.map(\.kind) == [.unsupported(nil), .crescendoStart, .stop])
    #expect(MusicXMLWedgePairing(events: source.wedgeEvents).spans.count == 1)
}
