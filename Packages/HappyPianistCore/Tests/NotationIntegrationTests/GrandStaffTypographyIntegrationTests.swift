import CoreGraphics
import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private enum WrittenTypographyRole: String, CaseIterable, Sendable {
    case words, rehearsal, dynamicText, metronome, unmeasuredMeter, supplementalClef
    case fingering, glissando, tuplet, multipleRest, musicOnly
    case inlineMeter, inlineClef, noteheadText, ending, measureRepeat, partLabel, measureNumber, dynamicMusic

    var paperOnly: Bool { self == .partLabel || self == .measureNumber }
    var musicOnly: Bool { self == .musicOnly || self == .dynamicMusic }

    func mixedXML(styled: Bool, timewise: Bool) -> String {
        let defaults = styled ? "<word-font font-family=\"Menlo\" font-size=\"12\" font-style=\"italic\"/>" : ""
        let source = xml(defaults: defaults, timewise: timewise)
        switch self {
        case .fingering:
            let a = styled ? " color=\"#FF0000\"" : ""
            let b = styled ? " font-family=\"serif\" font-style=\"normal\" font-weight=\"bold\" font-size=\"18\" color=\"#0000FF\"" : ""
            return source.replacingOccurrences(of: "<fingering>3</fingering>",
                with: "<fingering\(a)>1</fingering><fingering substitution=\"yes\"\(b)>2</fingering>")
        case .tuplet:
            let number = styled ? " font-size=\"36\" color=\"#FF0000\"" : ""
            let unit = styled ? " font-size=\"12\" color=\"#0000FF\"" : ""
            let dot = styled ? " color=\"#008000\"" : ""
            return source
                .replacingOccurrences(of: "show-number=\"actual\"", with: "placement=\"above\" show-number=\"both\" show-type=\"both\"")
                .replacingOccurrences(of: "<tuplet-number>3</tuplet-number></tuplet-actual>",
                    with: "<tuplet-number\(number)>3</tuplet-number><tuplet-type\(unit)>eighth</tuplet-type><tuplet-dot\(dot)/></tuplet-actual><tuplet-normal><tuplet-number>2</tuplet-number><tuplet-type>quarter</tuplet-type></tuplet-normal>")
                .replacingOccurrences(of: "<octave>4</octave>", with: "<octave>6</octave>")
        default: return source
        }
    }

    func xml(defaults: String = "", local: String = "", millimeters: Double = 7,
             timewise: Bool) -> String {
        let time = self == .unmeasuredMeter
            ? "<time\(local)><senza-misura>X</senza-misura></time>"
            : "<time><beats>4</beats><beat-type>4</beat-type></time>"
        let clef = self == .supplementalClef
            ? "<clef\(local)><sign>G</sign><line>2</line><clef-octave-change>3</clef-octave-change></clef>"
            : "<clef><sign>G</sign><line>2</line></clef>"
        let measureStyle = self == .multipleRest
            ? "<measure-style\(local)><multiple-rest>2</multiple-rest></measure-style>" : ""
        let attributes = "<attributes><divisions>\(self == .tuplet ? 12 : 4)</divisions>\(time)\(clef)\(measureStyle)</attributes>"
        let direction: String = switch self {
        case .words:
            "<words enclosure=\"rectangle\"\(local)>dolce</words>"
        case .rehearsal:
            "<rehearsal\(local)>A</rehearsal>"
        case .dynamicText:
            "<dynamics\(local)><other-dynamics>subito</other-dynamics></dynamics>"
        case .metronome:
            "<metronome\(local)><beat-unit>quarter</beat-unit><per-minute>88</per-minute></metronome>"
        case .dynamicMusic:
            "<dynamics><ff/></dynamics>"
        default: ""
        }
        let mark = direction.isEmpty ? "" : "<direction placement=\"above\"><direction-type>\(direction)</direction-type></direction>"
        func note(_ step: String, notation: String = "", duration: Int? = nil,
                  type: String = "quarter", modification: String = "", appearance: String = "") -> String {
            let notations = notation.isEmpty ? "" : "<notations>\(notation)</notations>"
            return "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>\(duration ?? (self == .tuplet ? 12 : 4))</duration><type>\(type)</type>\(modification)\(appearance)\(notations)</note>"
        }
        let notes: String
        switch self {
        case .multipleRest:
            notes = "<note><rest measure=\"yes\"/><duration>16</duration></note>"
        case .fingering:
            notes = note("C", notation: "<technical><fingering\(local)>3</fingering></technical>") + note("D") + note("E") + note("F")
        case .glissando:
            notes = note("C", notation: "<glissando type=\"start\" number=\"1\"\(local)>gliss.</glissando>")
                + note("G", notation: "<glissando type=\"stop\" number=\"1\"/>") + note("E") + note("F")
        case .tuplet:
            let modification = "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>eighth</normal-type></time-modification>"
            notes = note("C", notation: "<tuplet type=\"start\" bracket=\"yes\" show-number=\"actual\"><tuplet-actual><tuplet-number\(local)>3</tuplet-number></tuplet-actual></tuplet>", duration: 4, type: "eighth", modification: modification)
                + note("D", duration: 4, type: "eighth", modification: modification)
                + note("E", notation: "<tuplet type=\"stop\"/>", duration: 4, type: "eighth", modification: modification)
                + note("F") + note("G") + note("A")
        case .noteheadText:
            let label = "<notehead>normal</notehead><notehead-text><display-text\(local)>C4</display-text><accidental-text>sharp</accidental-text></notehead-text>"
            notes = note("C", appearance: label) + note("D") + note("E") + note("F")
        default:
            notes = note("C") + note("D") + note("E") + note("F")
        }
        let second = self == .multipleRest ? notes : note("G") + note("A") + note("B") + note("C")
        var firstPrint = ""
        var firstBoundary = ""
        var secondAttributes = ""
        var secondBoundary = ""
        if self == .measureNumber {
            firstPrint = "<print><measure-numbering\(local)>measure</measure-numbering></print>"
        }
        if self == .ending {
            firstBoundary = "<barline location=\"left\"><ending number=\"1\" type=\"start\"\(local)>Prima</ending></barline>"
            secondBoundary = "<barline location=\"right\"><ending number=\"1\" type=\"stop\"/></barline>"
        }
        if self == .inlineMeter {
            secondAttributes = "<attributes><time\(local)><senza-misura>X</senza-misura></time></attributes>"
        }
        if self == .inlineClef {
            secondAttributes = "<attributes><clef\(local)><sign>G</sign><line>2</line><clef-octave-change>3</clef-octave-change></clef></attributes>"
        }
        var measures = [firstPrint + attributes + firstBoundary + mark + notes, secondAttributes + second + secondBoundary]
        if self == .measureRepeat {
            measures += ["<attributes><measure-style\(local)><measure-repeat type=\"start\">2</measure-repeat></measure-style></attributes>" + notes, second]
        }
        let partName = self == .partLabel
            ? "<part-name>Piano</part-name><part-name-display><display-text\(local)>Piano</display-text><accidental-text>flat</accidental-text></part-name-display>"
            : "<part-name print-object=\"no\">Piano</part-name>"
        let header = "<defaults><scaling><millimeters>\(millimeters)</millimeters><tenths>40</tenths></scaling>\(defaults)</defaults><part-list><score-part id=\"P1\">\(partName)</score-part></part-list>"
        let body = measures.enumerated().map { index, measure in
            "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(measure)</part>" : measure) + "</measure>"
        }.joined()
        let root = timewise ? "score-timewise" : "score-partwise"
        return "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    }
}

