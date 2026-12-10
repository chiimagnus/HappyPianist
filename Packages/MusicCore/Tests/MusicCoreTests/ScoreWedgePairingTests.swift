import MusicCore
import Testing

private func endpoint(
    _ kind: ScoreWedgeKind, _ tick: Int, number: String? = nil,
    staff: Int? = 1, voice: Int? = nil, part: String = "P1",
    writtenTick: Int? = nil, occurrence: Int = 0, ordinal: Int = 0
) -> ScoreWedgeEvent {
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
    let result = ScoreWedgePairing(events: events)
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
    let result = ScoreWedgePairing(events: events)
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
    let result = ScoreWedgePairing(events: events)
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
    let result = ScoreWedgePairing(events: Array(events.reversed()))
    #expect(result.issues.isEmpty)
    #expect(result.spans.map(\.startIndex) == [3, 1])
    #expect(result.spans.map(\.stopIndex) == [2, 0])
}
