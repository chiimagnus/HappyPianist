import CoreGraphics
import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private enum LyricFamilyFixture: String, CaseIterable, Sendable {
    case syllables, verses, melisma, elision, visibility, repeated
    case legacy, legacyRest, crossBoundary, aliases, glyphs, noteVisibility
    case positioned, scoped, orphaned, elisionBoundary

    func xml(visible: Bool, timewise: Bool) -> String {
        let defaults = """
        <defaults><scaling><millimeters>7</millimeters><tenths>40</tenths></scaling>
        <appearance><line-width type="extend">1.5</line-width><distance type="hyphen">10</distance></appearance>
        <lyric-font font-family="Menlo" font-size="12"/>
        <lyric-font number="2" name="chorus" font-family="serif" font-size="16" font-style="italic"/>
        <lyric-language number="1" xml:lang="en"/>
        <lyric-language number="2" name="chorus" xml:lang="it"/>
        </defaults>
        """
        func lyric(_ content: String, attributes: String = "") -> String {
            visible ? "<lyric\(attributes)>\(content)</lyric>" : ""
        }
        func note(_ step: String, lyrics: String = "", attributes: String = "",
                  staff: Int = 1, voice: Int = 1) -> String {
            let voiceElement = voice == 1 ? "" : "<voice>\(voice)</voice>"
            return "<note\(attributes)><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration>\(voiceElement)<type>quarter</type><staff>\(staff)</staff>\(lyrics)</note>"
        }
        let red = " number=\"1\" color=\"#FF0000\""
        let blue = " number=\"2\" name=\"chorus\" color=\"#0000FF\""
        let body: String = switch self {
        case .syllables:
            note("C", lyrics: lyric("<syllabic>begin</syllabic><text>mu</text>", attributes: red))
            + note("D", lyrics: lyric("<syllabic>middle</syllabic><text>si</text>", attributes: red))
            + note("E", lyrics: lyric("<syllabic>end</syllabic><text>cal</text>", attributes: red))
            + note("F", lyrics: lyric("<syllabic>single</syllabic><text>day</text>", attributes: red))
        case .verses:
            note("C", lyrics: lyric("<text>one</text>", attributes: red)
                + lyric("<text font-weight=\"bold\">due</text>", attributes: blue))
            + note("D", lyrics: lyric("<text>two</text>", attributes: red)
                + lyric("<text xml:lang=\"it\" font-style=\"normal\">tre</text>", attributes: blue))
            + note("E", lyrics: lyric("<text>three</text>", attributes: red)
                + lyric("<text>quattro</text>", attributes: blue))
            + note("F", lyrics: lyric("<text>four</text>", attributes: red))
        case .melisma:
            note("C", lyrics: lyric("<syllabic>single</syllabic><text>long</text><extend type=\"start\" color=\"#0000FF\"/>", attributes: red))
            + note("D", lyrics: lyric("<extend type=\"continue\" color=\"#0000FF\"/>", attributes: red))
            + note("E", lyrics: lyric("<extend type=\"stop\" color=\"#0000FF\"/>", attributes: red))
            + note("F", lyrics: lyric("<text>word</text>", attributes: red))
        case .elision:
            note("C", lyrics: lyric("<syllabic>single</syllabic><text>lu</text><text font-style=\"italic\" color=\"#0000FF\">mi</text><elision>‿</elision><syllabic>single</syllabic><text>ne</text>", attributes: red))
            + note("D", lyrics: lyric("<text underline=\"1\" font-family=\"serif\">sings</text>", attributes: red))
            + note("E", lyrics: lyric("<humming/>", attributes: red))
            + note("F", lyrics: lyric("<laughing/><end-line/><end-paragraph/>", attributes: red))
        case .visibility:
            note("C", lyrics: lyric("<text>hidden</text>", attributes: blue + " print-object=\"no\""))
            + note("D", lyrics: lyric("<text>also hidden</text>", attributes: blue), attributes: " print-lyric=\"no\"")
            + note("E", lyrics: lyric("<text>shown</text>", attributes: red + " print-object=\"yes\""), attributes: " print-lyric=\"no\"")
            + note("F", lyrics: lyric("<text>above</text>", attributes: red + " placement=\"above\" justify=\"right\" default-y=\"60\" relative-x=\"5\""))
        case .legacy:
            note("C", lyrics: lyric("<text>long</text><extend/>", attributes: red)
                + lyric("<text>stay</text><extend/>", attributes: blue))
            + note("D", lyrics: lyric("<extend/>", attributes: blue))
            + note("E", lyrics: lyric("<extend type=\"stop\"/>", attributes: blue))
            + note("F", lyrics: lyric("<text>word</text>", attributes: red))
        case .legacyRest:
            note("C", lyrics: lyric("<text>long</text><extend/>", attributes: red))
            + "<note><rest/><duration>4</duration><type>quarter</type><staff>1</staff></note>"
            + note("E")
            + note("F", lyrics: lyric("<text>end</text>", attributes: red))
        case .crossBoundary:
            note("C") + note("D")
            + note("E", lyrics: lyric("<text>long</text><extend type=\"start\"/>", attributes: blue))
            + note("F", lyrics: lyric("<syllabic>begin</syllabic><text>cross</text>", attributes: red)
                + lyric("<extend type=\"continue\"/>", attributes: blue))
        case .aliases:
            note("C", lyrics: lyric("<syllabic>begin</syllabic><text>can</text>", attributes: blue))
            + note("D", lyrics: lyric("<syllabic>middle</syllabic><text>ta</text>", attributes: " number=\"2\" color=\"#0000FF\""))
            + note("E", lyrics: lyric("<syllabic>end</syllabic><text>re</text>", attributes: " name=\"chorus\" color=\"#0000FF\""))
            + note("F", lyrics: lyric("<text>one</text>", attributes: red))
        case .glyphs:
            note("C", lyrics: lyric("<text>a</text><elision smufl=\"lyricsElisionNarrow\"/><text>b</text>", attributes: red)
                + lyric("<text>a</text><elision smufl=\"lyricsElisionWide\"/><text>b</text>", attributes: blue)
                + lyric("<text>a</text><elision smufl=\"lyricsHyphenBaselineNonBreaking\"/><text>b</text>", attributes: " number=\"3\" color=\"#FF0000\""))
            + note("D", lyrics: lyric("<text>a</text><elision smufl=\"lyricsElision\"/><text>b</text>", attributes: red)
                + lyric("<text>a</text><elision/><text>b</text>", attributes: blue))
            + note("E", lyrics: lyric("<text>a</text><elision smufl=\"lyricsElisionWide\">_</elision><text>b</text>", attributes: red)
                + lyric("<text>a</text><elision>_</elision><text>b</text>", attributes: blue)
                + lyric("<text>a</text><elision>_</elision><text>b</text>", attributes: " number=\"3\" color=\"#FF0000\""))
            + note("F", lyrics: lyric("<text>a</text><elision> </elision><text>b</text>", attributes: red)
                + lyric("<text>a</text><elision smufl=\"lyricsHyphenBaseline\"/><text>b</text>", attributes: blue)
                + lyric("<text>a</text><elision smufl=\"lyricsTextRepeat\"/><text>b</text>", attributes: " number=\"3\" color=\"#FF0000\""))
        case .noteVisibility:
            note("C", lyrics: lyric("<text>shown</text>", attributes: red), attributes: " print-object=\"no\" print-lyric=\"yes\"")
            + note("D", lyrics: lyric("<text>hidden</text>", attributes: blue), attributes: " print-object=\"no\"")
            + note("E", lyrics: lyric("<text>shown</text>", attributes: red + " print-object=\"yes\""), attributes: " print-object=\"no\"")
            + note("F", lyrics: lyric("<text>hidden</text>", attributes: blue + " print-object=\"no\""), attributes: " print-lyric=\"yes\"")
        case .positioned:
            note("C", lyrics: lyric(
                "<text color=\"#FF0000\" font-family=\"serif\" font-size=\"9\" font-weight=\"bold\" font-style=\"italic\" underline=\"1\" overline=\"1\" line-through=\"1\" rotation=\"15\" letter-spacing=\"0.1\" xml:lang=\"ar\" dir=\"rtl\">سلام</text><extend type=\"start\" default-x=\"20\" relative-x=\"5\" default-y=\"-65\" relative-y=\"5\" color=\"#0000FF\"/>",
                attributes: red + " id=\"positioned-lyric\" justify=\"left\" default-x=\"5\" relative-x=\"2\" default-y=\"-50\" relative-y=\"-5\""))
            + note("D", lyrics: lyric("<extend type=\"stop\" default-x=\"10\" relative-x=\"2\" default-y=\"-60\" relative-y=\"-5\"/>", attributes: red))
            + note("E", lyrics: lyric("<text>word</text>", attributes: red))
            + note("F")
        case .scoped:
            note("C", lyrics: lyric("<syllabic>begin</syllabic><text>up</text>", attributes: red))
            + note("D", lyrics: lyric("<syllabic>end</syllabic><text>per</text>", attributes: red))
            + note("E") + note("F")
            + "<backup><duration>16</duration></backup>"
            + note("E", lyrics: lyric("<syllabic>begin</syllabic><text>voi</text>", attributes: red), voice: 2)
            + note("F", lyrics: lyric("<syllabic>end</syllabic><text>ce</text>", attributes: red), voice: 2)
            + note("G", voice: 2) + note("A", voice: 2)
        case .elisionBoundary:
            note("C", lyrics: lyric("<syllabic>begin</syllabic><text>pre</text>", attributes: red))
            + note("D", lyrics: lyric("<text>un</text><elision/><syllabic>end</syllabic><text>der</text>", attributes: red))
            + note("E", lyrics: lyric("<syllabic>begin</syllabic><text>some</text><elision/><text>thing</text>", attributes: red))
            + note("F", lyrics: lyric("<syllabic>end</syllabic><text>last</text>", attributes: red))
        case .orphaned:
            note("C", lyrics: lyric("<extend type=\"stop\"/>", attributes: blue))
            + note("D", lyrics: lyric("<extend type=\"continue\"/>", attributes: blue))
            + note("E", lyrics: lyric("<text>open</text><extend type=\"start\"/>", attributes: red))
            + note("F", lyrics: lyric("<text>end</text>", attributes: red))
        case .repeated:
            note("C", lyrics: lyric("<syllabic>begin</syllabic><text>re</text>", attributes: red + " time-only=\"1\""))
            + note("D", lyrics: lyric("<syllabic>end</syllabic><text>turn</text>", attributes: red + " time-only=\"1\""))
            + note("E", lyrics: lyric("<text>again</text>", attributes: blue + " time-only=\"2\""))
            + note("F", lyrics: lyric("<text>end</text>", attributes: blue + " time-only=\"2\""))
        }
        let attributes = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
        let bass = if self == .scoped {
            "<backup><duration>16</duration></backup>"
                + note("C", lyrics: lyric("<syllabic>begin</syllabic><text>lo</text>", attributes: red + " placement=\"above\""), staff: 2)
                + note("D", lyrics: lyric("<syllabic>end</syllabic><text>wer</text>", attributes: red + " placement=\"above\""), staff: 2)
                + note("E", staff: 2) + note("F", staff: 2)
        } else {
            "<backup><duration>16</duration></backup><note><rest measure=\"yes\"/><duration>16</duration><staff>2</staff></note>"
        }
        let leading = self == .repeated ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : ""
        let trailing = self == .repeated ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : ""
        var measures = [attributes + leading + body + bass + trailing]
        if self == .crossBoundary {
            measures.append("<print new-system=\"yes\"/>"
                + note("G", lyrics: lyric("<syllabic>end</syllabic><text>ing</text>", attributes: red)
                    + lyric("<extend type=\"stop\"/>", attributes: blue))
                + note("A") + note("B") + note("C") + bass)
        }
        let partList = "<part-list><score-part id=\"P1\"><part-name print-object=\"no\">Piano</part-name></score-part></part-list>"
        let content = measures.enumerated().map { index, measure in
            let body = timewise ? "<part id=\"P1\">\(measure)</part>" : measure
            return "<measure number=\"\(index + 1)\">\(body)</measure>"
        }.joined()
        if timewise {
            return "<score-timewise version=\"4.0\">\(defaults)\(partList)\(content)</score-timewise>"
        }
        return "<score-partwise version=\"4.0\">\(defaults)\(partList)<part id=\"P1\">\(content)</part></score-partwise>"
    }

    static func typographyVariants(timewise: Bool) -> [String: String] {
        let inherited = Self.verses.xml(visible: true, timewise: timewise)
        let unstyled = inherited.replacingOccurrences(of: "<lyric-font[^>]*/>|<lyric-language[^>]*/>",
            with: "", options: .regularExpression)
        let unrelatedWords = inherited.replacingOccurrences(of: "<lyric-font font-family=", with:
            "<word-font font-family=\"monospace\" font-size=\"40\" font-weight=\"bold\"/><lyric-font font-family=")
        var explicit = unstyled
        for text in ["one", "two", "three", "four"] {
            explicit = explicit.replacingOccurrences(of: "<text>\(text)</text>", with:
                "<text font-family=\"Menlo\" font-size=\"12\" xml:lang=\"en\">\(text)</text>")
        }
        explicit = explicit.replacingOccurrences(of: "<text font-weight=\"bold\">due", with:
            "<text font-family=\"serif\" font-size=\"16\" font-style=\"italic\" font-weight=\"bold\" xml:lang=\"it\">due")
        explicit = explicit.replacingOccurrences(of: "<text xml:lang=\"it\" font-style=\"normal\">tre", with:
            "<text font-family=\"serif\" font-size=\"16\" xml:lang=\"it\" font-style=\"normal\">tre")
        explicit = explicit.replacingOccurrences(of: "<text>quattro", with:
            "<text font-family=\"serif\" font-size=\"16\" font-style=\"italic\" xml:lang=\"it\">quattro")
        return ["inherited": inherited, "unstyled": unstyled, "explicit": explicit, "unrelated-words": unrelatedWords]
    }

    var usesBlue: Bool {
        [.verses, .melisma, .elision, .repeated, .legacy, .crossBoundary, .aliases, .glyphs, .positioned].contains(self)
    }
}

