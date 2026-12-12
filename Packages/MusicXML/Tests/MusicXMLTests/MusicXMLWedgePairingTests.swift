import Foundation
@testable import MusicXML
import Testing

private func endpoint(
    _ kind: MusicXMLWedgeKind, _ tick: Int, number: String? = nil,
    staff: Int? = 1, voice: Int? = nil, part: String = "P1",
    writtenTick: Int? = nil, occurrence: Int = 0, ordinal: Int = 0
) -> MusicXMLWedgeEvent {
    .init(
        sourceID: .init(partID: part, sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", sourceOrdinal: ordinal),
        performedOccurrenceIndex: occurrence, tick: tick, writtenTick: writtenTick,
        kind: kind, numberToken: number,
        scope: .init(partID: part, staff: staff, voice: voice)
    )
}

@Test func wedgePairingSeparatesNumberPartStaffAndVoice() {
    let events = [
        endpoint(.crescendoStart, 0, voice: 1),
        endpoint(.diminuendoStart, 0, voice: 2),
        endpoint(.crescendoStart, 0, staff: 2, voice: 1),
        endpoint(.crescendoStart, 0, number: "2", voice: 1),
        endpoint(.crescendoStart, 0, voice: 1, part: "P2"),
        endpoint(.continue, 50, voice: 2),
        endpoint(.stop, 100, voice: 1, part: "P2"),
        endpoint(.stop, 100, staff: 2, voice: 1),
        endpoint(.stop, 100, number: "2", voice: 1),
        endpoint(.stop, 100, voice: 2),
        endpoint(.stop, 100, voice: 1)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.issues.isEmpty)
    #expect(result.spans.count == 5)
    #expect(result.spans.map(\.startIndex).sorted() == Array(0..<5))
    #expect(result.spans.first(where: { $0.startIndex == 1 })?.continuationIndices == [5])
    for span in result.spans {
        #expect(events[span.startIndex].pairKey == events[span.stopIndex].pairKey)
    }
}

@Test func wedgePairingAllowsUnambiguousCrossStaffContinuation() {
    let events = [
        endpoint(.crescendoStart, 0, staff: 1, voice: 1),
        endpoint(.continue, 40, staff: 2, voice: 1),
        endpoint(.stop, 80, staff: 2, voice: 1)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.issues.isEmpty)
    #expect(result.spans.count == 1)
    #expect(result.spans.first?.continuationIndices == [1])
}

@Test func wedgePairingDiagnosesAmbiguityAndMalformedEndpointsWithoutInventingSpans() {
    let events = [
        endpoint(.crescendoStart, 0, staff: 1, voice: 1),
        endpoint(.crescendoStart, 0, staff: 2, voice: 2),
        endpoint(.stop, 100, staff: nil),
        endpoint(.continue, 110, number: "2"),
        endpoint(.unsupported("future"), 120),
        endpoint(.crescendoStart, 130, number: "17"),
        endpoint(.stop, 140, number: "3")
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.spans.isEmpty)
    #expect(Set(result.issues.map(\.reason.rawValue)) == [
        "wedge-ambiguous-endpoint", "wedge-continue-without-start",
        "wedge-unsupported-type", "wedge-invalid-number",
        "wedge-stop-without-start", "wedge-start-without-stop"
    ])
}

@Test func wedgePairingUsesWrittenTicksAndNumericDocumentOrderAtRepeatBoundary() {
    let events = [
        endpoint(.crescendoStart, 50, writtenTick: 0, ordinal: 0),
        endpoint(.stop, 100, ordinal: 10),
        endpoint(.diminuendoStart, 100, occurrence: 1, ordinal: 2),
        endpoint(.stop, 200, occurrence: 1, ordinal: 10)
    ]
    let result = MusicXMLWedgePairing(events: Array(events.reversed()))
    #expect(result.issues.isEmpty)
    #expect(result.spans.map(\.startIndex) == [3, 1])
    #expect(result.spans.map(\.stopIndex) == [2, 0])
}

