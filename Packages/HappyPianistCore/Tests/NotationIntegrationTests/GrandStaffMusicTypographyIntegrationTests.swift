import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private enum MusicTypographyFixture: String, CaseIterable, Sendable {
    case medium, numeric, doubleStaff, cssLarge, localMedium
    case localPoints, localPointsDoubleStaff, missingFace, incompatibleFace, genericFace
    case bodyHead, componentOverride, extendedMedium, extendedLarge, extendedLocal

    var xmlDefaults: String {
        let millimeters = self == .doubleStaff || self == .localPointsDoubleStaff ? "25.4" : "12.7"
        let font: String = switch self {
        case .medium, .extendedMedium: "font-family=\"Bravura\" font-size=\"medium\""
        case .numeric, .doubleStaff: "font-family=\"Bravura\" font-size=\"54\""
        case .cssLarge, .localMedium, .localPoints, .localPointsDoubleStaff,
             .bodyHead, .componentOverride, .extendedLarge, .extendedLocal:
            "font-family=\"Bravura\" font-size=\"large\""
        case .missingFace: "font-family=\"MissingHappyPianistMusicFont, Helvetica, Bravura\" font-size=\"medium\""
        case .incompatibleFace: "font-family=\"Helvetica\" font-size=\"medium\""
        case .genericFace: "font-family=\"music, engraved\" font-size=\"medium\""
        }
        return """
        <defaults><scaling><millimeters>\(millimeters)</millimeters><tenths>40</tenths></scaling>
        <music-font \(font)/><word-font font-family="serif" font-size="medium"/>
        <lyric-font font-family="serif" font-size="medium"/></defaults>
        """
    }

    var localStyle: String {
        switch self {
        case .localMedium: " font-size=\"medium\""
        case .localPoints, .localPointsDoubleStaff: " font-size=\"36\""
        default: ""
        }
    }

    func xml(timewise: Bool) -> String {
        let style = localStyle
        let attributes = """
        <attributes><divisions>4</divisions><key\(style)><fifths>2</fifths></key>
        <time\(style)><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"\(style)><sign>G</sign><line>2</line></clef>
        <clef number="2"\(style)><sign>F</sign><line>4</line></clef></attributes>
        """
        let first = """
        \(attributes)
        <direction placement="above"><direction-type><words color="#0000FF">dolce</words></direction-type><staff>1</staff></direction>
        <direction placement="below"><direction-type><dynamics\(style) color="#FF0000"><ff/></dynamics></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><metronome\(style) color="#FF0000"><beat-unit>quarter</beat-unit><beat-unit-dot/><per-minute>80</per-minute></metronome></direction-type><staff>1</staff></direction>
        <direction placement="above"><direction-type><segno\(style) color="#FF0000"/></direction-type><staff>1</staff></direction>
        <note color="#FF0000"\(style)><pitch><step>C</step><alter>1</alter><octave>5</octave></pitch><duration>6</duration><voice>1</voice><type>quarter</type><dot\(style)/><accidental\(style) cautionary="yes">sharp</accidental><stem>up</stem><notehead\(style)>normal</notehead><staff>1</staff><notations><fermata\(style)>square</fermata><articulations><accent\(style) placement="above" default-y="65"/></articulations><ornaments><turn\(style)/><accidental-mark\(style)>flat</accidental-mark></ornaments><technical><fingering>3</fingering></technical></notations><lyric><text>do</text></lyric></note>
        <note color="#FF0000"\(style)><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type><stem>up</stem><staff>1</staff></note>
        <note color="#FF0000"\(style)><rest/><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <note color="#FF0000"\(style)><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        """
        let second = """
        <attributes><key\(style)><fifths>-2</fifths></key><time\(style)><beats>3</beats><beat-type>4</beat-type></time><clef number="1"\(style)><sign>C</sign><line>3</line></clef></attributes>
        <note color="#FF0000"\(style)><grace/><pitch><step>C</step><octave>5</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff></note>
        <note color="#FF0000"\(style)><pitch><step>B</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <note color="#FF0000"\(style)><cue/><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        <note color="#FF0000"\(style)><pitch><step>D</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type size="large">quarter</type><staff>1</staff></note>
        """
        var firstMeasure = first
        var following = [second]
        if self == .bodyHead || self == .componentOverride {
            firstMeasure = firstMeasure
                .replacingOccurrences(of: "<note color=\"#FF0000\"><pitch><step>C</step><alter>1", with: "<note color=\"#FF0000\" font-size=\"36\"><pitch><step>C</step><alter>1")
                .replacingOccurrences(of: "<notehead>normal</notehead>", with: "<notehead font-size=\"54\">normal</notehead>")
            if self == .componentOverride {
                firstMeasure = firstMeasure.replacingOccurrences(of: "<dot/>", with: "<dot font-size=\"18\"/>")
                    .replacingOccurrences(of: "<accidental cautionary=", with: "<accidental font-size=\"72\" cautionary=")
            }
        }
        if [.extendedMedium, .extendedLarge, .extendedLocal].contains(self) {
            let waveStart = "<notations><ornaments><wavy-line type=\"start\" number=\"1\" color=\"#FF0000\"/></ornaments></notations>"
            let waveStop = "<notations><ornaments><wavy-line type=\"stop\" number=\"1\"/></ornaments></notations>"
            firstMeasure = firstMeasure
                .replacingOccurrences(of: "<stem>up</stem><staff>1</staff></note>", with: "<stem>up</stem><staff>1</staff>\(waveStart)</note>")

            // The final E (not the intervening rest) closes the wave.
            if let end = firstMeasure.range(of: "</note>", options: .backwards) {
                firstMeasure.insert(contentsOf: waveStop, at: end.lowerBound)
            }
            firstMeasure = firstMeasure.replacingOccurrences(of: "</attributes>", with: "</attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>", options: [], range: firstMeasure.range(of: "</attributes>"))
            let local = self == .extendedLocal ? " font-size=\"medium\"" : ""
            following.append("""
            <attributes><measure-style number="1"\(local) color="#FF0000"><beat-repeat type="start" slashes="2" use-dots="yes"/></measure-style></attributes>
            <note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
            <note><pitch><step>D</step><octave>5</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
            <note><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
            <barline location="right"><repeat direction="backward"/></barline>
            """)
        }
        let measures = ([firstMeasure] + following).enumerated().map { index, measure in
            "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(measure)</part>" : measure) + "</measure>"
        }.joined()
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise ? measures : "<part id=\"P1\">\(measures)</part>"
        return "<\(root) version=\"4.0\">\(xmlDefaults)<part-list><score-part id=\"P1\"><part-name print-object=\"no\">Piano</part-name></score-part></part-list>\(body)</\(root)>"
    }
}

