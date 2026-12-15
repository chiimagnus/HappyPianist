import MusicCore
@testable import PianoNotation
import Testing

@Suite
struct GrandStaffUnpitchedTests {
    struct PositionCase: Sendable {
        let name: String
        let staff: Int
        let lines: Int
        let clef: String
        let clefLine: Int?
        let display: ScoreUnpitchedDisplay
        let expected: Int?
        static let all: [Self] = [
            .init(name: "five-middle", staff: 1, lines: 5, clef: "G", clefLine: 2, display: .staffMiddle, expected: 4),
            .init(name: "one-middle", staff: 2, lines: 1, clef: "F", clefLine: 4, display: .staffMiddle, expected: 0),
            .init(name: "zero-middle", staff: 1, lines: 0, clef: "none", clefLine: nil, display: .staffMiddle, expected: 0),
            .init(name: "nine-middle", staff: 3, lines: 9, clef: "C", clefLine: 3, display: .staffMiddle, expected: 8),
            .init(name: "G-D5", staff: 1, lines: 5, clef: "G", clefLine: 2, display: .display(step: "D", octave: 5), expected: 6),
            .init(name: "F-D5", staff: 2, lines: 5, clef: "F", clefLine: 4, display: .display(step: "D", octave: 5), expected: 18),
            .init(name: "C-D5", staff: 3, lines: 5, clef: "C", clefLine: 3, display: .display(step: "D", octave: 5), expected: 12),
            .init(name: "G1-D5", staff: 1, lines: 5, clef: "G", clefLine: 1, display: .display(step: "D", octave: 5), expected: 4),
            .init(name: "percussion-D5", staff: 2, lines: 5, clef: "percussion", clefLine: nil, display: .display(step: "D", octave: 5), expected: 6),
            .init(name: "percussion-one-D5", staff: 2, lines: 1, clef: "percussion", clefLine: nil, display: .display(step: "D", octave: 5), expected: 6),
            .init(name: "invalid", staff: 1, lines: 5, clef: "G", clefLine: 2, display: .unsupported, expected: nil),
            .init(name: "invalid-neutral-step", staff: 1, lines: 5, clef: "G", clefLine: 2, display: .display(step: "?", octave: 5), expected: nil),
            .init(name: "unrepresentable-neutral-octave", staff: 1, lines: 5, clef: "G", clefLine: 2, display: .display(step: "D", octave: .max), expected: nil),
            .init(name: "negative-neutral-lines", staff: 1, lines: .min, clef: "none", clefLine: nil, display: .staffMiddle, expected: 0)
        ]
    }

    @Test(arguments: PositionCase.all)
    func unpitchedNeutralPositionUsesActualClefAndStaffWithoutPitch(fixture: PositionCase) throws {
        let id = ScoreSourceNoteID(partID: "neutral", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
            staff: fixture.staff, voice: 2, sourceOrdinal: 0)
        let note = ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: 0,
            writtenDurationTicks: ScoreTimebase.ticksPerQuarter, writtenPitch: nil, unpitched: fixture.display,
            writtenRhythm: .init(noteType: .quarter), appearance: .init(notehead: .shape(.x)),
            staff: fixture.staff, voice: 2, stem: .up,
            clef: .init(signToken: fixture.clef, line: fixture.clefLine, octaveChange: nil, numberToken: nil))
        let projection = ScoreNotationProjection(sourceNotes: [note], staffLayout: .init(staffSpans: [
            .init(staffNumber: fixture.staff, startTick: 0, endTick: ScoreTimebase.ticksPerQuarter,
                definition: .init(lineCount: fixture.lines, staffSizePercent: 75, notationSizePercent: 125))
        ]))
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, scrollTick: 0)
        #expect(layout.items.first?.staffStep == fixture.expected)
        #expect(layout.items.count == (fixture.expected == nil ? 0 : 1))
        #expect(layout.items.first?.staffNumber == (fixture.expected == nil ? nil : fixture.staff))
        #expect(layout.items.allSatisfy { $0.displayedAccidental == nil && !$0.isHighlighted })
        #expect(projection.sourceNotes.first?.writtenPitch == nil)
        #expect(projection.sourceNotes.first?.unpitched == fixture.display)
        #expect(projection.performedOccurrences.allSatisfy { $0.performanceEventIDs.isEmpty })
    }

    @Test(arguments: [0.0, 50.0, 100.0, 150.0])
    func unpitchedNeutralSizesRetainSharedVisibilityAndGeometry(percent: Double) throws {
        let id = ScoreSourceNoteID(partID: "neutral", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
            staff: 1, voice: 1, sourceOrdinal: 0)
        let note = ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: 0,
            writtenDurationTicks: ScoreTimebase.ticksPerQuarter, writtenPitch: nil, unpitched: .staffMiddle,
            writtenRhythm: .init(noteType: .eighth, dotCount: 1), appearance: .init(notehead: .shape(.diamond)),
            stem: .down)
        let projection = ScoreNotationProjection(sourceNotes: [note], staffLayout: .init(staffSpans: [
            .init(staffNumber: 1, startTick: 0, endTick: ScoreTimebase.ticksPerQuarter,
                definition: .init(lineCount: 5, staffSizePercent: 75, notationSizePercent: percent))
        ]))
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, scrollTick: 0)
        if percent == 0 {
            #expect(layout.items.isEmpty)
        } else {
            let item = try #require(layout.items.first)
            #expect(item.staffStep == 4)
            #expect(item.noteType == .eighth)
            #expect(item.augmentationDots.count == 1)
            #expect(layout.chords.first?.stem.direction == .down)
        }
    }
}
