import Testing
@testable import MusicCore

private func endpoint(_ family: ScoreDirectionLineEndpoint.Family, _ type: String,
                      measure: Int, ordinal: Int, tick: Int, number: String? = nil,
                      staff: Int = 1, part: String = "P1", visit: Int = 0) -> ScoreDirectionLineEndpoint {
    .init(occurrenceID: .init(sourceID: .init(partID: part,
        sourceMeasureIndex: measure, sourceMeasureNumberToken: String(measure+1),
        sourceOrdinal: ordinal), occurrenceIndex: visit),
        elementOrdinal: 0, family: family, tick: tick, measureStartTick: measure*100,
        scope: .init(partID: part, staff: staff, voice: nil), displayStaff: staff,
        placementToken: nil, attributes: ["type": type, "number": number ?? "1"])
}

private func visits(_ order: [Int]) -> [ScoreMeasureSpan] {
    order.enumerated().map { visit, measure in
        .init(partID: "P1", measureNumber: measure+1, sourceMeasureIndex: measure,
              sourceMeasureNumberToken: String(measure+1), occurrenceIndex: visit,
              startTick: visit*100, endTick: (visit+1)*100)
    }
}

private func materialize(_ source: [ScoreDirectionLineEndpoint],
                         in measures: [ScoreMeasureSpan]) -> [ScoreDirectionLineEndpoint] {
    measures.flatMap { measure in
        source.filter {
            $0.scope.partID == measure.partID && $0.occurrenceID.sourceID.sourceMeasureIndex == measure.sourceMeasureIndex
        }.map { e in
            .init(occurrenceID: .init(sourceID: e.occurrenceID.sourceID, occurrenceIndex: measure.occurrenceIndex),
                elementOrdinal: e.elementOrdinal, family: e.family,
                tick: measure.startTick + e.tick - e.measureStartTick,
                measureStartTick: measure.startTick, scope: e.scope, voiceToken: e.voiceToken,
                displayStaff: e.displayStaff, placementToken: e.placementToken, attributes: e.attributes)
        }
    }
}

@Test
func directionLinesFollowActualVisitsWithoutCrossingAbandonedStarts() {
    let source: [ScoreDirectionLineEndpoint] = [
        endpoint(.bracket, "start", measure: 0, ordinal: 0, tick: 0),
        endpoint(.bracket, "continue", measure: 1, ordinal: 1, tick: 120),
        endpoint(.bracket, "stop", measure: 3, ordinal: 2, tick: 340),
        endpoint(.dashes, "start", measure: 1, ordinal: 0, tick: 100),
        endpoint(.dashes, "stop", measure: 3, ordinal: 3, tick: 350)
    ]
    let measures = visits([0, 1, 2, 1, 2, 3])
    let pairing = ScoreDirectionLinePairing(source: source,
        performed: materialize(source, in: measures), measures: measures)
    #expect(pairing.sourceSpans.count == 2)
    #expect(pairing.unresolvedSourceEndpoints.isEmpty)
    #expect(pairing.performedSpans.count == 2)
    let bracket = pairing.performedSpans.first { $0.endpoints.first?.family == .bracket }
    let dashes = pairing.performedSpans.first { $0.endpoints.first?.family == .dashes }
    #expect(bracket?.endpoints.map(\.tick) == [0, 120, 320, 540])
    #expect(dashes?.endpoints.map(\.tick) == [300, 550])
}

@Test
func directionLineNumberReuseFollowsDocumentOrderAndKeepsFamiliesSeparate() {
    // Stop precedes start in the document, but not in musical time.
    let source: [ScoreDirectionLineEndpoint] = [
        endpoint(.octaveShift, "stop", measure: 0, ordinal: 0, tick: 80, number: "01", staff: 1),
        endpoint(.octaveShift, "down", measure: 0, ordinal: 1, tick: 0, staff: 2),
        endpoint(.octaveShift, "up", measure: 0, ordinal: 2, tick: 10, staff: 1),
        endpoint(.octaveShift, "stop", measure: 0, ordinal: 3, tick: 90, staff: 1),
        endpoint(.pedal, "resume", measure: 0, ordinal: 4, tick: 20),
        endpoint(.pedal, "discontinue", measure: 0, ordinal: 5, tick: 70),
        endpoint(.bracket, "start", measure: 0, ordinal: 6, tick: 30, number: "17"),
        endpoint(.bracket, "stop", measure: 0, ordinal: 7, tick: 90, number: "17"),
        endpoint(.dashes, "stop", measure: 0, ordinal: 8, tick: 85)
    ]
    let measures = visits([0, 0])
    let result = ScoreDirectionLinePairing(source: source,
        performed: materialize(source, in: measures), measures: measures)
    #expect(result.sourceSpans.count == 3)
    #expect(result.performedSpans.count == 6)
    #expect(result.unresolvedSourceEndpoints.count == 3)
    let first = result.sourceSpans.first { $0.endpoints.first?.tick == 0 }
    #expect(first?.endpoints.map(\.displayStaff) == [2, 1])
    #expect(first?.endpoints.map(\.tick) == [0, 80])
    for span in result.performedSpans {
        #expect(span.endpoints.first?.occurrenceID.occurrenceIndex == span.endpoints.last?.occurrenceID.occurrenceIndex)
    }
}