@MainActor
private struct MusicTypographySnapshot {
    let performance: ScorePerformancePlan
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paper: [Data]

    init(_ fixture: MusicTypographyFixture, timewise: Bool) async throws {
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(fixture.xml(timewise: timewise).utf8))
        performance = makeTestScorePerformancePlan(from: score)
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: performance, sourceScore: score, performedScore: score)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(score)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 2400, height: 1200), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation)
        paper = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline, title: "Music typography",
            composer: "", size: .init(width: 1200, height: 1500), maximumPages: 1).map {
                try #require($0.dataProvider?.data) as Data
            }
        #expect(!paper.isEmpty)
        #expect(raster.red > 0 && raster.blue > 0)
        #expect(presentation.viewportLayout.engravingMetrics.defaults == projection.printLayout.engraving)
    }

    func musicWidths() throws -> [String: Double] {
        let metrics = presentation.viewportLayout.engravingMetrics
        let header = presentation.viewportLayout.header
        let notation = presentation.notationLayout
        let clef = try #require(header.clefs[1])
        let key = try #require(header.keys[1])
        let keyGlyph = try #require(key.glyphs.first)
        let meter = try #require(header.meters[1])
        let note = try #require(notation.items.first { $0.displayedAccidental != nil })
        let head = try #require(note.noteheadBounds(metrics: metrics))
        let accidental = try #require(note.accidentalLayout)
        let dot = try #require(note.augmentationDots.first?.inkBounds(metrics: metrics))
        let rest = try #require(notation.rests.first)
        let restGlyph = try #require(rest.glyphToken)
        let restBounds = try #require(metrics.bounds(for: restGlyph))
        var result = [
            "clef": clef.ink.bounds.width * clef.scale,
            "key": keyGlyph.outline.boundingRect.width * key.fontScale,
            "meter": meter.bounds.width,
            "notehead": head.width * note.glyphScale(metrics: metrics),
            "accidental": accidental.bounds.width,
            "dot": dot.width,
            "rest": restBounds.width * rest.glyphScale(metrics: metrics),
        ]
        let marks: [(String, GrandStaffNotationMark.Kind)] = [("dynamic", .dynamic), ("symbol", .symbol), ("fermata", .fermata)]
        for (name, kind) in marks {
            let mark = try #require(notation.marks.first { $0.kind == kind })
            // Ordinary marks intentionally omit cached bounds in the default
            // appearance. Measure the same canonical glyph and scale as Canvas.
            if let ink = mark.pointInkBounds(metrics: metrics) {
                result[name] = ink.width
            } else {
                let token = try #require(mark.glyphToken, "Missing measured or canonical ink for \(name)")
                result[name] = try #require(metrics.bounds(for: token)).width * mark.ordinaryPointScale(metrics: metrics)
            }
        }
        let accent = try #require(notation.marks.first { if case .articulation = $0.kind { true } else { false } })
        result["articulation"] = try #require(accent.pointInkBounds(metrics: metrics)).width
        return result
    }

    func lyricWidth() throws -> Double {
        Double(try #require(presentation.notationLayout.lyrics.labels.first?.bounds.width))
    }

    func wordsWidth() throws -> Double {
        let word = try #require(presentation.notationLayout.marks.first { $0.kind == .text })
        return try #require(word.pointInk?.bounds.width)
    }
}

