import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func fingeringUppercaseBelowKeepsWrittenPositionThroughPreparation() async throws {
    let marks = try await preparedFingeringMarks(["BELOW"], voice: 1)
    #expect(marks.count == 1)
    #expect(marks.first?.placement == .below)
    #expect(marks.first?.pointInk?.path.isEmpty == false)
}

@Test(arguments: [nil, "", " ", "above", "below", " ABOVE ", " BELOW ", "ABOVE", "BELOW", "sideways", "SIDEWAYS"] as [String?], [1, 2])
func fingeringPlacementUsesOriginalDisplayPolicyAfterTypedMapping(token: String?, voice: Int) async throws {
    let marks = try await preparedFingeringMarks([token], voice: voice)
    let mark = try #require(marks.first)
    let explicitBelow = (["below", " BELOW ", "BELOW"] as [String?]).contains(token)
    let explicitAbove = (["above", " ABOVE ", "ABOVE"] as [String?]).contains(token)
    #expect(marks.count == 1)
    #expect(mark.placement == (explicitBelow || (!explicitAbove && voice == 2) ? .below : .above))
    #expect(mark.pointInk?.path.isEmpty == false)
}

struct FingeringPlacementPairFixture: Sendable {
    let first: String?
    let second: String?
    let grouped: Bool
    static let cases: [Self] = [
        .init(first: "BELOW", second: "BELOW", grouped: true),
        .init(first: "BELOW", second: "below", grouped: false),
        .init(first: " BELOW ", second: "BELOW", grouped: true),
        .init(first: "sideways", second: "SIDEWAYS", grouped: false),
        .init(first: "sideways", second: "sideways", grouped: true),
        .init(first: "", second: " ", grouped: true),
        .init(first: nil, second: nil, grouped: true),
        .init(first: nil, second: "", grouped: true),
    ]
}

@Test(arguments: FingeringPlacementPairFixture.cases, [1, 2])
func fingeringDisplayResolutionDoesNotMergeDistinctDeclaredPlacementGroups(
    pair: FingeringPlacementPairFixture, voice: Int
) async throws {
    let marks = try await preparedFingeringMarks([pair.first, pair.second], voice: voice)
    #expect(marks.map(\.text) == (pair.grouped ? ["1–2"] : ["1", "–2"]))
    #expect(marks.allSatisfy { $0.pointInk?.path.isEmpty == false })
    let belowTokens: [String?] = ["below", "BELOW", " BELOW "]
    let expectedBelow = belowTokens.contains(pair.first) || voice == 2
    #expect(marks.allSatisfy { $0.placement == (expectedBelow ? .below : .above) })
}

private func preparedFingeringMarks(_ placements: [String?], voice: Int) async throws -> [GrandStaffNotationMark] {
    let fingerings = placements.enumerated().map { index, token in
        let placement = token.map { " placement=\"\($0)\"" } ?? ""
        let substitution = index == 0 ? "" : " substitution=\"yes\""
        return "<fingering\(placement)\(substitution)>\(index + 1)</fingering>"
    }.joined()
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>\(voice)</voice><type>quarter</type><staff>1</staff>
    <notations><technical>\(fingerings)</technical></notations></note>
    </measure></part></score-partwise>
    """
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: "fingering.musicxml")
    try Data(xml.utf8).write(to: url)
    let input = try await ScorePreparationService().preparePerformanceSource(
        songID: UUID(), from: url, options: .written)
    let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
    let facts = try input.preparePerformance(handAssignments: hands)
    let prepared = try facts.project(performancePlan: facts.performancePlan)
    #expect(prepared.performancePlan.noteEvents.map(\.midiNote) == [60])
    #expect(prepared.notationProjection.sourceNotes.flatMap(\.fingerings).count == placements.count)
    let layout = GrandStaffNotationLayoutService().prepare(
        input: .init(projection: prepared.notationProjection, measureSpans: prepared.measureSpans)
    )
    return layout.writtenPointMarks.filter { $0.kind == .fingering }
}
