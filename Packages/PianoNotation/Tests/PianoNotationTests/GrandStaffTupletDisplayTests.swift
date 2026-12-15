import MusicCore
@testable import PianoNotation
import Testing

@Test
func tupletNumberAndUnitVisibilityAreIndependent() {
    let modes: [ScoreTupletDisplayMode] = [.actual, .both, .none]
    let rhythm = ScoreWrittenRhythm(noteType: .eighth, dotCount: 1,
        timeModification: .init(actualNotes: 3, normalNotes: 2, normalType: .quarter, normalDotCount: 2))
    for number in modes {
        for type in modes {
            let source = ScoreTuplet(sourceID: nil, groupID: "1", role: .start, numberToken: "1",
                bracket: true, showNumber: number, showType: type)
            let result = GrandStaffTupletDisplay(tuplet: source, rhythm: rhythm)
            #expect(result.actual.number == (number == .none ? nil : 3))
            #expect(result.normal.number == (number == .both ? 2 : nil))
            #expect(result.actual.noteType == (type == .none ? nil : .eighth))
            #expect(result.actual.dotCount == (type == .none ? 0 : 1))
            #expect(result.normal.noteType == (type == .both ? .quarter : nil))
            #expect(result.normal.dotCount == (type == .both ? 2 : 0))
        }
    }
}

@Test
func tupletNestingUsesCompleteIntervalsAndExplicitEndpointOrder() throws {
    // The first two tuplets have equal ticks but reversed notation order at the
    // same endpoints. Two separated inner tuplets occupy one graphical layer.
    let starts: [Int: [String]] = [0: ["9", "7", "6", "11"], 1: ["3"], 2: ["10"], 5: ["5"]]
    let stops: [Int: [String]] = [3: ["3"], 4: ["10"], 7: ["5"], 9: ["7", "9", "6", "11"]]
    let notes = (0...9).map { index in
        let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
            staff: 1, voice: 1, sourceOrdinal: index)
        let entries = (starts[index] ?? []).map { (ScoreTuplet.Role.start, $0) }
            + (stops[index] ?? []).map { (ScoreTuplet.Role.stop, $0) }
        let tuplets = entries.enumerated().map { ordinal, entry in
            ScoreTuplet(sourceID: .init(sourceNoteID: id, sourceOrdinal: ordinal),
                groupID: entry.1, role: entry.0, numberToken: entry.1,
                bracket: entry.1 != "6", placement: entry.1 == "11" ? .below : .above,
                showNumber: entry.1 == "6" ? .none : .actual,
                showType: .none, actual: .init(number: 3))
        }
        return ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: index * 240,
            writtenDurationTicks: 240, writtenPitch: .init(step: "C", octave: 4),
            writtenRhythm: .init(noteType: .sixteenth), tuplets: tuplets)
    }
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: .init(sourceNotes: notes), measureSpans: []))
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let expected = ["9": 2, "7": 1, "3": 0, "10": 0, "5": 0, "6": 0, "11": 0]
    let actual = Dictionary(uniqueKeysWithValues: try layout.tuplets.map {
        (try #require($0.numberToken), $0.nestingLevel)
    })
    #expect(actual == expected)
    for range in [240..<960, 960..<1920] {
        let clipped = service.makeLayout(prepared: prepared,
            overlay: .init(activeEventIDs: [], activeTickRange: range),
            viewportWidthStaffSpaces: 2, scrollTick: Double(range.lowerBound))
        #expect(clipped.tuplets.isEmpty == false)
        for tuplet in clipped.tuplets {
            #expect(tuplet.nestingLevel == expected[try #require(tuplet.numberToken)])
        }
    }
}

@Test
func tupletGraphicalUnitsCoverEveryWrittenNoteType() {
    #expect(Set(ScoreNoteType.allCases.map(\.tupletUnitGlyph)).count == 14)
    #expect(ScoreNoteType.quarter.tupletUnitGlyph == .metNoteQuarterUp)
    #expect(ScoreNoteType.eighth.tupletUnitGlyph == .metNoteEighthUp)
}

@Test func tupletPairingUsesOnlyCurrentPrintedOccurrencesAndReusesGroups() throws {
    let notes = (0...4).map { index in
        let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: index)
        let role: ScoreTuplet.Role = index == 0 || index == 3 ? .start : .stop
        return ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: index * 240,
            writtenDurationTicks: 240, writtenPitch: .init(step: "C", octave: 4),
            writtenRhythm: .init(noteType: .sixteenth),
            tuplets: [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0),
                groupID: "same-group", role: role, numberToken: "diagnostic-only",
                bracket: true, actual: .init(number: 3))])
    }
    let staff = ScoreStaffLayout(staffSpans: [
        .init(staffNumber: 1, startTick: 0, endTick: 240, definition: .init()),
        .init(staffNumber: 1, startTick: 240, endTick: 480, definition: .init(isVisible: false)),
        .init(staffNumber: 1, startTick: 480, endTick: 1200, definition: .init())
    ])
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(
        projection: .init(sourceNotes: notes, staffLayout: staff), measureSpans: []))
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 2000, scrollTick: 0)
    #expect(layout.tuplets.count == 2)
    let ids = notes.map { ScoreNoteOccurrenceID(sourceID: $0.id, occurrenceIndex: 0).description }
    let first = try #require(layout.tuplets.first)
    let last = try #require(layout.tuplets.last)
    #expect(first.startOccurrenceID == ids[0] && first.endOccurrenceID == ids[2])
    #expect(last.startOccurrenceID == ids[3] && last.endOccurrenceID == ids[4])
    #expect(layout.tuplets.allSatisfy { !$0.continuesFromPrevious && !$0.continuesToNext })
}

@Test func tupletTextDefaultsRespectExplicitFontWeightReset() throws {
    func label(_ style: ScoreWrittenStyle) throws -> GrandStaffTupletDisplay.Label {
        let source = ScoreTuplet(sourceID: nil, groupID: "group", role: .start,
            actual: .init(number: 3, numberStyle: style))
        return try #require(GrandStaffTupletDisplay(tuplet: source, rhythm: nil).label)
    }
    let absent = try label(.init())
    let bold = try label(.init(fontWeight: .bold))
    let normal = try label(.init(fontWeight: .normal))
    let reset = try label(.init(declaredFields: [.fontWeight]))
    #expect(absent == bold)
    #expect(reset == normal)
    #expect(reset != bold)
}
