import Foundation
import MusicCore
import PianoPerformance
import ScorePerformance
import MusicXML
@testable import ScorePreparation
import Testing

@Test(arguments: [false, true])
func mappedMeasureRestRhythmKeepsDotsAndTimeModification(timewise: Bool) async throws {
    let modification = ScoreTimeModification(actualNotes: 3, normalNotes: 2,
        normalType: .quarter, normalDotCount: 1)
    let modificationXML = "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>quarter</normal-type><normal-dot/></time-modification>"
    let cases: [RhythmContextCase] = [
        .init(id: "plain-measure-rest", body: "<rest measure=\"yes\"/><duration>12</duration>",
            durationToken: "12", isMeasureRest: true, expected: nil, resolved: nil),
        .init(id: "dotted-measure-rest", body: "<rest measure=\"yes\"/><duration>9</duration><dot/>",
            durationToken: "9", isMeasureRest: true, dots: 1,
            expected: .init(noteType: nil, dotCount: 1, omittedTypeDuration: .init(units: 9, unitsPerQuarter: 3)), resolved: .half),
        .init(id: "modified-measure-rest", body: "<rest measure=\"yes\"/><duration>2</duration>" + modificationXML,
            durationToken: "2", isMeasureRest: true, modification: modification,
            expected: .init(noteType: nil, timeModification: modification, omittedTypeDuration: .init(units: 2, unitsPerQuarter: 3)), resolved: .quarter),
        .init(id: "dotted-modified-measure-rest", body: "<rest measure=\"yes\"/><duration>3</duration><dot/>" + modificationXML,
            durationToken: "3", isMeasureRest: true, dots: 1, modification: modification,
            expected: .init(noteType: nil, dotCount: 1, timeModification: modification, omittedTypeDuration: .init(units: 3, unitsPerQuarter: 3)), resolved: .quarter),
        .init(id: "explicit-type-measure-rest", body: "<rest measure=\"yes\"/><duration>6</duration><type>half</type><dot/>" + modificationXML,
            durationToken: "6", isMeasureRest: true, type: .half, dots: 1, modification: modification,
            expected: .init(noteType: .half, dotCount: 1, timeModification: modification), resolved: .half),
        .init(id: "ordinary-dotted-rest", body: "<rest/><duration>9</duration><dot/>",
            durationToken: "9", dots: 1,
            expected: .init(noteType: nil, dotCount: 1, omittedTypeDuration: .init(units: 9, unitsPerQuarter: 3)), resolved: .half),
        .init(id: "ordinary-omitted-note", body: RhythmContextCase.pitch + "<duration>3</duration>",
            durationToken: "3", isRest: false,
            expected: .init(noteType: nil, omittedTypeDuration: .init(units: 3, unitsPerQuarter: 3)), resolved: .quarter)
    ]
    for fixture in cases { try await assertPreparedRhythmContext(fixture, timewise: timewise) }
}

@Test(arguments: [false, true])
func mappedGraceRhythmNeverInfersTypeFromItsRawDuration(timewise: Bool) async throws {
    let gracePitch = "<grace/>" + RhythmContextCase.pitch
    let cases: [RhythmContextCase] = [
        .init(id: "grace-omitted-type-no-duration", body: gracePitch, isRest: false, isGrace: true,
            expected: .init(noteType: nil), resolved: nil, rejectsMissingType: true),
        .init(id: "grace-omitted-type-quarter-duration", body: gracePitch + "<duration>3</duration>",
            durationToken: "3", isRest: false, isGrace: true,
            expected: .init(noteType: nil), resolved: nil, rejectsMissingType: true),
        .init(id: "grace-omitted-type-whole-duration", body: gracePitch + "<duration>12</duration>",
            durationToken: "12", isRest: false, isGrace: true,
            expected: .init(noteType: nil), resolved: nil, rejectsMissingType: true),
        .init(id: "grace-omitted-type-invalid-duration", body: gracePitch + "<duration>future</duration>",
            durationToken: "future", isRest: false, isGrace: true,
            expected: .init(noteType: nil), resolved: nil, rejectsMissingType: true),
        .init(id: "grace-explicit-type-no-duration", body: gracePitch + "<type>eighth</type>",
            isRest: false, isGrace: true, type: .eighth,
            expected: .init(noteType: .eighth), resolved: .eighth),
        .init(id: "grace-explicit-type-with-duration", body: gracePitch + "<duration>3</duration><type>eighth</type>",
            durationToken: "3", isRest: false, isGrace: true, type: .eighth,
            expected: .init(noteType: .eighth), resolved: .eighth),
        .init(id: "ordinary-duration-inference-control", body: RhythmContextCase.pitch + "<duration>3</duration>",
            durationToken: "3", isRest: false,
            expected: .init(noteType: nil, omittedTypeDuration: .init(units: 3, unitsPerQuarter: 3)), resolved: .quarter),
        .init(id: "ordinary-explicit-type-control", body: RhythmContextCase.pitch + "<duration>3</duration><type>quarter</type>",
            durationToken: "3", isRest: false, type: .quarter,
            expected: .init(noteType: .quarter), resolved: .quarter)
    ]
    for fixture in cases { try await assertPreparedRhythmContext(fixture, timewise: timewise) }
}

