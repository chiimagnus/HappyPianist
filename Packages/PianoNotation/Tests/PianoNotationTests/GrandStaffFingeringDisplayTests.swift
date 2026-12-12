import MusicCore
@testable import PianoNotation
import Testing

@Test
func fingeringClustersRespectSourceOrderAndAlternateGroups() {
    func clusters(_ values: [ScoreWrittenFingering]) -> [GrandStaffFingeringDisplay] {
        GrandStaffFingeringDisplay.clusters(values)
    }
    func finger(_ text: String, substitute: Bool = false, alternate: Bool = false,
                placement: ScorePlacement? = nil) -> ScoreWrittenFingering {
        .init(fingering: .init(text: text, substitution: substitute ? .enabled : .unspecified,
            alternate: alternate ? .enabled : .unspecified, provenance: .score),
            appearance: .init(style: .init(placement: placement)))
    }
    #expect(finger("1").fingering.sourceID == nil)
    #expect(clusters([]).isEmpty)
    #expect(clusters([finger("1"), finger("2", substitute: true), finger("3")]).map(\.text) == ["1–2", "3"])
    #expect(clusters([finger("1", substitute: true), finger("2"), finger("3", alternate: true)]).map(\.text) == ["1–2", "(3)"])
    #expect(clusters([finger("1"), finger("2", substitute: true, alternate: true)]).map(\.text) == ["1", "(–2)"])
    #expect(clusters([finger("1", placement: .above), finger("2", substitute: true, placement: .below)]).map(\.text) == ["1", "–2"])
    #expect(clusters([finger("1", alternate: true), finger("2", substitute: true, alternate: true)]).map(\.text) == ["(1–2)"])
}

@Test func fingeringUnknownPlacementPreservesGroupingWithoutReadingArchiveTokens() {
    let note = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let cases: [(ScorePlacement?, ScorePlacement?, [String])] = [
        (.unsupported("sideways"), .unsupported("other"), ["1", "–2"]),
        (.unsupported("sideways"), .unsupported("sideways"), ["1–2"]),
        (.unsupported("sideways"), nil, ["1", "–2"]),
        (nil, nil, ["1–2"]),
        (.above, .below, ["1", "–2"])
    ]
    for hasSourceID in [false, true] {
        let firstID = hasSourceID ? ScoreFingeringSourceID(sourceNoteID: note, sourceOrdinal: 0) : nil
        let secondID = hasSourceID ? ScoreFingeringSourceID(sourceNoteID: note, sourceOrdinal: 1) : nil
        for (first, second, expected) in cases {
            let fingers: [ScoreWrittenFingering] = [
                .init(fingering: .init(sourceID: firstID, text: "1", placementToken: "above", provenance: .score),
                    appearance: .init(style: .init(placement: first))),
                .init(fingering: .init(sourceID: secondID, text: "2", substitution: .enabled,
                    placementToken: "above", provenance: .score),
                    appearance: .init(style: .init(placement: second)))
            ]
            #expect(GrandStaffFingeringDisplay.clusters(fingers).map(\.text) == expected)
        }
        let absent = ScoreWrittenFingering(fingering: .init(sourceID: firstID, text: "1", provenance: .score))
        let empty = ScoreWrittenFingering(fingering: .init(sourceID: secondID, text: "2", substitution: .enabled,
            placementToken: "", provenance: .score))
        #expect(GrandStaffFingeringDisplay.clusters([absent, empty]).map(\.text) == ["1–2"])
    }
}

@Test func noSourceIDFingeringsKeepPlacementStyleAndVisibilityThroughPreparedInk() throws {
    let noteID = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let occurrenceID = ScoreNoteOccurrenceID(sourceID: noteID, occurrenceIndex: 0)
    let fingers: [ScoreWrittenFingering] = [
        .init(fingering: .init(text: "1", placementToken: "below", provenance: .score),
            appearance: .init(style: .init(color: 0xFFFF0000, placement: .above, fontSize: .points(12)))),
        .init(fingering: .init(text: "2", substitution: .enabled, placementToken: "above", provenance: .score),
            appearance: .init(style: .init(color: 0xFF0000FF, placement: .below, fontSize: .points(16)))),
        .init(fingering: .init(text: "5", provenance: .score),
            appearance: .init(style: .init(placement: .above), isPrintObjectVisible: false)),
        .init(fingering: .init(text: "", provenance: .score))
    ]
    #expect(fingers.allSatisfy { $0.fingering.sourceID == nil })
    let note = ScoreNotationProjection.SourceNote(id: noteID, chordID: noteID, writtenOnTick: 0,
        writtenDurationTicks: 960, writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter), fingerings: fingers)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: .init(sourceNotes: [note]), measureSpans: []))
    let marks = prepared.writtenPointMarks.filter { $0.kind == .fingering }
    #expect(marks.map(\.text) == ["1", "–2"])
    #expect(marks.map(\.placement) == [.above, .below])
    #expect(marks.map { $0.pointInk?.coloredRuns.map(\.argb) } == [[0xFFFF0000], [0xFF0000FF]])
    #expect(marks.allSatisfy { $0.pointInk?.path.isEmpty == false })
    #expect(marks.allSatisfy { $0.pointInk?.source.owner == .note(occurrenceID) })
    #expect(marks.map { $0.pointInk?.source.sourceElementOrdinal } == [0, 1])
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 100, scrollTick: 0)
    #expect(layout.marks.filter { $0.kind == .fingering }.map(\.id) == marks.map(\.id))
}