@MainActor
private func lyricSnapshot(_ xml: String) async throws -> (ScorePerformancePlan, NotationRasterInk, [Data]) {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let plan = makeTestScorePerformancePlan(from: performed)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: performed)
    let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1800, height: 900), lineSpacing: 16,
        projection: projection, overlay: .empty, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure),
        context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
    let sourceProjection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let sourceTimeline = try MusicXMLCoreMapping.attributeTimeline(score)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: sourceProjection,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: sourceTimeline, title: "Lyrics",
        composer: "", size: .init(width: 1100, height: 1500), maximumPages: 2)
    return (plan, try notationRasterInk(presentation), try pages.map { try #require($0.dataProvider?.data) as Data })
}

@MainActor
@Test(arguments: LyricFamilyFixture.allCases, [false, true])
private func writtenLyricsReachBothNativePresentationsWithoutChangingPianoPerformance(
    fixture: LyricFamilyFixture, timewise: Bool
) async throws {
    let visible = try await lyricSnapshot(fixture.xml(visible: true, timewise: timewise))
    let absent = try await lyricSnapshot(fixture.xml(visible: false, timewise: timewise))
    #expect(visible.0.noteEvents == absent.0.noteEvents)
    #expect(visible.1.hash != absent.1.hash)
    #expect(visible.1.red > 0)
    #expect((visible.1.blue > 0) == fixture.usesBlue)
    #expect(!visible.2.isEmpty && visible.2 != absent.2)
}

@MainActor
@Test(arguments: [false, true])
func lyricTypographyInheritsByVerseAndDoesNotBorrowWordFont(timewise: Bool) async throws {
    let xml = LyricFamilyFixture.typographyVariants(timewise: timewise)
    let inherited = try await lyricSnapshot(try #require(xml["inherited"]))
    let explicit = try await lyricSnapshot(try #require(xml["explicit"]))
    let unstyled = try await lyricSnapshot(try #require(xml["unstyled"]))
    let unrelated = try await lyricSnapshot(try #require(xml["unrelated-words"]))
    #expect(inherited.0.noteEvents == explicit.0.noteEvents)
    #expect(inherited.0.noteEvents == unstyled.0.noteEvents)
    #expect(inherited.0.noteEvents == unrelated.0.noteEvents)
    #expect(inherited.1.hash == explicit.1.hash)
    #expect(inherited.1.hash != unstyled.1.hash)
    #expect(inherited.1.hash == unrelated.1.hash)
    #expect(inherited.2 == explicit.2)
    #expect(inherited.2 != unstyled.2)
    #expect(inherited.2 == unrelated.2)
}

@MainActor
@Test(arguments: LyricFamilyFixture.allCases, [false, true])
private func lyricFactsAndPreparedGeometryRemainSourceOwned(fixture: LyricFamilyFixture, timewise: Bool) throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.xml(visible: true, timewise: timewise).utf8))
    let performed = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: performed), sourceScore: score, performedScore: performed)
    let sourceProjection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let paper = service.prepare(input: .init(projection: sourceProjection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        usesWrittenPrintLayout: true))
    let lyrics = prepared.lyrics
    let labels = lyrics.labels
    let connectors = lyrics.connectors
    let red: UInt32 = 0xFFFF0000, blue: UInt32 = 0xFF0000FF
    let sourceNotes = Dictionary(uniqueKeysWithValues: projection.sourceNotes.map { ($0.id, $0) })
    let facts = sourceProjection.sourceNotes.flatMap(\.appearance.lyrics)
    let nativeNotes = Dictionary(uniqueKeysWithValues: try score.notes.map { note in
        (MusicXMLCoreMapping.noteID(try #require(note.sourceID)), note)
    })
    let nativeFacts = score.notes.flatMap(\.appearance.lyrics)
    #expect(facts == nativeFacts.map(MusicXMLCoreMapping.lyric))
    #expect(!facts.isEmpty)
    for label in labels {
        let note = try #require(sourceNotes[label.owner.sourceID])
        let fact = note.appearance.lyrics[label.ordinal]
        #expect(fact.isPrinted(note: note.appearance, isNotePrinted: note.isPrintObjectVisible))
        #expect(!label.bounds.isEmpty)
        #expect(label.runs.allSatisfy { !$0.path.isEmpty })
    }
    for connector in connectors {
        #expect(connector.body.end.x > connector.body.start.x)
        #expect(connector.startOwner.sourceID.partID == connector.endOwner.sourceID.partID)
        #expect(connector.body.phase == 0)
        #expect(connector.ticks.lowerBound < connector.ticks.upperBound)
        switch connector.kind {
        case let .extend(width): #expect(abs(width - 0.15) < 0.000001)
        case let .hyphens(path, interval, first):
            #expect(!path.isEmpty)
            #expect(interval >= 1 && first > 0)
        }
    }
    switch fixture {
    case .syllables:
        #expect(labels.count == 4 && connectors.count == 2)
        #expect(Set(labels.map(\.point.y)).count == 1)
        #expect(connectors.allSatisfy { if case .hyphens = $0.kind { true } else { false } })
    case .verses:
        #expect(labels.count == 7 && connectors.isEmpty)
        let one = labels.filter { $0.verse.number == "1" }
        let two = labels.filter { $0.verse.number == "2" }
        #expect(one.count == 4 && two.count == 3)
        #expect(Set(one.map(\.point.y)).count == 1 && Set(two.map(\.point.y)).count == 1)
        let firstBottom = try #require(one.map { $0.point.y - $0.bounds.minY }.max())
        let secondTop = try #require(two.map { $0.point.y - $0.bounds.maxY }.min())
        #expect(firstBottom < secondTop)
    case .melisma:
        #expect(labels.count == 2 && connectors.count == 2)
        #expect(connectors.allSatisfy { $0.argb == blue })
        #expect(connectors.first?.endOwner == connectors.last?.startOwner)
        #expect(connectors.first?.body.end == connectors.last?.body.start)
    case .elision:
        #expect(labels.count == 2 && connectors.isEmpty)
        #expect(labels.first?.runs.map(\.argb) == [red, blue, red, red])
        #expect(nativeFacts.map { $0.components.map(\.kind) }.contains([.unsupported("humming")]))
        #expect(nativeFacts.map { $0.components.map(\.kind) }.contains([.unsupported("laughing"), .endLine, .endParagraph]))
    case .visibility:
        #expect(labels.count == 2 && connectors.isEmpty)
        #expect(labels.allSatisfy { $0.runs.allSatisfy { $0.argb == red } })
        let above = try #require(labels.last)
        #expect(abs(above.point.y + 6) < 0.000001)
        #expect(abs(above.bounds.maxX) < 0.000001)
    case .repeated:
        #expect(labels.count == 4 && connectors.count == 1)
        #expect(paper.lyrics.labels.count == 4)
        #expect(Set(labels.map(\.owner.occurrenceIndex)).count == 2)
        for label in labels {
            let measure = try #require(performed.measures.first {
                $0.occurrenceIndex == label.owner.occurrenceIndex && $0.partID == label.owner.sourceID.partID
            })
            let fact = try #require(sourceNotes[label.owner.sourceID]?.appearance.lyrics[label.ordinal])
            let pass = try #require(measure.repeatPass)
            #expect(fact.timeOnlyPasses == [pass])
        }
    case .legacy:
        #expect(labels.count == 3 && connectors.count == 3)
        let inferred = try #require(connectors.first { $0.argb == red })
        let lastNote = try #require(projection.sourceNotes.filter { $0.staff == 1 && !$0.isRest }
            .sorted { $0.writtenOnTick < $1.writtenOnTick }.dropFirst(2).first)
        #expect(inferred.endOwner.sourceID == lastNote.id)
        #expect(nativeNotes[inferred.endOwner.sourceID]?.appearance.lyrics.allSatisfy {
            $0.style.sourceAttributes.sourceValue(for: "number") != "1"
        } == true)
    case .legacyRest:
        #expect(labels.count == 2 && connectors.isEmpty)
    case .aliases:
        #expect(labels.count == 4 && connectors.count == 2)
        let chorus = labels.filter { $0.verse.number == "2" }
        #expect(chorus.count == 3 && Set(chorus.map(\.point.y)).count == 1)
        #expect(chorus.allSatisfy { $0.verse.name == "chorus" })
    case .glyphs:
        #expect(labels.count == 11 && connectors.isEmpty)
        let pairs = Dictionary(grouping: labels, by: \.tick).sorted { $0.key < $1.key }
        #expect(pairs.map { $0.value.count } == [3, 2, 3, 3])
        #expect(pairs.last?.value.first?.runs.count == 2)
        #expect(facts.contains { $0.components.contains { $0.kind == .elision && $0.text == " " } })
        var canonical = Set<String>()
        for label in labels {
            let fact = try #require(sourceNotes[label.owner.sourceID]?.appearance.lyrics[label.ordinal])
            let elision = try #require(fact.components.first { $0.kind == .elision })
            guard elision.text.isEmpty else { continue }
            let nativeFact = try #require(nativeNotes[label.owner.sourceID]?.appearance.lyrics[label.ordinal])
            let nativeElision = try #require(nativeFact.components.first { $0.kind == .elision })
            let name = nativeElision.style.sourceAttributes.sourceValue(for: "smufl") ?? "lyricsElision"
            let token = try #require(GrandStaffGlyphToken(rawValue: name))
            canonical.insert(name)
            #expect(label.runs.count == 3)
            let style = prepared.metrics.lyricAttributes(label.verse, local: elision.style)
            let size = prepared.metrics.wordFontRatio(style.fontSize, referenceEmStaffSpaces: 0.92)
            let expected = GrandStaffWrittenTextInk.measure(token.glyph, attributes: .init(), musicFont: true,
                referenceEmStaffSpaces: 0.92 * size)
            let actual = label.runs[1].path.boundingRect
            #expect(!expected.path.isEmpty)
            #expect(abs(actual.width - expected.path.boundingBoxOfPath.width) < 0.000001)
            #expect(abs(actual.height - expected.path.boundingBoxOfPath.height) < 0.000001)
        }
        #expect(canonical == ["lyricsElision", "lyricsElisionNarrow", "lyricsElisionWide",
                              "lyricsHyphenBaseline", "lyricsHyphenBaselineNonBreaking", "lyricsTextRepeat"])
        let textOverride = try #require(labels.first { $0.tick == pairs[2].key && $0.verse.number == "1" })
        let explicitText = try #require(labels.first { $0.tick == pairs[2].key && $0.verse.number == "3" })
        #expect(textOverride.runs[1].path == explicitText.runs[1].path)
    case .noteVisibility:
        #expect(labels.count == 2 && connectors.isEmpty)
        #expect(labels.allSatisfy { $0.runs.allSatisfy { $0.argb == red } })
    case .positioned:
        #expect(labels.count == 2 && connectors.count == 1)
        let label = try #require(labels.first)
        let connector = try #require(connectors.first)
        #expect(abs(label.point.y - 5.5) < 0.000001)
        #expect(abs(label.bounds.minX) < 0.000001)
        #expect(abs(connector.body.start.y - 6) < 0.000001)
        #expect(abs(connector.body.end.y - 6.5) < 0.000001)
        #expect(connector.argb == blue)
        let firstFact = try #require(facts.first)
        let nativeFirst = try #require(nativeFacts.first)
        #expect(nativeFirst.style.sourceAttributes.sourceValue(for: "id") == "positioned-lyric")
        let text = try #require(firstFact.components.first)
        #expect(text.text == "سلام")
        let nativeText = try #require(nativeFirst.components.first)
        #expect(nativeText.style.sourceAttributes.sourceValue(for: "dir") == "rtl" && nativeText.style.sourceAttributes.sourceValue(for: "xml:lang") == "ar")
        #expect(text.style == MusicXMLCoreMapping.style(nativeText.style))
        let width = 1000.0
        let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: width, scrollTick: 0)
        let positionedLabel = try #require(layout.lyrics.labels.first)
        let positionedConnector = try #require(layout.lyrics.connectors.first)
        func headLeft(_ id: ScoreNoteOccurrenceID) throws -> Double {
            let item = try #require(layout.items.first { $0.occurrenceID == id.description })
            let scale = prepared.metrics.glyphScale(size: item.noteSize)
            let bounds = try #require(item.noteheadBounds(metrics: prepared.metrics))
            return item.xPosition * width + scale * (item.noteheadXOffset * prepared.metrics.noteheadColumnWidth + bounds.minX)
        }
        let left = try headLeft(label.owner)
        let endLeft = try headLeft(connector.endOwner)
        #expect(abs(positionedLabel.point.x - left - 0.7) < 0.000001)
        #expect(abs(positionedConnector.body.start.x - left - 2.5) < 0.000001)
        #expect(abs(positionedConnector.body.end.x - endLeft - 1.2) < 0.000001)
    case .scoped:
        #expect(labels.count == 6 && connectors.count == 3)
        let upper = labels.filter { $0.staff == 1 }
        let lower = labels.filter { $0.staff == 2 }
        #expect(upper.count == 4 && lower.count == 2)
        #expect(Set(upper.map(\.point.y)).count == 2 && Set(lower.map(\.point.y)).count == 1)
        for connector in connectors {
            let a = try #require(sourceNotes[connector.startOwner.sourceID])
            let b = try #require(sourceNotes[connector.endOwner.sourceID])
            #expect(a.staff == b.staff && a.voice == b.voice)
        }
        #expect(lower.allSatisfy { $0.point.y - $0.bounds.minY < 0 })
    case .elisionBoundary:
        // An internal syllabic belongs only to that elided syllable, never
        // to an unspecified external boundary of the complete lyric.
        #expect(labels.count == 4 && connectors.isEmpty)
    case .orphaned:
        #expect(labels.count == 2 && connectors.isEmpty)
        #expect(facts.filter { $0.components.contains { if case .extend = $0.kind { true } else { false } } }.count == 3)
    case .crossBoundary:
        #expect(labels.count == 3 && connectors.count == 3)
        let boundary = try #require(score.measures.dropFirst().first?.startTick)
        let first = service.makeLayout(prepared: paper, overlay: .init(activeEventIDs: [], activeTickRange: 0..<boundary),
            viewportWidthStaffSpaces: 1000, scrollTick: Double(boundary) / 2)
        let last = try #require(score.measures.last?.endTick)
        let second = service.makeLayout(prepared: paper, overlay: .init(activeEventIDs: [], activeTickRange: boundary..<last),
            viewportWidthStaffSpaces: 1000, scrollTick: Double(boundary + last) / 2)
        #expect(first.lyrics.labels.count == 2 && second.lyrics.labels.count == 1)
        let crossing = paper.lyrics.connectors.filter { $0.ticks.lowerBound < boundary && $0.ticks.upperBound >= boundary }
        #expect(crossing.count == 2)
        for span in crossing {
            let a = try #require(first.lyrics.connectors.first { $0.startOwner == span.startOwner && $0.endOwner == span.endOwner && $0.argb == span.argb })
            let b = try #require(second.lyrics.connectors.first { $0.startOwner == span.startOwner && $0.endOwner == span.endOwner && $0.argb == span.argb })
            #expect(a.kind == span.kind && b.kind == span.kind)
            #expect(abs(a.body.end.x - a.body.start.x + a.body.phase - b.body.phase) < 0.000001)
            #expect(abs(b.body.end.x - b.body.start.x + b.body.phase - (span.body.end.x - span.body.start.x)) < 0.000001)
        }
    }
}