@Test(arguments: [false, true], [false, true])
func wedgeNumberReuseFollowsDocumentAssociationNotOverlappingMusicalOrder(
    reverseFirst: Bool, reverseSecond: Bool
) throws {
    let first: [MusicXMLWedgeKind] = reverseFirst ? [.stop, .crescendoStart] : [.crescendoStart, .stop]
    let second: [MusicXMLWedgeKind] = reverseSecond ? [.stop, .diminuendoStart] : [.diminuendoStart, .stop]
    let ticks = (reverseFirst ? [300, 0] : [0, 300]) + (reverseSecond ? [400, 100] : [100, 400])
    let events = (first + second).enumerated().map { ordinal, kind in
        endpoint(kind, ticks[ordinal], voice: 1, ordinal: ordinal)
    }
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.issues.isEmpty)
    try #require(result.spans.count == 2)
    #expect(result.spans.map { events[$0.startIndex].writtenTick } == [0, 100])
    #expect(result.spans.map { events[$0.stopIndex].writtenTick } == [300, 400])
}

@Test(arguments: [false, true])
func wedgeDocumentNumberReuseTakesPrecedenceOverCoincidentalStaffMatch(reverseFirst: Bool) throws {
    let first = reverseFirst
        ? [endpoint(.stop, 300, staff: 2, voice: 1, ordinal: 0),
           endpoint(.crescendoStart, 0, staff: 1, voice: 1, ordinal: 1)]
        : [endpoint(.crescendoStart, 0, staff: 1, voice: 1, ordinal: 0),
           endpoint(.stop, 300, staff: 2, voice: 1, ordinal: 1)]
    let events = first + [
        endpoint(.diminuendoStart, 100, staff: 2, voice: 1, ordinal: 2),
        endpoint(.stop, 400, staff: 1, voice: 1, ordinal: 3)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.issues.isEmpty)
    try #require(result.spans.count == 2)
    #expect(result.spans.map { events[$0.startIndex].scope.staff } == [1, 2])
    #expect(result.spans.map { events[$0.stopIndex].scope.staff } == [2, 1])
    #expect(result.spans.map { events[$0.stopIndex].tick } == [300, 400])
}

@Test(arguments: [nil, "1", "01", "+1", " 16 ", "16", "", " ", "0", "-1", "17", "1.0", "x"] as [String?])
func wedgeNumberLevelDistinguishesAbsentDefaultFromInvalidExplicitValue(number: String?) {
    let events = [
        endpoint(.crescendoStart, 0, number: number, ordinal: 0),
        endpoint(.stop, 100, number: number, ordinal: 1)
    ]
    let result = MusicXMLWedgePairing(events: events)
    let valid = number == nil || (number.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        .map { (1...16).contains($0) } ?? false)
    #expect(result.spans.count == (valid ? 1 : 0))
    #expect(result.issues.map(\.reason) == (valid ? [] : [.invalidNumber, .invalidNumber]))
}

@Test
func wedgeOccurrenceAssociationCannotBridgeAnotherSourceOrUnresolvedEndpoints() {
    let scope = MusicXMLScope(partID: "P1", staff: 1, voice: 1)
    let events = [
        MusicXMLWedgeEvent(performedSpanGroup: 0, tick: 0, kind: .crescendoStart, numberToken: nil, scope: scope),
        MusicXMLWedgeEvent(performedSpanGroup: 1, tick: 100, kind: .stop, numberToken: nil, scope: scope),
        MusicXMLWedgeEvent(tick: 200, kind: .stop, numberToken: nil, scope: scope),
        MusicXMLWedgeEvent(performedSpanGroup: 2, tick: 300, kind: .diminuendoStart, numberToken: nil, scope: scope),
        MusicXMLWedgeEvent(performedSpanGroup: 2, tick: 350, kind: .continue, numberToken: nil, scope: scope),
        MusicXMLWedgeEvent(performedSpanGroup: 2, tick: 400, kind: .stop, numberToken: nil, scope: scope)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.spans.count == 1)
    #expect(result.spans.first?.startIndex == 3)
    #expect(result.spans.first?.continuationIndices == [4])
    #expect(result.spans.first?.stopIndex == 5)
    #expect(result.issues.map(\.index) == [0, 1, 2])
}

