import MusicCore
@testable import PianoNotation
import Testing

private func lyric(_ text: String?, number: String?, name: String? = nil,
                   syllable: ScoreWrittenLyric.Syllabic? = nil,
                   extensionMode: ScoreWrittenLyric.Extension? = nil,
                   visible: Bool? = nil, missingElision: Bool = false,
                   style: ScoreWrittenStyle = .init(), textStyle: ScoreWrittenStyle = .init(),
                   extensionStyle: ScoreWrittenStyle = .init()) -> ScoreWrittenLyric {
    let verse = ScoreWrittenLyric.Verse(number: number, name: name)
    var components: [ScoreWrittenLyric.Component] = text.map { [.init(kind: .text, text: $0, style: textStyle)] } ?? []
    if missingElision {
        components.append(.init(kind: .elision, style: .init(smuflName: "lyricsMissingGlyph")))
    }
    if let extensionMode { components.append(.init(kind: .extend(extensionMode), style: extensionStyle)) }
    return .init(verse: verse, declaredVerse: verse, initialSyllabic: syllable, finalSyllabic: syllable,
        style: style, components: components, isPrintObjectVisible: visible)
}

private func lyricNote(_ index: Int, displayStaff: Int = 1,
                       lyrics: [ScoreWrittenLyric]) -> ScoreNotationProjection.SourceNote {
    let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: index)
    return .init(id: id, chordID: id, writtenOnTick: index * 960, writtenDurationTicks: 960,
        writtenPitch: .init(step: "C", octave: displayStaff == 1 ? 4 : 3),
        writtenRhythm: .init(noteType: .quarter), appearance: .init(lyrics: lyrics), staff: displayStaff)
}

private func preparedLyrics(_ notes: [ScoreNotationProjection.SourceNote],
                            staffLayout: ScoreStaffLayout = .init()) -> GrandStaffLyricLayout {
    let service = GrandStaffNotationLayoutService()
    return service.prepare(input: .init(
        projection: .init(sourceNotes: notes, staffLayout: staffLayout), measureSpans: [])).lyrics
}

@Test func measuredLyricAnchorsKeepMultipleVersesAndBothConnectorKinds() throws {
    let notes = (0...3).map { index in
        let lyrics: [ScoreWrittenLyric] = switch index {
        case 0: [
            lyric("la", number: "1", name: "first", syllable: .begin, extensionMode: .automatic),
            lyric("one", number: "2", extensionMode: .start)
        ]
        case 1: [lyric(nil, number: "2", extensionMode: .continuation)]
        case 2: [lyric(nil, number: "2", extensionMode: .stop)]
        default: [lyric("di", number: nil, name: "first", syllable: .end)]
        }
        return lyricNote(index, lyrics: lyrics)
    }
    let result = preparedLyrics(notes)
    #expect(result.labels.count == 3)
    #expect(Set(result.labels.compactMap(\.verse.number)) == ["1", "2"])
    #expect(result.labels.allSatisfy { !$0.runs.isEmpty && $0.bounds.width > 0 && $0.bounds.height > 0 })
    let hyphens = result.connectors.filter { if case .hyphens = $0.kind { true } else { false } }
    let extensions = result.connectors.filter { if case .extend = $0.kind { true } else { false } }
    #expect(hyphens.count == 1)
    #expect(extensions.count == 3)
    let ids = notes.map { ScoreNoteOccurrenceID(sourceID: $0.id, occurrenceIndex: 0) }
    #expect(hyphens.first?.startOwner == ids[0] && hyphens.first?.endOwner == ids[3])
    #expect(extensions.contains { $0.startOwner == ids[0] && $0.endOwner == ids[2] })
    #expect(extensions.contains { $0.startOwner == ids[0] && $0.endOwner == ids[1] })
    #expect(extensions.contains { $0.startOwner == ids[1] && $0.endOwner == ids[2] })
    #expect(result.connectors.allSatisfy { $0.body.start.x < $0.body.end.x })
}