@MainActor
private func typographyPresentation(_ xml: String) throws -> (ScorePerformancePlan, GrandStaffNotationPresentation, NotationRasterInk) {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let timeline = try MusicXMLCoreMapping.attributeTimeline(score)
    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1800, height: 900), lineSpacing: 16,
        projection: projection, overlay: .empty, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
    return (plan, presentation, try notationRasterInk(presentation))
}

@MainActor
private func typographyPaper(_ xml: String) async throws -> [Data] {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let timeline = try MusicXMLCoreMapping.attributeTimeline(score)
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline, title: "Typography",
        composer: "", size: .init(width: 1100, height: 1500), maximumPages: 2)
    return try pages.map { try #require($0.dataProvider?.data) as Data }
}

@MainActor
@Test(arguments: WrittenTypographyRole.allCases, [false, true])
private func wordTypographyInheritsByWrittenRoleWithoutRestylingMusic(
    role: WrittenTypographyRole, timewise: Bool
) async throws {
    let style = " font-family=\"Menlo\" font-style=\"italic\" font-weight=\"bold\""
    let plainXML = role.xml(timewise: timewise)
    let inheritedXML = role.xml(defaults: "<word-font\(style)/>", timewise: timewise)
    let explicitXML = role.xml(local: style, timewise: timewise)
    let plain = try typographyPresentation(plainXML)
    let inherited = try typographyPresentation(inheritedXML)
    let explicit = try typographyPresentation(explicitXML)
    #expect(inherited.0.noteEvents == plain.0.noteEvents)
    #expect(explicit.0.noteEvents == plain.0.noteEvents)
    if role.musicOnly || role.paperOnly {
        #expect(inherited.2.hash == plain.2.hash)
        #expect(explicit.2.hash == plain.2.hash)
    } else {
        #expect(inherited.2.hash != plain.2.hash, "The written text role must inherit the score-wide font: \(role.rawValue)")
        #expect(explicit.2.hash != plain.2.hash, "Local written font must reach the same native ink: \(role.rawValue)")
        #expect(explicit.2.hash == inherited.2.hash, "Equivalent local and inherited font declarations must produce the same native ink: \(role.rawValue)")
    }
    let plainPaper = try await typographyPaper(plainXML)
    let inheritedPaper = try await typographyPaper(inheritedXML)
    let explicitPaper = try await typographyPaper(explicitXML)
    #expect(!plainPaper.isEmpty)
    #expect(plainPaper.count == inheritedPaper.count && plainPaper.count == explicitPaper.count)
    #expect(inheritedPaper == explicitPaper, "Local and inherited styles must agree on paper: \(role.rawValue)")
    #expect((plainPaper == inheritedPaper) == role.musicOnly, "The written role must affect only its real paper ink: \(role.rawValue)")
}

