import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func fingeringUppercaseBelowRemainsUnsupportedThroughPreparation() async throws {
    let marks = try await preparedFingeringMarks(["BELOW"], voice: 1)
    #expect(marks.count == 1)
    #expect(marks.first?.placement == .above)
    #expect(marks.first?.pointInk?.path.isEmpty == false)
}

// MusicXML above-below restricts xs:token: collapse XML whitespace, retain case and non-XML whitespace.
@Test(arguments: [nil, "", " ", "above", "below", " above ", " below ", "\t\r\nabove\t\r\n", "\t\r\nbelow\t\r\n",
                  " ABOVE ", " BELOW ", "ABOVE", "BELOW", "\u{00A0}above\u{00A0}", "\u{00A0}below\u{00A0}",
                  "sideways", "SIDEWAYS"] as [String?], [1, 2])
func fingeringPlacementUsesSchemaTokensAfterTypedMapping(token: String?, voice: Int) async throws {
    let marks = try await preparedFingeringMarks([token], voice: voice)
    let mark = try #require(marks.first)
    let explicitBelow = (["below", " below ", "\t\r\nbelow\t\r\n"] as [String?]).contains(token)
    let explicitAbove = (["above", " above ", "\t\r\nabove\t\r\n"] as [String?]).contains(token)
    #expect(marks.count == 1)
    #expect(mark.placement == (explicitBelow || (!explicitAbove && voice == 2) ? .below : .above))
    #expect(mark.pointInk?.path.isEmpty == false)
}

struct FingeringPlacementPairFixture: Sendable {
    let first: String?
    let second: String?
    let grouped: Bool
    let placements: [GrandStaffNotationPlacement?]
    static let cases: [Self] = [
        .init(first: "BELOW", second: "BELOW", grouped: true, placements: [nil]),
        .init(first: "BELOW", second: "below", grouped: false, placements: [nil, .below]),
        .init(first: " BELOW ", second: "BELOW", grouped: true, placements: [nil]),
        .init(first: "sideways", second: "SIDEWAYS", grouped: false, placements: [nil, nil]),
        .init(first: "sideways", second: "sideways", grouped: true, placements: [nil]),
        .init(first: "", second: " ", grouped: true, placements: [nil]),
        .init(first: nil, second: nil, grouped: true, placements: [nil]),
        .init(first: nil, second: "", grouped: false, placements: [nil, nil]),
        .init(first: " below ", second: "below", grouped: true, placements: [.below]),
        .init(first: "\t\r\nabove\t\r\n", second: "above", grouped: true, placements: [.above]),
        .init(first: "\u{00A0}below\u{00A0}", second: "below", grouped: false, placements: [nil, .below]),
    ]
}

@Test(arguments: FingeringPlacementPairFixture.cases, [1, 2])
func fingeringDisplayResolutionDoesNotMergeDistinctDeclaredPlacementGroups(
    pair: FingeringPlacementPairFixture, voice: Int
) async throws {
    let marks = try await preparedFingeringMarks([pair.first, pair.second], voice: voice)
    #expect(marks.map(\.text) == (pair.grouped ? ["1–2"] : ["1", "–2"]))
    #expect(marks.allSatisfy { $0.pointInk?.path.isEmpty == false })
    let expectedPlacements = pair.placements.map { $0 ?? (voice == 2 ? .below : .above) }
    #expect(marks.map(\.placement) == expectedPlacements)
}

private func preparedFingeringMarks(_ placements: [String?], voice: Int) async throws -> [GrandStaffNotationMark] {
    let fingerings = placements.enumerated().map { index, token in
        let placement = token.map {
            let raw = $0.replacingOccurrences(of: "\t", with: "&#x9;")
                .replacingOccurrences(of: "\r", with: "&#xD;").replacingOccurrences(of: "\n", with: "&#xA;")
            return " placement=\"\(raw)\""
        } ?? ""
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
    let native = input.sourceScore.notes.flatMap(\.fingerings)
    #expect(native.map { $0.appearance.style.sourceAttributes.sourceValue(for: "placement") } == placements)
    #expect(Set(native.compactMap(\.sourceID)).count == placements.count)
    #expect(input.sourceScore.source?.originalData == Data(xml.utf8))
    let layout = GrandStaffNotationLayoutService().prepare(
        input: .init(projection: prepared.notationProjection, measureSpans: prepared.measureSpans)
    )
    return layout.writtenPointMarks.filter { $0.kind == .fingering }
}