@MainActor
@Test(arguments: [false, true])
private func musicTypographyUsesPhysicalStaffUnitsAndExplicitOverride(timewise: Bool) async throws {
    let baseline = try await MusicTypographySnapshot(.medium, timewise: timewise)
    let numeric = try await MusicTypographySnapshot(.numeric, timewise: timewise)
    let doubleStaff = try await MusicTypographySnapshot(.doubleStaff, timewise: timewise)
    let large = try await MusicTypographySnapshot(.cssLarge, timewise: timewise)
    let local = try await MusicTypographySnapshot(.localMedium, timewise: timewise)
    let points = try await MusicTypographySnapshot(.localPoints, timewise: timewise)
    let doublePoints = try await MusicTypographySnapshot(.localPointsDoubleStaff, timewise: timewise)
    let widths = try baseline.musicWidths()
    #expect(widths.count == 11)
    let samples: [(MusicTypographySnapshot, MusicTypographySnapshot, Double)] = [
        (numeric, baseline, 1.5), (doubleStaff, numeric, 0.5),
        (large, baseline, 1.2), (local, baseline, 1),
        (doublePoints, points, 0.5),
    ]
    for (sample, reference, ratio) in samples {
        #expect(sample.performance.noteEvents == reference.performance.noteEvents)
        #expect(sample.performance.tempoEvents == reference.performance.tempoEvents)
        #expect(sample.performance.controllerEvents == reference.performance.controllerEvents)
        let actual = try sample.musicWidths()
        let expected = try reference.musicWidths()
        #expect(Set(actual.keys) == Set(expected.keys))
        for name in expected.keys.sorted() {
            let a = try #require(actual[name])
            let b = try #require(expected[name])
            #expect(b > 0 && abs(a / b - ratio) < 1e-6, "\(name) size ratio \(a / b), expected \(ratio)")
        }
        #expect(try sample.wordsWidth() == reference.wordsWidth())
        #expect(try sample.lyricWidth() == reference.lyricWidth())
        if ratio != 1 {
            #expect(sample.raster.hash != reference.raster.hash)
            #expect(sample.paper != reference.paper)
        }
    }
}

@MainActor
@Test(arguments: [MusicTypographyFixture.missingFace, .incompatibleFace, .genericFace], [false, true])
private func musicTypographyFallbackPreservesCanonicalNotation(fixture: MusicTypographyFixture, timewise: Bool) async throws {
    let baseline = try await MusicTypographySnapshot(.medium, timewise: timewise)
    let sample = try await MusicTypographySnapshot(fixture, timewise: timewise)
    #expect(sample.performance.noteEvents == baseline.performance.noteEvents)
    #expect(sample.presentation.viewportLayout.engravingMetrics.musicFontUsesFallback == (fixture != .missingFace))
    #expect(!baseline.presentation.viewportLayout.engravingMetrics.musicFontUsesFallback)
    #expect(try sample.musicWidths() == baseline.musicWidths())
    #expect(sample.raster.hash == baseline.raster.hash)
    #expect(sample.paper == baseline.paper)
}