@MainActor
@Test(arguments: [false, true])
func boxedWordFontInheritanceAndPhysicalSizeUseTheSameMeasuredInk(timewise: Bool) throws {
    let role = WrittenTypographyRole.words
    let inherited = try typographyPresentation(role.xml(defaults: "<word-font font-size=\"18\"/>", timewise: timewise))
    let explicit = try typographyPresentation(role.xml(local: " font-size=\"18\"", timewise: timewise))
    let overridden = try typographyPresentation(role.xml(defaults: "<word-font font-size=\"9\"/>",
        local: " font-size=\"18\"", timewise: timewise))
    let doubleStaff = try typographyPresentation(role.xml(local: " font-size=\"18\"",
        millimeters: 14, timewise: timewise))
    func bounds(_ value: GrandStaffNotationPresentation) throws -> GrandStaffGlyphBounds {
        try #require(value.notationLayout.marks.first { $0.kind == .text }?.pointInk?.bounds)
    }
    let a = try bounds(inherited.1), b = try bounds(explicit.1)
    let c = try bounds(overridden.1), d = try bounds(doubleStaff.1)
    #expect(a == b, "Inherited and explicit font size must include the same enclosure geometry")
    #expect(b == c)
    #expect(inherited.2.hash == explicit.2.hash)
    #expect(explicit.2.hash == overridden.2.hash)
    #expect(abs(b.width / d.width - 2) < 1e-6)
    #expect(abs(b.height / d.height - 2) < 1e-6)
    #expect(inherited.0.noteEvents == explicit.0.noteEvents)
    #expect(doubleStaff.0.noteEvents == explicit.0.noteEvents)
}

