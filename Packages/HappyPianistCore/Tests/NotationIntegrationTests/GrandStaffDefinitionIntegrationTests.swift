import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Foundation
import SwiftUI
import Testing

private enum StaffDefinitionCase: String, CaseIterable, Sendable {
    case noConnector, lineConnector, bracketConnector, squareConnector, styledBrace
    case zeroLines, oneLine, threeLines, sixLines
    case solid, dashed, dotted, wavy
    case cutaway, collapsed, staffHeight, independentNotationScale, cueStaff, ossiaStaff, editorialStaff, alternateStaff

    var symbol: String {
        switch self {
        case .noConnector: "<part-symbol>none</part-symbol>"
        case .lineConnector: "<part-symbol>line</part-symbol>"
        case .bracketConnector: "<part-symbol>bracket</part-symbol>"
        case .squareConnector: "<part-symbol>square</part-symbol>"
        case .styledBrace:
            "<part-symbol top-staff=\"1\" bottom-staff=\"2\" default-x=\"-12\" relative-x=\"3\" default-y=\"10\" relative-y=\"-2\" color=\"#FF0000\">brace</part-symbol>"
        default: ""
        }
    }

    var details: String {
        let content: String
        switch self {
        case .zeroLines: content = "<staff-lines>0</staff-lines>"
        case .oneLine: content = "<staff-lines>1</staff-lines>"
        case .threeLines: content = "<staff-lines>3</staff-lines>"
        case .sixLines: content = "<staff-lines>6</staff-lines>"
        case .solid, .dashed, .dotted, .wavy:
            content = "<staff-lines>5</staff-lines><line-detail line=\"2\" width=\"1.5\" line-type=\"\(rawValue)\" color=\"#FF0000\"/><line-detail line=\"4\" print-object=\"no\"/>"
        case .cutaway: return "<staff-details number=\"1\" print-object=\"no\" print-spacing=\"yes\"/>"
        case .collapsed: return "<staff-details number=\"1\" print-object=\"no\" print-spacing=\"no\"/>"
        case .staffHeight: content = "<staff-size scaling=\"100\">75</staff-size>"
        case .independentNotationScale: content = "<staff-size scaling=\"50\">100</staff-size>"
        case .cueStaff: content = "<staff-type>cue</staff-type><staff-size>70</staff-size>"
        case .ossiaStaff: content = "<staff-type>ossia</staff-type>"
        case .editorialStaff: content = "<staff-type>editorial</staff-type>"
        case .alternateStaff: content = "<staff-type>alternate</staff-type>"
        default: return ""
        }
        return "<staff-details number=\"1\">\(content)</staff-details>"
    }

    var hasRedInk: Bool {
        switch self {
        case .styledBrace, .solid, .dashed, .dotted, .wavy: true
        default: false
        }
    }
}

