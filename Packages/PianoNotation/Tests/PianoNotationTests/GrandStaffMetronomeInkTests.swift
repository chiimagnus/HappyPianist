import MusicCore
@testable import PianoNotation
import Testing

private let metronomeUnitRhythm = ScoreMetronomeRhythm(
    notes: [.init(noteType: .eighth), .init(noteType: .eighth, dotCount: 1)],
    ties: [.init(start: 0, end: 1)],
    beams: [.init(span: .init(start: 0, end: 1), level: 1)],
    tuplets: [.init(span: .init(start: 0, end: 1), actualNotes: 3, normalNotes: 2,
        normalType: .eighth, normalDots: 1, bracket: true, showNumber: .both)])

@Test
private func metronomeNativeGeometryRespectsRepresentationWithoutFontCaps() throws {
    let large = ScoreWrittenStyle(fontSize: .points(900))
    let music = try #require(GrandStaffMetronomeInk.rhythm(metronomeUnitRhythm, attributes: large, metrics: .init()))
    let arrow: GrandStaffWrittenTextInk? = GrandStaffMetronomeInk.arrow(isLeading: true, attributes: large, metrics: .init())
    #expect(music.advance > 100 && !music.path.isEmpty)
    #expect(arrow?.advance == 120)
    #expect(large.fontSize == .points(900))
    let unrepresentable = ScoreWrittenStyle(fontSize: .points(1e300))
    let invalidMusic = GrandStaffMetronomeInk.rhythm(metronomeUnitRhythm, attributes: unrepresentable, metrics: .init())
    let invalidArrow: GrandStaffWrittenTextInk? = GrandStaffMetronomeInk.arrow(isLeading: false, attributes: unrepresentable, metrics: .init())
    #expect(invalidMusic == nil)
    #expect(invalidArrow == nil)
    #expect(unrepresentable.fontSize == .points(1e300))
}

@Test
private func metronomePublicMalformedAssociationsDoNotInventInk() {
    let note = ScoreMetronomeRhythm.Note(noteType: .quarter)
    let cases: [ScoreMetronomeRhythm] = [
        .init(notes: []),
        .init(notes: [.init(noteType: .eighth, dotCount: -1)]),
        .init(notes: [note], ties: [.init(start: 0, end: 1)]),
        .init(notes: [note, note], ties: [.init(start: 1, end: 0)]),
        .init(notes: [note], beams: [.init(span: .init(start: 0, end: 0), level: 1)]),
        .init(notes: [note], beams: [.init(span: .init(start: 0, end: 0), level: 9, hook: .forward)]),
        .init(notes: [note, note], beams: [.init(span: .init(start: 0, end: 1), level: 1, hook: .forward)]),
        .init(notes: [note, note], tuplets: [.init(span: .init(start: 0, end: 1), actualNotes: -1, normalNotes: 2)]),
    ]
    for value in cases {
        #expect(GrandStaffMetronomeInk.rhythm(value, attributes: .init(), metrics: .init()) == nil)
    }
}