@Test func preparedPointMarksKeepEditorialFermataAndFingeringFacts() throws {
    let noteID = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let fingerID = ScoreFingeringSourceID(sourceNoteID: noteID, sourceOrdinal: 0)
    let occurrenceID = ScoreNoteOccurrenceID(sourceID: noteID, occurrenceIndex: 0)
    let editorial = ScoreEditorial(level: .init(text: "edited",
        display: .init(parenthesized: true, size: .cue)))
    let note = ScoreNotationProjection.SourceNote(id: noteID, chordID: noteID, writtenOnTick: 0,
        writtenDurationTicks: 960, writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter), appearance: .init(notationEditorial: [0: editorial]),
        fingerings: [.init(fingering: .init(sourceID: fingerID, text: "3", alternate: .enabled,
            placementToken: "above", provenance: .score),
            appearance: .init(style: .init(color: 0xFF0000FF,
                placement: .below, fontSize: .points(12))))])
    let direction = ScoreDirectionOccurrenceID(sourceID: .init(partID: "P1",
        sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", sourceOrdinal: 0), occurrenceIndex: 0)
    let point = ScoreWrittenPointMark(owner: .direction(direction), sourceElementOrdinal: 0,
        horizontalOriginTick: 0, style: .init(color: 0xFF008800), runs: [.text("hold")], editorial: editorial)
    let fermataPoint = ScoreWrittenPointMark(owner: .direction(direction), sourceElementOrdinal: 1,
        horizontalOriginTick: 0, style: .init(), runs: [.fermata], editorial: editorial)
    let marks: [ScoreNotationProjection.Mark] = [
        .init(id: "z-word", tick: 0, staff: 1, voice: 1, kind: .text, text: "hold",
            placement: .above, writtenPoint: point),
        .init(id: "a-fermata", tick: 0, staff: 1, voice: 1, kind: .fermata, text: nil,
            placement: .below, fermataAppearance: .init(shape: .angled, orientation: .upright),
            writtenPoint: fermataPoint)
    ]
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: .init(sourceNotes: [note], marks: marks),
        measureSpans: []))
    let written = prepared.writtenPointMarks
    #expect(written.count == 3)
    #expect(written.allSatisfy { $0.pointInk?.path.isEmpty == false })
    #expect(written.allSatisfy { $0.pointInk?.source.editorial == editorial })
    let directionMarks = written.filter { $0.pointInk?.source.owner == .direction(direction) }
    #expect(directionMarks.map(\.id) == ["z-word", "a-fermata"])
    let fingering = try #require(written.first { $0.kind == .fingering })
    #expect(fingering.pointInk?.source.owner == .note(occurrenceID))
    #expect(fingering.text == "(3)" && fingering.placement == .below)
    #expect(fingering.pointInk?.coloredRuns.map(\.argb) == [0xFF0000FF, nil])
    let fermata = try #require(written.first { $0.kind == .fermata })
    #expect(fermata.placement == .below && fermata.fermataAppearance?.orientation == .upright)
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 100, scrollTick: 0)
    #expect(Set(layout.marks.map(\.id)) == Set(written.map(\.id)))
}

@Test func distinctDeclaredFingeringPlacementsCanShareOneEffectiveDisplayDirection() {
    let noteID = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let fingers: [ScoreWrittenFingering] = [
        .init(fingering: .init(text: "1", placementToken: "below", provenance: .score),
            appearance: .init(style: .init(placement: .below))),
        .init(fingering: .init(text: "2", substitution: .enabled, placementToken: "BELOW", provenance: .score),
            appearance: .init(style: .init(placement: .unsupported("BELOW")), resolvedPlacement: .below))
    ]
    #expect(fingers.allSatisfy { $0.fingering.sourceID == nil })
    let clusters = GrandStaffFingeringDisplay.clusters(fingers)
    #expect(clusters.map(\.text) == ["1", "–2"])
    #expect(clusters.map(\.placement) == [.below, .below])
    let note = ScoreNotationProjection.SourceNote(id: noteID, chordID: noteID, writtenOnTick: 0,
        writtenDurationTicks: 960, writtenPitch: .init(step: "C", octave: 4),
        writtenRhythm: .init(noteType: .quarter), fingerings: fingers)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: .init(sourceNotes: [note]), measureSpans: []))
    let marks = prepared.writtenPointMarks.filter { $0.kind == .fingering }
    #expect(marks.map(\.text) == ["1", "–2"])
    #expect(marks.map(\.placement) == [.below, .below])
    #expect(marks.allSatisfy { $0.pointInk?.path.isEmpty == false })
}

@Test func fingeringEditorialIdentityStillSeparatesOtherwiseMatchingResolvedGroups() {
    let noteID = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let appearance = ScoreFingeringAppearance(style: .init(placement: .unsupported("BELOW")),
        resolvedPlacement: .below)
    let fingers: [ScoreWrittenFingering] = [
        .init(fingering: .init(sourceID: .init(sourceNoteID: noteID, sourceOrdinal: 0),
            text: "1", provenance: .score), appearance: appearance),
        .init(fingering: .init(sourceID: .init(sourceNoteID: noteID, sourceOrdinal: 1),
            text: "2", substitution: .enabled, provenance: .score), appearance: appearance)
    ]
    let editorial = ScoreEditorial(level: .init(text: "edited"))
    #expect(GrandStaffFingeringDisplay.clusters(fingers).map(\.text) == ["1–2"])
    #expect(GrandStaffFingeringDisplay.clusters(fingers, editorialByOrdinal: [0: editorial])
        .map(\.text) == ["1", "–2"])
    #expect(GrandStaffFingeringDisplay.clusters(fingers, editorialByOrdinal: [0: editorial, 1: editorial])
        .map(\.text) == ["1–2"])
}