@Test
func wedgeContinuationCannotBindConflictingExplicitVoicesThroughAnUnscopedStart() {
    let events = [
        endpoint(.crescendoStart, 0, voice: nil, ordinal: 0),
        endpoint(.continue, 50, voice: 1, ordinal: 1),
        endpoint(.stop, 100, voice: 2, ordinal: 2)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.spans.isEmpty)
    #expect(!result.issues.isEmpty)
}

@Test(arguments: [false, true], [false, true])
func isolatedOrphanDoesNotDestroyValidDocumentNumberReuse(
    reverseFirst: Bool, orphanBefore: Bool
) throws {
    let pairs: [(MusicXMLWedgeKind, Int)] = (reverseFirst
        ? [(.stop, 300), (.crescendoStart, 0)]
        : [(.crescendoStart, 0), (.stop, 300)])
        + [(.diminuendoStart, 100), (.stop, 400)]
    let document = orphanBefore ? [(.stop, 0)] + pairs.map { ($0.0, $0.1 + 10) }
        : pairs + [(.crescendoStart, 500)]
    let events = document.enumerated().map { index, value in
        endpoint(value.0, value.1, voice: 1, ordinal: index)
    }
    let result = MusicXMLWedgePairing(events: events)
    try #require(result.spans.count == 2)
    let shift = orphanBefore ? 10 : 0
    #expect(result.spans.map { events[$0.startIndex].writtenTick } == [shift, 100 + shift])
    #expect(result.spans.map { events[$0.stopIndex].writtenTick } == [300 + shift, 400 + shift])
    #expect(result.issues.map(\.index) == [orphanBefore ? 0 : 4])
}

@Test
func malformedContinuationDoesNotDiscardDistinctCompleteSpans() throws {
    let events = [
        endpoint(.crescendoStart, 0, voice: 1, ordinal: 0),
        endpoint(.stop, 300, voice: 1, ordinal: 1),
        endpoint(.diminuendoStart, 100, voice: 1, ordinal: 2),
        endpoint(.stop, 400, voice: 1, ordinal: 3),
        endpoint(.continue, 500, voice: 1, ordinal: 4)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.spans.map(\.startIndex) == [0, 2])
    #expect(result.spans.map(\.stopIndex) == [1, 3])
    #expect(result.issues.map(\.index) == [4])
    #expect(result.issues.map(\.reason) == [.orphanContinuation])
}

@Test
func malformedOverlappingNumberReuseDoesNotInventOneOfTwoEquallyPossibleAssociations() {
    let events = [
        endpoint(.crescendoStart, 0, voice: 1, ordinal: 0),
        endpoint(.stop, 300, voice: 1, ordinal: 1),
        endpoint(.diminuendoStart, 100, voice: 1, ordinal: 2)
    ]
    let result = MusicXMLWedgePairing(events: events)
    #expect(result.spans.isEmpty)
    #expect(Set(result.issues.map(\.index)) == [0, 1, 2])
    #expect(result.issues.allSatisfy { $0.reason == .ambiguousEndpoint })
}

@Test(arguments: [false, true])
func isolatedOrphanDoesNotReplaceCrossStaffDocumentAssociationWithCoincidentalScope(reverseFirst: Bool) throws {
    let first = reverseFirst
        ? [endpoint(.stop, 300, staff: 2, voice: 1, ordinal: 0),
           endpoint(.crescendoStart, 0, staff: 1, voice: 1, ordinal: 1)]
        : [endpoint(.crescendoStart, 0, staff: 1, voice: 1, ordinal: 0),
           endpoint(.stop, 300, staff: 2, voice: 1, ordinal: 1)]
    let events = first + [
        endpoint(.diminuendoStart, 100, staff: 2, voice: 1, ordinal: 2),
        endpoint(.stop, 400, staff: 1, voice: 1, ordinal: 3),
        endpoint(.crescendoStart, 500, staff: 3, voice: 1, ordinal: 4)
    ]
    let result = MusicXMLWedgePairing(events: events)
    try #require(result.spans.count == 2)
    #expect(result.spans.map { events[$0.startIndex].scope.staff } == [1, 2])
    #expect(result.spans.map { events[$0.stopIndex].scope.staff } == [2, 1])
    #expect(result.issues.map(\.index) == [4])
}