private struct RhythmContextCase {
    static let pitch = "<pitch><step>C</step><octave>4</octave></pitch>"
    let id: String
    let body: String
    var durationToken: String? = nil
    var isRest = true
    var isMeasureRest = false
    var isGrace = false
    var type: ScoreNoteType? = nil
    var dots = 0
    var modification: ScoreTimeModification? = nil
    let expected: ScoreWrittenRhythm?
    let resolved: ScoreNoteType?
    var rejectsMissingType = false
}

private func assertPreparedRhythmContext(_ fixture: RhythmContextCase, timewise: Bool) async throws {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let anchor = "<note><pitch><step>G</step><octave>4</octave></pitch><duration>3</duration><type>quarter</type><voice>1</voice><staff>1</staff></note>"
    let first = "<attributes><divisions>3</divisions></attributes>" + anchor
    let second = "<note>" + fixture.body + "<voice>1</voice><staff>1</staff></note>" + anchor
        + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    let xml = timewise
        ? "<score-timewise>" + header + "<measure number=\"1\"><part id=\"P1\">" + first
            + "</part></measure><measure number=\"2\"><part id=\"P1\">" + second + "</part></measure></score-timewise>"
        : "<score-partwise>" + header + "<part id=\"P1\"><measure number=\"1\">" + first
            + "</measure><measure number=\"2\">" + second + "</measure></part></score-partwise>"
    let data = Data(xml.utf8)
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
    #expect(source.notes.count == 3)
    let note = try #require(source.notes.dropFirst().first)
    let nativeRhythm = try #require(note.writtenRhythm)
    let sourceID = try #require(note.sourceID)
    #expect(source.source?.originalData == data)
    #expect(note.isRest == fixture.isRest)
    #expect(note.isMeasureRest == fixture.isMeasureRest)
    #expect(note.isGrace == fixture.isGrace)
    #expect(nativeRhythm.noteType?.rawValue == fixture.type?.rawValue)
    #expect(nativeRhythm.dotCount == fixture.dots)
    #expect(nativeRhythm.duration.units == fixture.durationToken.flatMap(Int.init))
    #expect(nativeRhythm.duration.lexicalValue == fixture.durationToken)
    #expect(nativeRhythm.duration.divisions.unitsPerQuarter == 3)
    #expect(nativeRhythm.timeModification?.actualNotes == fixture.modification?.actualNotes)
    #expect(nativeRhythm.timeModification?.normalNotes == fixture.modification?.normalNotes)
    #expect(nativeRhythm.timeModification?.normalType?.rawValue == fixture.modification?.normalType?.rawValue)
    #expect(nativeRhythm.timeModification?.normalDotCount == fixture.modification?.normalDotCount)

    for order in [MusicXMLScoreOrder.written, .performed] {
        do {
            let input = try await ScorePreparationService().preparePerformanceSource(
                songID: UUID(uuidString: "00000000-0000-0000-0000-000000000043")!,
                parsedScore: source, options: .init(scoreOrder: order))
            let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
            let facts = try input.preparePerformance(handAssignments: hands)
            let prepared = try facts.project(performancePlan: facts.performancePlan)
            #expect(!fixture.rejectsMissingType, Comment(rawValue: fixture.id + " unexpectedly passed preparation"))
            #expect(prepared.scoreContext.sourceScore == source)
            let projectedID = MusicXMLCoreMapping.noteID(sourceID)
            let projected = try #require(prepared.notationProjection.sourceNotes.first { $0.id == projectedID })
            #expect(projected.writtenRhythm == fixture.expected, Comment(rawValue: fixture.id))
            #expect(projected.writtenRhythm?.resolvedNoteType == fixture.resolved, Comment(rawValue: fixture.id))
            let written = prepared.writtenNotationProjection
            #expect(written.sourceNotes.first { $0.id == projectedID }?.writtenRhythm == fixture.expected,
                Comment(rawValue: fixture.id + " written projection"))
        } catch let error as ScorePreparationError {
            if fixture.rejectsMissingType {
                switch error {
                case .invalidWrittenRhythm(.missingType): break
                default: Issue.record("Unexpected preparation error for \(fixture.id): \(error)")
                }
            } else { throw error }
        }
    }
}
