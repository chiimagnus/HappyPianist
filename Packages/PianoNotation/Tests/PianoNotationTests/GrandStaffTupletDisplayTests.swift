import MusicCore
@testable import PianoNotation
import Testing

@Test
func tupletNumberAndUnitVisibilityAreIndependent() {
    let modes = ["actual", "both", "none"]
    let rhythm = ScoreWrittenRhythm(noteType: .eighth, dotCount: 1,
        timeModification: .init(actualNotes: 3, normalNotes: 2, normalTypeToken: "quarter", normalDotCount: 2))
    for number in modes {
        for type in modes {
            let source = ScoreTuplet(sourceID: nil, typeToken: "start", numberToken: "1",
                bracketToken: "yes", placementToken: nil, showNumberToken: number, showTypeToken: type)
            let result = GrandStaffTupletDisplay(tuplet: source, rhythm: rhythm)
            #expect(result.actual.number == (number == "none" ? nil : 3))
            #expect(result.normal.number == (number == "both" ? 2 : nil))
            #expect(result.actual.noteType == (type == "none" ? nil : .eighth))
            #expect(result.actual.dotCount == (type == "none" ? 0 : 1))
            #expect(result.normal.noteType == (type == "both" ? .quarter : nil))
            #expect(result.normal.dotCount == (type == "both" ? 2 : 0))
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
        let entries = (starts[index] ?? []).map { ("start", $0) } + (stops[index] ?? []).map { ("stop", $0) }
        let tuplets = entries.enumerated().map { ordinal, entry in
            ScoreTuplet(sourceID: .init(sourceNoteID: id, sourceOrdinal: ordinal),
                typeToken: entry.0, numberToken: entry.1,
                bracketToken: entry.1 == "6" ? "no" : "yes",
                placementToken: entry.1 == "11" ? "below" : "above",
                showNumberToken: entry.1 == "6" ? "none" : "actual",
                showTypeToken: "none", actual: .init(numberToken: "3"))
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