@MainActor
@Test(arguments: [false, true])
private func componentTypographyResolvesIndependentHeadBodyAndRhythmSize(timewise: Bool) async throws {
    let baseline = try await MusicTypographySnapshot(.medium, timewise: timewise)
    let inherited = try await MusicTypographySnapshot(.cssLarge, timewise: timewise)
    let local = try await MusicTypographySnapshot(.bodyHead, timewise: timewise)
    let components = try await MusicTypographySnapshot(.componentOverride, timewise: timewise)

    for (sample, dotRatio, accidentalRatio) in [(local, 1.0, 1.0), (components, 0.5, 2.0)] {
        let metrics = sample.presentation.viewportLayout.engravingMetrics
        let notation = sample.presentation.notationLayout
        let note = try #require(notation.items.first { $0.displayedAccidental != nil })
        let chord = try #require(notation.chords.first { $0.itemIDs.contains(note.id) })
        #expect(abs(note.glyphScale(metrics: metrics) - 1.5) < 1e-8)
        #expect(abs(chord.glyphScale(metrics: metrics) - 1) < 1e-8)
        let dot = try #require(note.augmentationDots.first)
        let accidental = try #require(note.accidentalLayout)
        #expect(abs(dot.scale - dotRatio) < 1e-8)
        #expect(abs(accidental.scale - accidentalRatio) < 1e-8)
        #expect(dot.hasWrittenGeometry && accidental.hasWrittenGeometry)
        #expect(sample.performance.noteEvents == baseline.performance.noteEvents)
        #expect(sample.performance.tempoEvents == baseline.performance.tempoEvents)
        #expect(sample.performance.controllerEvents == baseline.performance.controllerEvents)
        #expect(sample.raster.hash != inherited.raster.hash && sample.paper != inherited.paper)
    }
    #expect(components.raster.hash != local.raster.hash && components.paper != local.paper)
    let metrics = inherited.presentation.viewportLayout.engravingMetrics
    for size in [ScoreNoteSize.cue, .grace, .large] {
        let notes = inherited.presentation.notationLayout.items.filter { $0.noteSize == size }
        #expect(!notes.isEmpty, "Missing fixture for \(size)")
        for note in notes {
            #expect(abs(note.glyphScale(metrics: metrics) - metrics.noteSizeRatio(size) * 1.2) < 1e-8)
        }
    }
}

@MainActor
@Test(arguments: [false, true])
private func musicTypographyReachesExtendedNotationInk(timewise: Bool) async throws {
    let plain = try await MusicTypographySnapshot(.extendedMedium, timewise: timewise)
    let large = try await MusicTypographySnapshot(.extendedLarge, timewise: timewise)
    let local = try await MusicTypographySnapshot(.extendedLocal, timewise: timewise)
    func measure(_ sample: MusicTypographySnapshot) throws -> (Double, Double, Double) {
        let layout = sample.presentation.notationLayout
        let wave = try #require(layout.noteLines.first?.wave)
        let repeatBarline = try #require(layout.barlines.first { $0.appearance.forward || $0.appearance.backward })
        let symbol = try #require(layout.measureStyles.first?.symbol)
        return (wave.fontScale, repeatBarline.appearance.repeatDotFontRatio, symbol.bounds.width)
    }
    let a = try measure(plain), b = try measure(large), c = try measure(local)
    #expect(a.0 == 1 && a.1 == 1 && a.2 > 0)
    #expect(abs(b.0 - 1.2) < 1e-8 && abs(b.1 - 1.2) < 1e-8)
    // CoreText outlines are transformed into native paths; allow their
    // floating-point coordinate precision, not a visible layout tolerance.
    #expect(abs(b.2 / a.2 - 1.2) < 1e-6)
    #expect(abs(c.0 - 1.2) < 1e-8 && abs(c.1 - 1.2) < 1e-8)
    #expect(abs(c.2 / a.2 - 1) < 1e-6)
    for sample in [large, local] {
        #expect(sample.performance.noteEvents == plain.performance.noteEvents)
        #expect(sample.performance.tempoEvents == plain.performance.tempoEvents)
        #expect(sample.performance.controllerEvents == plain.performance.controllerEvents)
        #expect(sample.raster.hash != plain.raster.hash && sample.paper != plain.paper)
    }
}