@Test func lyricAutomaticEndpointsRespectPrintedAnchorsEmptyInkAndZeroScale() throws {
    for nextIsVisible in [false, true] {
        let notes = (0...4).map { index in
            let lyrics: [ScoreWrittenLyric] = switch index {
            case 0: [lyric("la", number: "1", extensionMode: .automatic)]
            case 3: [lyric(nil, number: "1", extensionMode: .stop,
                visible: nextIsVisible, missingElision: true)]
            default: []
            }
            return lyricNote(index, lyrics: lyrics)
        }
        let result = preparedLyrics(notes)
        let connector = try #require(result.connectors.first)
        #expect(result.labels.count == 1 && result.connectors.count == 1)
        #expect(connector.endOwner.sourceID == notes[nextIsVisible ? 3 : 2].id)
        let zeroInk = ScoreStaffLayout(staffSpans: [
            .init(staffNumber: 1, startTick: 0, endTick: 1920, definition: .init()),
            .init(staffNumber: 1, startTick: 1920, endTick: 2880,
                definition: .init(notationSizePercent: 0)),
            .init(staffNumber: 1, startTick: 2880, endTick: 4800, definition: .init())
        ])
        let scaled = preparedLyrics(notes, staffLayout: zeroInk)
        let scaledConnector = try #require(scaled.connectors.first)
        #expect(scaledConnector.endOwner.sourceID == notes[nextIsVisible ? 3 : 1].id)
        let hidden = ScoreStaffLayout(staffSpans: [
            .init(staffNumber: 1, startTick: 0, endTick: 1920, definition: .init()),
            .init(staffNumber: 1, startTick: 1920, endTick: 2880, definition: .init(isVisible: false)),
            .init(staffNumber: 1, startTick: 2880, endTick: 4800, definition: .init())
        ])
        let filtered = preparedLyrics(notes, staffLayout: hidden)
        #expect(filtered.connectors.first?.endOwner.sourceID == notes[nextIsVisible ? 3 : 1].id)
    }
}

@Test func lyricVerseAliasesUseCurrentDisplayStaffRatherThanSourceStaff() {
    let notes = (0...3).map { index in
        lyricNote(index, displayStaff: index.isMultiple(of: 2) ? 1 : 2, lyrics: [
            lyric("verse", number: index < 2 ? String(index + 1) : nil, name: "shared")
        ])
    }
    let result = preparedLyrics(notes)
    #expect(result.labels.count == 4)
    #expect(result.labels.filter { $0.staff == 1 }.allSatisfy { $0.verse.number == "1" })
    #expect(result.labels.filter { $0.staff == 2 }.allSatisfy { $0.verse.number == "2" })
    #expect(result.labels.allSatisfy { $0.owner.sourceID.staff == 1 })
}

@Test func lyricLocalColorDeclarationResetsParentForInkHyphensAndExtensions() throws {
    let cases: [(ScoreWrittenStyle, UInt32?)] = [
        (.init(), 0xFFFF0000),
        (.init(declaredFields: [.color]), nil),
        (.init(color: 0xFF0000FF), 0xFF0000FF)
    ]
    for (local, expectedColor) in cases {
        let first = lyricNote(0, lyrics: [
            lyric("la", number: "1", syllable: .begin, style: .init(color: 0xFFFF0000), textStyle: local),
            lyric("one", number: "2", extensionMode: .start, style: .init(color: 0xFFFF0000),
                textStyle: local, extensionStyle: local)
        ])
        let second = lyricNote(1, lyrics: [
            lyric("di", number: "1", syllable: .end),
            lyric(nil, number: "2", extensionMode: .stop)
        ])
        let result = preparedLyrics([first, second])
        let firstLabels = result.labels.filter { $0.owner.sourceID == first.id }
        #expect(firstLabels.count == 2)
        #expect(firstLabels.allSatisfy { $0.runs.count == 1 && !$0.runs[0].path.isEmpty })
        #expect(firstLabels.allSatisfy { $0.runs[0].argb == expectedColor })
        #expect(result.connectors.count == 2)
        #expect(result.connectors.contains { if case .hyphens = $0.kind { true } else { false } })
        #expect(result.connectors.contains { if case .extend = $0.kind { true } else { false } })
        #expect(result.connectors.allSatisfy { $0.argb == expectedColor })
    }
}