@MainActor
@Test(arguments: WrittenTypographyRole.allCases, [false, true])
private func writtenRolesUseTheSameCascadeAndNamedFacesOnBothSurfaces(
    role: WrittenTypographyRole, timewise: Bool
) async throws {
    func xml(_ families: String, traits: String = #" font-style="normal" font-weight="normal""#) -> String {
        role.xml(local: #" font-family="\#(families)"\#(traits)"#, timewise: timewise)
    }
    let families = "ZapfDingbatsITC, Menlo-Regular, Times New Roman"
    let expected = xml(families)
    let authored = xml("ZapfDingbatsITC, MissingFontForNotationTest, Menlo Bold Italic, Times New Roman")
    let reordered = xml("ZapfDingbatsITC, Times New Roman, Menlo-Regular")
    let reference = try typographyPresentation(expected)
    let actual = try typographyPresentation(authored)
    let alternate = try typographyPresentation(reordered)
    for rendition in [actual.0, alternate.0] {
        #expect(rendition.noteEvents == reference.0.noteEvents)
        #expect(rendition.tempoEvents == reference.0.tempoEvents)
        #expect(rendition.controllerEvents == reference.0.controllerEvents)
        #expect(rendition.physicalKeyPlan == reference.0.physicalKeyPlan)
    }
    #expect(actual.2.hash == reference.2.hash)
    #expect((alternate.2.hash == reference.2.hash) == (role.musicOnly || role.paperOnly))

    let referencePaper = try await typographyPaper(expected)
    let authoredPaper = try await typographyPaper(authored)
    let alternatePaper = try await typographyPaper(reordered)
    #expect(!referencePaper.isEmpty)
    #expect(referencePaper == authoredPaper)
    #expect((referencePaper == alternatePaper) == role.musicOnly)

    if [.dynamicText, .tuplet, .multipleRest, .ending, .measureRepeat].contains(role) {
        let unstyled = xml(families, traits: "")
        let defaultPresentation = try typographyPresentation(unstyled)
        let defaultPaper = try await typographyPaper(unstyled)
        #expect(defaultPresentation.2.hash != reference.2.hash)
        #expect(defaultPaper != referencePaper)
    }
}

@MainActor
@Test(arguments: [WrittenTypographyRole.words, .fingering], [false, true])
private func genericTextFontTypographyUsesTheSameNativeInkOnBothSurfaces(
    role: WrittenTypographyRole, timewise: Bool
) async throws {
    let cases: [(String, String?)] = [
        ("text", nil), ("serif", "Times New Roman"), ("sans-serif", "Helvetica"), ("monospace", "Menlo"),
        ("cursive", "Snell Roundhand"), ("fantasy", "Chalkduster")
    ]
    func font(_ families: String) -> String { #" font-family="\#(families)""# }
    for (generic, face) in cases {
        let alternate = generic == "monospace" ? "Helvetica" : "Menlo"
        let families = "MissingFontForNotationTest, \(generic), \(alternate)"
        let explicit = role.xml(local: font(families), timewise: timewise)
        let inherited = role.xml(defaults: "<word-font\(font(families))/>", timewise: timewise)
        let expected = role.xml(local: face.map(font) ?? "", timewise: timewise)
        let fallback = role.xml(local: font(alternate), timewise: timewise)
        let reference = try typographyPresentation(expected)
        for candidate in [explicit, inherited] {
            let actual = try typographyPresentation(candidate)
            #expect(actual.0.noteEvents == reference.0.noteEvents)
            #expect(actual.0.tempoEvents == reference.0.tempoEvents)
            #expect(actual.0.controllerEvents == reference.0.controllerEvents)
            #expect(actual.0.physicalKeyPlan == reference.0.physicalKeyPlan)
            #expect(actual.2.hash == reference.2.hash, "\(generic)")
        }
        let otherwise = try typographyPresentation(fallback)
        #expect(otherwise.2.hash != reference.2.hash, "\(generic)")

        let referencePaper = try await typographyPaper(expected)
        let localPaper = try await typographyPaper(explicit)
        let inheritedPaper = try await typographyPaper(inherited)
        let fallbackPaper = try await typographyPaper(fallback)
        #expect(!referencePaper.isEmpty)
        #expect(localPaper == referencePaper && inheritedPaper == referencePaper, "\(generic)")
        #expect(fallbackPaper != referencePaper, "\(generic)")
    }
}


@MainActor
@Test(arguments: [WrittenTypographyRole.fingering, .tuplet], [false, true])
private func mixedNotationTypographyPreservesIndividualRunsAndVisibleInk(
    role: WrittenTypographyRole, timewise: Bool
) async throws {
    let styled = role.mixedXML(styled: true, timewise: timewise)
    let control = role.mixedXML(styled: false, timewise: timewise)
    let a = try typographyPresentation(styled)
    let b = try typographyPresentation(control)
    #expect(a.0.noteEvents == b.0.noteEvents)
    #expect(a.2.hash != b.2.hash)
    #expect(a.2.red > 0 && a.2.blue > 0)
    let redBounds = try #require(a.2.redBounds)
    #expect(redBounds.minY > 0)
    #expect(redBounds.maxY < ceil(a.1.viewportLayout.requiredHeight))
    if role == .fingering {
        let mark = try #require(a.1.notationLayout.marks.first { $0.kind == .fingering })
        #expect(mark.text == "1–2")
        let ink = try #require(mark.pointInk)
        #expect(ink.coloredRuns.map(\.argb) == [0xFFFF0000, 0xFF0000FF])
        #expect(ink.coloredRuns[1].path.boundingRect.height > ink.coloredRuns[0].path.boundingRect.height)
    } else {
        let tuplet = try #require(a.1.notationLayout.tuplets.first)
        let label = try #require(tuplet.display.label)
        #expect(tuplet.display.actual.number == 3)
        #expect(tuplet.display.actual.dotCount == 1)
        #expect(tuplet.display.normal.number == 2)
        #expect(label.runs.map(\.argb) == [0xFFFF0000, 0xFF0000FF, 0xFF008000, nil, nil, nil])
        let reference = try #require(b.1.notationLayout.tuplets.first?.display.label)
        #expect(label.bounds.height > reference.bounds.height)
    }
    let styledPaper = try await typographyPaper(styled)
    let controlPaper = try await typographyPaper(control)
    #expect(!styledPaper.isEmpty && styledPaper != controlPaper)
}
