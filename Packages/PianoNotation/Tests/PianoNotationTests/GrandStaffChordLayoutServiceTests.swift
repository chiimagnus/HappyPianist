import CoreGraphics
import MusicCore
@testable import PianoNotation
import Testing

struct GrandStaffChordLayoutServiceTests {
    private let service = GrandStaffChordLayoutService()

    @Test
    func secondsAlternateColumnsFromTheStemDirection() throws {
        let up = try #require(service.makeLayout(chords: [chord(
            id: "up",
            notes: [note("c", step: 0, stem: .up), note("d", step: 1, stem: .up), note("e", step: 2, stem: .up)]
        )]).chords.first)
        #expect(up.direction == .up)
        #expect(up.noteheadXOffsets == ["c": 0, "d": 1, "e": 0])
        #expect(up.stemStartItemID == "c")
        #expect(up.stemEndItemID == "e")
        #expect(up.stemXOffset == 0.5)

        let down = try #require(service.makeLayout(chords: [chord(
            id: "down",
            notes: [note("c", step: 0, stem: .down), note("d", step: 1, stem: .down)]
        )]).chords.first)
        #expect(down.direction == .down)
        #expect(down.noteheadXOffsets == ["c": -1, "d": 0])
        #expect(down.stemStartItemID == "d")
        #expect(down.stemEndItemID == "c")
        #expect(down.stemXOffset == -0.5)
    }

    @Test
    func sourceOverrideWinsThenFallbackUsesMiddleLineAndVoicePolicy() {
        let layouts = service.makeLayout(chords: [
            chord(id: "forced", tick: 0, notes: [note("forced", step: 8, stem: .up)]),
            chord(id: "low", tick: 240, notes: [note("low", step: 2)]),
            chord(id: "high", tick: 480, notes: [note("high", step: 6)]),
            chord(id: "voice-1", tick: 720, notes: [note("v1", step: 8, voice: 1)]),
            chord(id: "voice-2", tick: 720, notes: [note("v2", step: 0, voice: 2)]),
        ]).chords
        let byID = Dictionary(uniqueKeysWithValues: layouts.map { ($0.chordID, $0) })

        #expect(byID["forced"]?.direction == .up)
        #expect(byID["low"]?.direction == .up)
        #expect(byID["high"]?.direction == .down)
        #expect(byID["voice-1"]?.direction == .up)
        #expect(byID["voice-2"]?.direction == .down)
    }

    @Test
    func unisonCollisionIsDeterministicAcrossInputOrder() {
        let voice1 = chord(id: "voice-1", notes: [note("v1", step: 4, voice: 1)])
        let voice2 = chord(id: "voice-2", notes: [note("v2", step: 4, voice: 2)])
        let forward = service.makeLayout(chords: [voice1, voice2]).chords
        let reversed = service.makeLayout(chords: [voice2, voice1]).chords

        #expect(forward == reversed)
        let byID = Dictionary(uniqueKeysWithValues: forward.map { ($0.chordID, $0) })
        #expect(byID["voice-1"]?.noteheadXOffsets["v1"] == 0)
        #expect(byID["voice-2"]?.noteheadXOffsets["v2"] == 1.15)
        #expect(abs((byID["voice-2"]?.stemXOffset ?? 0) - 0.65) < 0.0001)
    }

    @Test
    func crossStaffStemUsesVisualExtremesAndExplicitNoneSuppressesIt() throws {
        let layout = try #require(service.makeLayout(chords: [chord(
            id: "cross-staff",
            notes: [
                note("upper", staff: 1, step: 0, stem: .up),
                note("lower", staff: 2, step: 8, stem: .up),
            ]
        )]).chords.first)
        #expect(layout.stemStartItemID == "lower")
        #expect(layout.stemEndItemID == "upper")

        let geometry = try #require(service.stemGeometry(
            stem: GrandStaffNotationStem(
                direction: layout.direction,
                isVisible: layout.isStemVisible,
                startItemID: layout.stemStartItemID,
                endItemID: layout.stemEndItemID,
                xOffset: layout.stemXOffset
            ),
            chordX: 50,
            noteheadWidth: 12,
            stemLength: 42,
            lineSpacing: 12,
            staffTopY: { _ in 0 },
            noteCentersByID: ["upper": CGPoint(x: 50, y: 80), "lower": CGPoint(x: 50, y: 140)]
        ))
        #expect(geometry.start == CGPoint(x: 56, y: 140))
        #expect(geometry.end == CGPoint(x: 56, y: 38))

        let hidden = try #require(service.makeLayout(chords: [chord(
            id: "hidden",
            notes: [note("hidden", step: 4, stem: .none)]
        )]).chords.first)
        #expect(hidden.isStemVisible == false)
    }

    @Test
    func denseAccidentalsUseBoundingBoxesToFormColumns() throws {
        let layout = try #require(service.makeLayout(chords: [chord(
            id: "accidentals",
            notes: [
                note("low", step: 4, stem: .up, accidental: .accidentalSharp),
                note("middle", step: 5, stem: .up, accidental: .accidentalFlat),
                note("high", step: 8, stem: .up, accidental: .accidentalNatural),
            ]
        )]).chords.first)
        let offsets = layout.accidentalLayouts.mapValues(\.xOffsetStaffSpaces)

        #expect(offsets.keys.sorted() == ["high", "low", "middle"])
        #expect((offsets["high"] ?? 0) > (offsets["middle"] ?? 0))
        #expect((offsets["middle"] ?? 0) > (offsets["low"] ?? 0))
        #expect(abs((offsets["high"] ?? 0) - -1.176) < 0.0001)
    }

    @Test
    func writtenAccidentalsReserveTheirMeasuredGeometryBeforeAutomaticColumns() throws {
        let metrics = GrandStaffEngravingMetrics()
        let bounds = try #require(metrics.bounds(for: .accidentalSharp))
        let style = GrandStaffAccidentalStyle(attributes: .init(position: .init(defaultX: -10, defaultY: -20), fontSize: .points(18), symbolSize: .large))
        let fixed = GrandStaffChordLayoutService.Note(id: "fixed", staffNumber: 1, staffStep: 3,
            voice: 1, sourceStem: .up, accidentalBounds: bounds, accidentalStyle: style, noteSize: .cue)
        let automatic = GrandStaffChordLayoutService.Note(id: "auto", staffNumber: 1, staffStep: 4,
            voice: 1, sourceStem: .up, accidentalBounds: bounds)
        let layout = try #require(service.makeLayout(chords: [chord(id: "styled", notes: [fixed, automatic])]).chords.first)
        let written = try #require(layout.accidentalLayouts[fixed.id])
        let placed = try #require(layout.accidentalLayouts[automatic.id])
        let headBounds = try #require(fixed.noteheadInk?.bounds(metrics: metrics, staffStep: fixed.staffStep,
            noteSize: fixed.noteSize, enclosures: fixed.noteheadEnclosures))
        let headLeft = ((layout.noteheadXOffsets[fixed.id] ?? 0) * metrics.noteheadColumnWidth + headBounds.minX)
            * metrics.glyphScale(size: fixed.noteSize)
        #expect(abs(written.xOffsetStaffSpaces - headLeft + 1) < 1e-9)
        #expect(written.staffStep == 4)
        #expect(written.scale == metrics.glyphScale(size: .large) * 2)
        #expect(placed.staffStep == 4 && placed.scale == 1)
        #expect(placed.bounds.maxX <= written.bounds.minX || placed.bounds.minX >= written.bounds.maxX)
        #expect(written.writtenInkStaffSteps.count == 2)
        #expect(placed.writtenInkStaffSteps.isEmpty)
    }

    @Test
    func dottedSecondsMoveDotsOffLinesAndApart() throws {
        let layout = try #require(service.makeLayout(chords: [chord(
            id: "dots",
            notes: [
                note("line", step: 4, stem: .up, dots: 1),
                note("space", step: 5, stem: .up, dots: 1),
            ]
        )]).chords.first)

        #expect(layout.dotLayouts["line"]?.first?.staffStep == 5)
        #expect(layout.dotLayouts["space"]?.first?.staffStep == 7)
        #expect(abs((layout.dotLayouts["line"]?.first?.xOffsetStaffSpaces ?? 0) - 2.32) < 0.0001)
        #expect(layout.dotLayouts["line"]?.first?.xOffsetStaffSpaces == layout.dotLayouts["space"]?.first?.xOffsetStaffSpaces)
    }

    @Test
    func ledgerSegmentsMergeAcrossChordAndUnisonVoices() {
        let result = service.makeLayout(chords: [
            chord(id: "voice-1", notes: [
                note("low", step: -4, voice: 1, stem: .up, ledgerSteps: [-2, -4]),
                note("upper", step: -3, voice: 1, stem: .up, ledgerSteps: [-2]),
            ]),
            chord(id: "voice-2", notes: [
                note("unison", step: -4, voice: 2, stem: .down, ledgerSteps: [-2, -4]),
            ]),
        ])

        #expect(result.ledgerLines.map(\.staffStep) == [-4, -2])
        #expect(Set(result.ledgerLines.map(\.id)).count == 2)
        #expect(result.ledgerLines.allSatisfy { $0.minXOffsetStaffSpaces < $0.maxXOffsetStaffSpaces })
        let shared = result.ledgerLines.first { $0.staffStep == -2 }
        #expect((shared?.maxXOffsetStaffSpaces ?? 0) > 2)
    }

    @Test
    func mixedSizeNotesAttachToOneStemAndScaleTheirOwnInk() throws {
        let metrics = GrandStaffEngravingMetrics()
        let sizes: [ScoreNoteSize] = [.graceCue, .cue, .full, .large]
        for direction in [GrandStaffStemDirection.up, .down] {
            let stem: ScoreStem = direction == .up ? .up : .down
            for left in sizes {
                for right in sizes {
                    let notes = [
                        note("low", step: -4, stem: stem, accidental: .accidentalSharp, dots: 2, size: left, ledgerSteps: [-4]),
                        note("high", step: -3, stem: stem, accidental: .accidentalFlat, dots: 1, size: right)
                    ]
                    let result = service.makeLayout(chords: [chord(id: "mixed", notes: notes)])
                    let layout = try #require(result.chords.first)
                    let scale = metrics.glyphScale(size: layout.noteSize)
                    #expect(scale == max(metrics.glyphScale(size: left), metrics.glyphScale(size: right)))
                    let stemX = layout.stemXOffset * metrics.noteheadColumnWidth * scale
                    for note in notes {
                        let glyphScale = metrics.glyphScale(size: note.noteSize)
                        let centerX = try #require(layout.noteheadXOffsets[note.id]) * metrics.noteheadColumnWidth * glyphScale
                        let distance = abs(centerX - stemX)
                        #expect(abs(distance - metrics.noteheadColumnWidth * glyphScale / 2) < 0.000001)
                        let accidental = try #require(layout.accidentalLayouts[note.id]?.xOffsetStaffSpaces)
                        let bounds = try #require(note.accidentalBounds)
                        #expect(accidental + bounds.maxX * glyphScale < centerX)
                        let dots = try #require(layout.dotLayouts[note.id])
                        #expect(dots.allSatisfy { $0.xOffsetStaffSpaces > centerX })
                    }
                    let ledger = try #require(result.ledgerLines.first)
                    let centerX = try #require(layout.noteheadXOffsets["low"]) * metrics.noteheadColumnWidth * metrics.glyphScale(size: left)
                    let width = metrics.noteheadColumnWidth * metrics.glyphScale(size: left)
                    #expect(abs(ledger.minXOffsetStaffSpaces - (centerX - width / 2 - metrics.ledgerLineExtension)) < 0.000001)
                    #expect(abs(ledger.maxXOffsetStaffSpaces - (centerX + width / 2 + metrics.ledgerLineExtension)) < 0.000001)
                }
            }
        }
    }

    private func chord(
        id: String,
        tick: Int = 0,
        notes: [GrandStaffChordLayoutService.Note]
    ) -> GrandStaffChordLayoutService.Chord {
        GrandStaffChordLayoutService.Chord(id: id, tick: tick, notes: notes)
    }

    private func note(
        _ id: String,
        staff: Int = 1,
        step: Int,
        voice: Int = 1,
        stem: ScoreStem = .unspecified,
        accidental: GrandStaffGlyphToken? = nil,
        dots: Int = 0,
        size: ScoreNoteSize = .full,
        ledgerSteps: [Int] = []
    ) -> GrandStaffChordLayoutService.Note {
        GrandStaffChordLayoutService.Note(
            id: id,
            staffNumber: staff,
            staffStep: step,
            voice: voice,
            sourceStem: stem,
            accidentalBounds: accidental.flatMap(GrandStaffEngravingMetrics().bounds),
            dotCount: dots,
            noteSize: size,
            ledgerStaffSteps: ledgerSteps
        )
    }
}
