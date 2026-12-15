import MusicCore
import Foundation
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test(arguments: [
    "NotationFidelityPiano.musicxml",
    "ExpressivePianoSemantics.musicxml",
    "NotationFidelity/ReferenceScores/extreme.musicxml",
    "NotationFidelity/ReferenceScores/direction-semantics.musicxml",
])
func indexedFirstContentSourceMatchesWrittenOrder(_ name: String) throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: testFixtureURL(name))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let input = GrandStaffNotationLayoutService.Input(projection: projection,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure))
    // Independently reconstruct the complete set of original written declarations.
    var declarations = projection.performedOccurrences.compactMap { occurrence in
        occurrence.sourceLocation.map { (occurrence.writtenOnTick, $0) }
    }
    for mark in projection.marks {
        switch mark.kind {
        case .repeatForward, .repeatBackward, .endingStart, .endingStop, .endingDiscontinue: continue
        default: break
        }
        if let point = mark.writtenPoint, case .barline = point.owner { continue }
        if let source = mark.sourceLocation { declarations.append((mark.tick, source)) }
    }
    declarations += projection.wedgeEndpoints.compactMap { wedge in
        wedge.sourceLocation.map { (wedge.source.tick, $0) }
    }
    declarations += projection.directionLinePairing.performedSpans.flatMap(\.endpoints).compactMap { endpoint in
        endpoint.sourceLocation.map { (endpoint.tick, $0) }
    }
    let queries = Set(declarations.map { GrandStaffHorizontalSpacingService.Position(tick: $0.0, source: $0.1) })
    #expect(!queries.isEmpty)
    for query in queries {
        let source = try #require(query.source)
        let expected = declarations.filter { $0.0 == query.tick && $0.1.measure == source.measure }
            .map(\.1).min { $1.isAfter($0) }
        #expect(input.firstContentSource(atTick: query.tick, in: source.measure) == expected)
    }
    for measure in input.notationMeasures {
        for tick in [measure.startTick, measure.endTick] {
            let expected = declarations.filter { $0.0 == tick && $0.1.measure == measure.occurrenceID }
                .map(\.1).min { $1.isAfter($0) }
            #expect(input.firstContentSource(atTick: tick, in: measure.occurrenceID) == expected)
        }
    }
}
