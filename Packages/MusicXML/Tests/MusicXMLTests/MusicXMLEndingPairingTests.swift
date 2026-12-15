@testable import MusicXML
import Testing

private func ending(_ measure: Int, visit: Int = 0, ordinal: Int = 0,
                    part: String = "P1", tick: Int, type: String, number: String,
                    printed: Bool = true, text: String = "") -> MusicXMLEndingEndpoint {
    .init(measureOccurrenceID: .init(sourceMeasureID: .init(partID: part, sourceMeasureIndex: measure),
                                     occurrenceIndex: visit),
          barlineOrdinal: ordinal, elementOrdinal: 0, tick: tick,
          content: .init(element: .init(name: "ending",
            attributes: ["type": type, "number": number, "print-object": printed ? "yes" : "no"], text: text)))
}

private func visit(_ measure: Int, _ occurrence: Int, start: Int, part: String = "P1") -> MusicXMLMeasure {
    .init(partID: part, measureNumber: measure + 1, sourceMeasureIndex: measure,
          sourceMeasureNumberToken: nil, occurrenceIndex: occurrence, startTick: start, endTick: start + 10)
}

@Test
func endingAssociationsFollowWrittenNumberAndActualMeasureVisits() {
    let a = ending(1, tick: 10, type: "start", number: "1, 2", text: "Prima")
    let b = ending(2, tick: 30, type: "stop", number: "2,1")
    let c = ending(3, tick: 30, type: "start", number: " ", printed: false)
    let d = ending(3, ordinal: 1, tick: 40, type: "discontinue", number: "")
    let other = ending(2, part: "P2", tick: 30, type: "stop", number: "1,2")
    let visits = [visit(0, 0, start: 0), visit(1, 0, start: 10), visit(2, 0, start: 20),
                  visit(0, 1, start: 30), visit(1, 1, start: 40), visit(2, 1, start: 50),
                  visit(3, 0, start: 60)]
    let performed = [a, b, ending(1, visit: 1, tick: 40, type: "start", number: "1, 2", text: "Prima"),
                     ending(2, visit: 1, tick: 60, type: "stop", number: "2,1"),
                     ending(3, tick: 60, type: "start", number: " ", printed: false),
                     ending(3, ordinal: 1, tick: 70, type: "discontinue", number: "")]
    let pairing = MusicXMLEndingPairing(source: [d, other, b, c, a], performed: performed, measures: visits)
    #expect(pairing.sourceSpans.count == 2)
    #expect(pairing.unresolvedSourceEndpoints == [other])
    #expect(pairing.performedSpans.map(\.start.tick) == [10, 40, 60])
    #expect(pairing.performedSpans.map(\.end.tick) == [30, 60, 70])
    // ending-number derives from xs:token; an all-XML-whitespace number has the empty label.
    #expect(pairing.performedSpans.map(\.start.content.label) == ["Prima", "Prima", ""])
    #expect(c.content.style.sourceAttributes.sourceValue(for: "number") == " ")
    #expect(pairing.performedSpans.map(\.start.content.isPrinted) == [true, true, false])
    #expect(pairing.performedSpans.map(\.end.role) == [.stop, .stop, .discontinue])
}

@Test
func endingCannotReconnectOverAnAbandonedRepeatBoundary() {
    let a = ending(1, tick: 10, type: "start", number: "1")
    let b = ending(3, tick: 40, type: "stop", number: "1")
    let visits = [visit(0, 0, start: 0), visit(1, 0, start: 10), visit(2, 0, start: 20),
                  visit(0, 1, start: 30), visit(3, 0, start: 40)]
    let pairing = MusicXMLEndingPairing(source: [a, b], performed: [a,
        ending(3, tick: 50, type: "stop", number: "1")], measures: visits)
    #expect(pairing.sourceSpans.count == 1)
    #expect(pairing.performedSpans.isEmpty)
}

@Test
func endingNumberKeepsUnknownAndArbitraryLengthValuesWithoutFalseMatches() {
    let unknown = ending(0, tick: 0, type: "start", number: " ")
    let large = ending(0, tick: 0, type: "start", number: "9999999999999999999999999999999999,1")
    let invalid = ending(0, tick: 0, type: "start", number: "01")
    let trailing = ending(0, tick: 0, type: "start", number: "1,")
    #expect(unknown.numbers == [])
    #expect(large.numbers == ["1", "9999999999999999999999999999999999"])
    #expect(invalid.numbers == nil)
    #expect(trailing.numbers == nil)
}