private func staffDefinitionSource(_ variant: StaffDefinitionCase?, timewise: Bool, repeated: Bool = false) throws -> MusicXMLScore {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let upper = "<note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>"
    let lower = "<note><pitch><step>F</step><octave>3</octave></pitch><duration>4</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>"
    let notes = String(repeating: upper, count: 4) + "<backup><duration>16</duration></backup>" + String(repeating: lower, count: 4)
    let prefix = "<divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves>"
    let clefs = "<clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef>"
    let first = "<attributes>\(prefix)\(variant?.symbol ?? "")\(clefs)\(variant?.details ?? "")</attributes>" + notes
    let restore = "<attributes><part-symbol>brace</part-symbol><staff-details number=\"1\" print-object=\"yes\" print-spacing=\"yes\"><staff-type>regular</staff-type><staff-lines>5</staff-lines><staff-size scaling=\"100\">100</staff-size></staff-details></attributes>"
    let measures = repeated
        ? ["<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + first,
           restore + notes + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>", restore + notes]
        : [first, notes, restore + notes]
    let body = measures.enumerated().map { index, content in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let xml = "<\(root) version=\"4.0\">\(header)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>"
    return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
}

@MainActor
@Test(arguments: StaffDefinitionCase.allCases, [false, true])
private func writtenStaffDefinitionsReachNativeInkWithoutChangingNoteEvents(
    variant: StaffDefinitionCase, timewise: Bool
) throws {
    try PianoNotationFont.register()
    let score = try staffDefinitionSource(variant, timewise: timewise)
    let control = try staffDefinitionSource(nil, timewise: timewise)
    let plan = makeTestScorePerformancePlan(from: score)
    let ordinaryPlan = makeTestScorePerformancePlan(from: control)
    if variant == .alternateStaff {
        #expect(score.notes.filter { $0.staffTypeToken == "alternate" }.count == 8)
        #expect(score.notes.filter { $0.staffTypeToken == "alternate" }.allSatisfy { !$0.isSoundingNote })
        #expect(plan.noteEvents.count == ordinaryPlan.noteEvents.count - 8)
    } else {
        #expect(plan.noteEvents == ordinaryPlan.noteEvents)
    }
    let styled = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let ordinary = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: ordinaryPlan, sourceScore: control, performedScore: control)
    #expect(styled.performedOccurrences.map(\.id) == ordinary.performedOccurrences.map(\.id))
    if variant != .alternateStaff {
        #expect(styled.performedOccurrences == ordinary.performedOccurrences)
    }
    #expect(styled != ordinary)
    let model = GrandStaffNotationPresentationViewModel()
    let tick = 2 * ScoreTimebase.ticksPerQuarter
    func presentation(_ score: MusicXMLScore, _ projection: ScoreNotationProjection) throws -> GrandStaffNotationPresentation {
        model.makePresentation(size: CGSize(width: 1100, height: 360), lineSpacing: 14,
            projection: projection, overlay: .empty, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: tick),
            focusedHand: nil, scrollTick: Double(tick))
    }
    let value = try presentation(score, styled)
    let controlValue = try presentation(control, ordinary)
    let geometry = value.viewportLayout.staffGeometry
    let frame = geometry.header
    let nativeTimeline = try MusicXMLStaffLayoutTimeline(measures: score.measures,
        attributes: score.writtenAttributes, notes: score.notes, defaultStaffNumbers: [1, 2])
    let firstMeasure = try #require(score.measures.first)
    let nativeDefinition = nativeTimeline.definition(measure: firstMeasure.sourceMeasureID,
        offset: tick - firstMeasure.startTick, staff: 1)
    #expect(frame.staff(1).definition == MusicXMLCoreMapping.staffDefinition(nativeDefinition))
    let defaultFrame = controlValue.viewportLayout.staffGeometry.header
    #expect(frame.staff(2).definition == defaultFrame.staff(2).definition)
    #expect(frame.staff(2).spacing == 14)
    switch variant {
    case .noConnector, .lineConnector, .bracketConnector, .squareConnector, .styledBrace:
        let expected = variant == .styledBrace ? "brace" :
            variant == .noConnector ? "none" : String(variant.rawValue.dropLast("Connector".count))
        #expect(frame.state.symbols.first?.kind.rawValue == expected)
    case .zeroLines, .oneLine, .threeLines, .sixLines:
        let expected = variant == .zeroLines ? 0 : variant == .oneLine ? 1 : variant == .threeLines ? 3 : 6
        #expect(frame.staff(1).lineCount == expected)
        #expect(abs(frame.staff(1).bottom - frame.staff(1).top - CGFloat(max(0, expected - 1)) * 14) < 0.000001)
        let ledgers = value.notationLayout.ledgerLines.filter { $0.staffNumber == 1 && $0.tick < 8 * ScoreTimebase.ticksPerQuarter }
        if expected == 1 { #expect(ledgers.contains { $0.staffStep == 2 }) }
        if expected == 0 { #expect(ledgers.isEmpty) }
    case .solid, .dashed, .dotted, .wavy:
        #expect(nativeDefinition.lineStyles[2]?.appearance.style.sourceAttributes.sourceValue(for: "line-type") == variant.rawValue)
        #expect(nativeDefinition.lineStyles[4]?.appearance.style.sourceAttributes.sourceValue(for: "print-object") == "no")
    case .cutaway, .collapsed:
        #expect(!frame.staff(1).definition.printsStaff)
        #expect(frame.staff(1).definition.occupiesSpace == (variant == .cutaway))
        #expect(frame.staff(2).top == (variant == .cutaway ? defaultFrame.staff(2).top : frame.staff(1).top))
        #expect(!value.notationLayout.items.contains { $0.staffNumber == 1 && $0.tick < 8 * ScoreTimebase.ticksPerQuarter })
    case .staffHeight:
        #expect(frame.staff(1).spacing == 10.5 && frame.staff(1).inkScale == 1)
    case .independentNotationScale:
        #expect(frame.staff(1).spacing == 14 && frame.staff(1).inkScale == 0.5)
    case .cueStaff, .ossiaStaff, .editorialStaff:
        #expect(abs(frame.staff(1).spacing - 9.8) < 0.001 && frame.staff(1).inkScale == 0.7)
    case .alternateStaff:
        #expect(frame.staff(1).definition.kind == .alternate)
        #expect(value.notationLayout.items.contains { $0.staffNumber == 1 })
    }
    let restored = geometry.frame(atTick: 8 * ScoreTimebase.ticksPerQuarter)
    #expect(restored.staff(1).lineCount == 5 && restored.staff(1).spacing == 14 && restored.staff(1).inkScale == 1)
    #expect(restored.staff(1).definition.printsStaff && restored.staff(1).definition.occupiesSpace)
    #expect(restored.state.symbols.first?.kind == .brace)
    for scheme in [ColorScheme.light, .dark] {
        let actual = try notationRasterInk(value, colorScheme: scheme)
        let baseline = try notationRasterInk(controlValue, colorScheme: scheme)
        // Alternate-staff copies intentionally use the same written geometry.
        if variant != .alternateStaff { #expect(actual.hash != baseline.hash) }
        if variant.hasRedInk {
            #expect(actual.redCoverage > 0 && baseline.redCoverage == 0)
        }
        print("STAFF_DEFINITION|\(variant.rawValue)|\(timewise)|\(scheme)|\(actual.redCoverage)|\(actual.hash)|\(baseline.hash)")
    }
}

@MainActor
@Test(arguments: [StaffDefinitionCase.collapsed, .threeLines, .staffHeight, .styledBrace, .alternateStaff], [false, true])
private func staffDefinitionsRestoreAcrossActualRepeatVisits(variant: StaffDefinitionCase, timewise: Bool) throws {
    let source = try staffDefinitionSource(variant, timewise: timewise, repeated: true)
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let expanded = result.score
    let plan = makeTestScorePerformancePlan(from: expanded)
    let projected = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let q = ScoreTimebase.ticksPerQuarter
    let first = projected.staffLayout.definition(staffNumber: 1, atTick: 0)
    let second = projected.staffLayout.definition(staffNumber: 1, atTick: 4 * q)
    #expect(first == projected.staffLayout.definition(staffNumber: 1, atTick: 8 * q))
    #expect(second == projected.staffLayout.definition(staffNumber: 1, atTick: 12 * q))
    #expect(second == projected.staffLayout.definition(staffNumber: 1, atTick: 16 * q))
    #expect(projected.staffLayout.symbols(atTick: 0) == projected.staffLayout.symbols(atTick: 8 * q))
    #expect(projected.staffLayout.symbols(atTick: 4 * q) == projected.staffLayout.symbols(atTick: 12 * q))
    if variant == .alternateStaff {
        #expect(expanded.notes.filter { $0.staffTypeToken == "alternate" }.count == 8)
        #expect(plan.noteEvents.count == expanded.notes.filter(\.isSoundingNote).count)
    }
}

/// The staff size and notation-size multiplier must not change the global
/// MusicXML tenths unit, even when the header uses measured local glyph ink.
@MainActor
@Test(arguments: ["clef", "key", "time"], [false, true])
func scaledStaffPreservesGlobalAttributeCoordinates(kind: String, timewise: Bool) throws {
    try PianoNotationFont.register()
    func render(_ scale: Int, x: Int, y: Int) throws -> (CGRect, CGFloat, CGFloat) {
        let style = "color=\"#FF0000\" relative-x=\"\(x)\" default-y=\"\(y)\""
        let key = "<key number=\"1\" \(kind == "key" ? style : "")><fifths>2</fifths></key>"
        let time = "<time number=\"1\" \(kind == "time" ? style : "")><beats>4</beats><beat-type>4</beat-type></time>"
        let clef = "<clef number=\"1\" \(kind == "clef" ? style : "")><sign>G</sign><line>2</line></clef>"
        let attributes = "<attributes><divisions>4</divisions>\(key)\(time)<staves>2</staves><part-symbol>none</part-symbol>\(clef)<clef number=\"2\"><sign>F</sign><line>4</line></clef><staff-details number=\"1\"><staff-size scaling=\"\(scale)\">75</staff-size></staff-details></attributes>"
        let note = "<note><pitch><step>G</step><octave>4</octave></pitch><duration>16</duration><voice>1</voice><type>whole</type><staff>1</staff></note>"
        let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
        let contents = attributes + note
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>"
        let xml = "<\(root) version=\"4.0\">\(header)\(body)</\(root)>"
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: CGSize(width: 1100, height: 400), lineSpacing: 14, projection: projection,
            overlay: .empty, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            context: .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: 0),
            focusedHand: nil, scrollTick: 0)
        let raster = try notationRasterInk(presentation)
        let box = try #require(raster.redBounds)
        return (box, presentation.viewportLayout.contextMinX, presentation.viewportLayout.canvasYOffset)
    }
    for scale in [50, 100, 150] {
        let base = try render(scale, x: 0, y: -20)
        let moved = try render(scale, x: 20, y: -30)
        let dx = moved.0.midX - moved.1 - (base.0.midX - base.1)
        // Compare in the engraving coordinate system. Expanding the canvas
        // for a tall clef may translate all ink to keep its top edge visible.
        let dy = moved.0.midY - moved.2 - (base.0.midY - base.2)
        #expect(abs(dx - 28) <= 1.1)
        #expect(abs(dy - 14) <= 1.1)
        print("STAFF_ATTRIBUTE_COORDINATES|\(kind)|\(timewise)|\(scale)|\(dx)|\(dy)")
    }
}
