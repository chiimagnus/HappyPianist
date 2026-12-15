import Foundation
import CoreText
import MusicCore
import MusicXML
import Testing
@testable import ScorePreparation
@testable import PianoNotation

private func groupProductDocument(boundaries: [String], counts: [Int] = [1, 1], ids: [String] = ["R", "L"], timewise: Bool,
                                  defaults: String = "", measures: Int = 2,
                                  meters: [String] = Array(repeating: "<time><beats>4</beats><beat-type>4</beat-type></time>", count: 2),
                                  noteColors: [String] = ["#0000FF"],
                                  extra: (String, Int) -> String = { _, _ in "" }) -> String {
    let list = ids.enumerated().map { index, id in
        let name = id == "R" ? "Piano Right" : id == "L" ? "Piano Left" : "Other"
        return boundaries[index] + "<score-part id=\"\(id)\"><part-name print-object=\"no\">\(name)</part-name></score-part>"
    }.joined() + boundaries[ids.count]
    func content(_ part: Int, _ measure: Int) -> String {
        let id = ids[part]
        let count = counts[part]
        let clefs = (1...count).map {
            "<clef number=\"\($0)\"><sign>\($0 == 1 && part == 0 ? "G" : "F")</sign><line>\($0 == 1 && part == 0 ? 2 : 4)</line></clef>"
        }.joined()
        let attributes = measure == 0
            ? "<attributes><divisions>1</divisions>\(meters[part])<staves>\(count)</staves><part-symbol>none</part-symbol>\(clefs)</attributes>"
            : ""
        let notes = (1...count).map { staff in
            (staff == 1 ? "" : "<backup><duration>4</duration></backup>")
                + "<note color=\"\(noteColors[min(measure, noteColors.count - 1)])\"><pitch><step>C</step><octave>\(part == 0 && staff == 1 ? 5 : 3)</octave></pitch><duration>4</duration><voice>\(staff)</voice><type>whole</type><staff>\(staff)</staff></note>"
        }.joined()
        return (measure == 1 ? "<print new-system=\"yes\"/>" : "") + attributes + extra(id, measure) + notes
    }
    let body: String
    if timewise {
        body = (0..<measures).map { measure in
            "<measure number=\"\(measure + 1)\">" + ids.enumerated().map { part, id in
                "<part id=\"\(id)\">\(content(part, measure))</part>"
            }.joined() + "</measure>"
        }.joined()
    } else {
        body = ids.enumerated().map { part, id in
            "<part id=\"\(id)\">" + (0..<measures).map { "<measure number=\"\($0 + 1)\">\(content(part, $0))</measure>" }.joined() + "</part>"
        }.joined()
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    return "<\(root) version=\"4.0\">\(defaults)<part-list>\(list)</part-list>\(body)</\(root)>"
}

private func groupStart(_ number: String, _ children: String) -> String {
    "<part-group type=\"start\" number=\"\(number)\">\(children)</part-group>"
}
private func groupStop(_ number: String) -> String { "<part-group type=\"stop\" number=\"\(number)\"/>" }

@MainActor @Test(arguments: [false, true])
private func partGroupMixedNameRunsShareTextSizeAndBaseline(timewise: Bool) async throws {
    let key = "display" + (timewise ? "-timewise" : "-partwise")
    let xml = try #require(PartGroupOriginals.inputs[key]?.xml)
    let value = try await PartGroupSnapshot(xml: xml, name: "mixed-name-\(timewise)")
    let label = try #require(value.presentation.viewportLayout.header.groups.entries.first?.name)
    #expect(label.runs.count == 2)
    let word = label.runs[0].ink, accidental = label.runs[1].ink
    let font = CTFontCreateWithName("Bravura" as CFString, 32, nil)
    var character = UniChar(0xE260), glyph = CGGlyph()
    #expect(CTFontGetGlyphsForCharacters(font, &character, &glyph, 1))
    let outline = try #require(CTFontCreatePathForGlyph(font, glyph, nil))
    let expectedHeight = outline.boundingBoxOfPath.height / 32 * 0.85
    #expect(abs(accidental.path.boundingBoxOfPath.height - expectedHeight) < 1e-9)
    #expect(abs(accidental.alignmentPoint.y - word.alignmentPoint.y) < 1e-9)
}

@MainActor @Test(arguments: [false, true])
private func partGroupSingleVisibleStaffDoesNotReserveUndrawnConnectors(timewise: Bool) async throws {
    let boundaries = [groupStart("outer", "<group-symbol>square</group-symbol>") + groupStart("inner", "<group-symbol>bracket</group-symbol>"),
                      groupStop("inner"), groupStop("outer")]
    let xml = groupProductDocument(boundaries: boundaries, timewise: timewise)
    let actual = try await PartGroupSnapshot(xml: xml, name: "single-visible-\(timewise)",
        selectedPartIDs: ["R"], expectedMembers: [["R", "L"], ["R"]])
    let control = try await PartGroupSnapshot(xml: groupProductDocument(boundaries: ["", "", ""], timewise: timewise),
        name: "single-visible-control-\(timewise)", selectedPartIDs: ["R"], expectedMembers: [])
    actual.compareSound(control)
    #expect(actual.presentation.viewportLayout.header.groups.entries.isEmpty)
    #expect(actual.presentation.viewportLayout.header.leading == control.presentation.viewportLayout.header.leading)
    #expect(actual.scroll.hash == control.scroll.hash)
    #expect(actual.paperHash == control.paperHash)
}

@MainActor @Test(arguments: [false, true])
private func partGroupShiftedSymbolsUseTheirActualVerticalOccupancy(timewise: Bool) async throws {
    let first = groupStart("upper", "<group-symbol default-y=\"-160\" color=\"#FF0000\">square</group-symbol>")
    let second = groupStart("lower", "<group-symbol color=\"#0000FF\">square</group-symbol>")
    let xml = groupProductDocument(boundaries: [first, groupStop("upper") + second, groupStop("lower")],
        counts: [2, 2], timewise: timewise)
    let value = try await PartGroupSnapshot(xml: xml, name: "shifted-symbols-\(timewise)", expectedMembers: [["R"], ["L"]])
    let entries = value.presentation.viewportLayout.header.groups.entries
    #expect(entries.count == 2)
    #expect(entries[0].automaticX != entries[1].automaticX)
    #expect(value.scroll.red > 0 && value.paperRed > 0)
}

@MainActor @Test(arguments: [false, true])
private func partGroupBraceColumnsMeasureTheActualRendererFontScale(timewise: Bool) async throws {
    let boundaries = [groupStart("outer", "<group-symbol>brace</group-symbol>") + groupStart("inner", "<group-symbol>square</group-symbol>"),
                      "", groupStop("inner") + groupStop("outer")]
    func document(_ size: Int) -> String {
        groupProductDocument(boundaries: boundaries, timewise: timewise,
            defaults: "<defaults><music-font font-size=\"\(size)\"/></defaults>")
    }
    let a = try await PartGroupSnapshot(xml: document(12), name: "brace-size-12-\(timewise)", expectedMembers: [["R", "L"], ["R", "L"]])
    let b = try await PartGroupSnapshot(xml: document(24), name: "brace-size-24-\(timewise)", expectedMembers: [["R", "L"], ["R", "L"]])
    a.compareSound(b)
    let first = a.presentation.viewportLayout.header.groups.entries.map(\.automaticX)
    let second = b.presentation.viewportLayout.header.groups.entries.map(\.automaticX)
    #expect(first == second)
}

@MainActor
private func groupView(_ value: PreparedScorePerformance, measure: String, name: String) throws -> GrandStaffNotationPresentation {
    let source = value.scoreContext.sourceScore
    let tick = try #require(source.measures.first {
        $0.partID == value.scoreContext.structuralPartID && $0.sourceMeasureID.sourceNumberToken == measure
    }?.startTick)
    let timeline = try #require(value.attributeTimeline)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: value.notationProjection, measureSpans: value.measureSpans))
    let view = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 1100, height: 800), lineSpacing: 16, prepared: prepared, overlay: .empty,
        context: .init(attributeTimeline: timeline, atTick: tick), focusedHand: nil, scrollTick: Double(tick))
    _ = try notationRasterInk(view, exportURL: PartGroupOriginals.evidenceDirectory()?.appendingPathComponent(name + "-scroll.png"))
    return view
}

@MainActor @Test(arguments: [false, true])
private func partGroupMetersKeepDifferentMembersAndPartialChanges(timewise: Bool) async throws {
    let title = "<group-name>Meter group</group-name><group-symbol>square</group-symbol>"
    let actualBoundaries = [groupStart("meters", title + "<group-time/>"), "", groupStop("meters")]
    let controlBoundaries = [groupStart("meters", title), "", groupStop("meters")]
    func document(_ boundaries: [String]) -> String {
        groupProductDocument(boundaries: boundaries, timewise: timewise,
            meters: ["<time color=\"#FF0000\"><beats>4</beats><beat-type>4</beat-type></time>",
                     "<time color=\"#008000\"><beats>2</beats><beat-type>2</beat-type></time>"]) { part, measure in
            part == "R" && measure == 1
                ? "<attributes><time color=\"#FF0000\"><beats>8</beats><beat-type>8</beat-type></time></attributes>" : ""
        }
    }
    let actual = try await PartGroupSnapshot(xml: document(actualBoundaries), name: "different-meters-\(timewise)")
    let control = try await PartGroupSnapshot(xml: document(controlBoundaries), name: "different-meters-control-\(timewise)")
    actual.compareSound(control)
    let first = actual.presentation.viewportLayout.header
    #expect(first.meters.isEmpty)
    #expect(Set(first.groupMeters.map { $0.meter.displayText }) == Set(["4/4", "2/2"]))
    #expect(first.groupMeters.flatMap(\.sourceIDs).count == 2)
    let second = try groupView(actual.value, measure: "2", name: "different-meters-changed-\(timewise)")
    #expect(Set(second.viewportLayout.header.groupMeters.map { $0.meter.displayText }) == Set(["8/8", "2/2"]))
    let changes = second.notationLayout.attributeChanges.filter { $0.tick == 4 * ScoreTimebase.ticksPerQuarter }
    let groupChanges = changes.flatMap(\.groupMeters)
    #expect(groupChanges.count == 1 && groupChanges.first?.meter.displayText == "8/8")
    #expect(changes.filter { $0.meter != nil }.map { $0.meter?.displayText } == ["8/8"])
    #expect(actual.scroll.hash != control.scroll.hash && actual.paperHash != control.paperHash)
    #expect(actual.scroll.red > control.scroll.red && actual.paperRed > control.paperRed)
}

@MainActor @Test(arguments: ["subset", "hidden", "restored"], [false, true])
private func partGroupNamesAndTimeFollowSelectedHiddenAndRestoredFrames(kind: String, timewise: Bool) async throws {
    let outer = "<group-name color=\"#FF0000\">Whole piano</group-name><group-abbreviation color=\"#FF0000\">Pno.</group-abbreviation><group-symbol>square</group-symbol><group-time/>"
    let inner = "<group-name>Upper</group-name><group-abbreviation>U.</group-abbreviation><group-symbol>bracket</group-symbol>"
    let boundaries = [groupStart("whole", outer) + groupStart("upper", inner), groupStop("upper"), groupStop("whole")]
    func document(_ time: Bool) -> String {
        let boundaries = time ? boundaries : boundaries.map { $0.replacingOccurrences(of: "<group-time/>", with: "") }
        return groupProductDocument(boundaries: boundaries, counts: [2, 3], timewise: timewise, measures: 3,
            noteColors: ["#0000FF", "#FF00FF", "#00A000"]) { part, measure in
            let count = part == "R" ? 2 : 3
            let details = (1...count).map { staff in
                let visible = measure != 1 || (part == "R" && staff == 1)
                let lines = part == "R" && staff == 2 ? 3 : 5
                return "<staff-details number=\"\(staff)\" print-object=\"\(visible ? "yes" : "no")\" print-spacing=\"\(visible ? "yes" : "no")\"><staff-lines>\(lines)</staff-lines><staff-size scaling=\"100\">\(part == "R" ? 75 : 125)</staff-size></staff-details>"
            }.joined()
            return (measure == 2 ? "<print new-system=\"yes\"/>" : "") + "<attributes>\(details)</attributes>"
        }
    }
    let selected: Set<String>? = kind == "subset" ? ["R"] : nil
    let measure = kind == "hidden" ? "2" : kind == "restored" ? "3" : "1"
    let actual = try await PartGroupSnapshot(xml: document(true), name: "frames-\(kind)-\(timewise)",
        selectedPartIDs: selected, expectedMembers: [["R", "L"], ["R"]], scrollMeasure: measure,
        maximumPaperPages: 2, paperHeight: 2200)
    let control = try await PartGroupSnapshot(xml: document(false), name: "frames-\(kind)-control-\(timewise)",
        selectedPartIDs: selected, expectedMembers: [["R", "L"], ["R"]], scrollMeasure: measure,
        maximumPaperPages: 2, paperHeight: 2200)
    actual.compareSound(control)
    let frame = actual.presentation.viewportLayout.staffGeometry.header
    let visible = frame.staffNumbers.filter { frame.staff($0).prints }
    #expect(visible.count == (kind == "hidden" ? 1 : kind == "subset" ? 2 : 5))
    let group = try #require(frame.state.groups.first { if case .partGroup(sourceOrdinal: 0, number: "whole") = $0.identity { return true }; return false })
    #expect(group.memberPartIDs == ["R", "L"])
    #expect(group.staffNumbers.count == (kind == "subset" ? 2 : 5))
    #expect(actual.presentation.viewportLayout.header.groupMeters.flatMap(\.sourceIDs).count == visible.count)
    if kind == "hidden" {
        #expect(actual.presentation.viewportLayout.header.groups.entries.allSatisfy { !$0.drawsSymbol })
    }
    #expect(actual.scroll.red > 0 && actual.paperRed > 0)
    #expect(actual.paperHash != control.paperHash)
    // Source-colored noteheads prove that the actual paper pages include the
    // hidden second measure and the restored third measure, not only page one.
    #expect(actual.paperNoteRowBands["magenta"] == 1)
    #expect(actual.paperNoteRowBands["green"] == (kind == "subset" ? 2 : 5))
    #expect(actual.paperNoteRowBands == control.paperNoteRowBands)
}


@MainActor @Test(arguments: ["implicit", "75", "100"], [false, true])
private func partGroupDefaultSizeSpansPhysicalFramesWithoutAnExtraInheritedScale(scaling: String, timewise: Bool) async throws {
    let group = "<group-symbol>square</group-symbol><group-time/>"
    let attribute = scaling == "implicit" ? "" : " scaling=\"\(scaling)\""
    let xml = groupProductDocument(boundaries: [groupStart("default-size", group), "", groupStop("default-size")],
        timewise: timewise) { _, measure in
        measure == 0 ? "<attributes><staff-details><staff-size\(attribute)>75</staff-size></staff-details></attributes>" : ""
    }
    let actual = try await PartGroupSnapshot(xml: xml, name: "default-group-size-\(scaling)-\(timewise)")
    let layout = actual.presentation.viewportLayout
    let frame = layout.staffGeometry.header
    for staff in [1, 2] {
        #expect(frame.state.definition(staff).staffSizePercent == 75)
        #expect(frame.state.definition(staff).notationSizePercent == Double(scaling))
    }
    let value = try #require(layout.header.groupMeters.first)
    #expect(layout.header.groupMeters.count == 1 && value.sourceIDs.count == 2)
    let placed = try #require(value.placed(in: frame, metrics: layout.engravingMetrics))
    let raw = try #require(GrandStaffMeterInk.make(value.meter, metrics: layout.engravingMetrics)).path.boundingBoxOfPath
    let span = Double((frame.staff(2).bottom - frame.staff(1).top) / frame.unit)
    // Group-wide default sizing fits the actual frame. An explicitly supplied
    // notation percentage remains a separate formatting instruction.
    let explicitScale = Double(scaling).map { $0 / 100 } ?? 1
    #expect(abs(placed.ink.bounds.height - raw.height * span / 4 * explicitScale) < 1e-9)
}

@MainActor @Test(arguments: [false, true])
private func partGroupCommonNotationDoesNotSplitOnPhysicalStaffSize(timewise: Bool) async throws {
    let boundaries = [groupStart("common-size", "<group-symbol>square</group-symbol><group-time/>"), "", groupStop("common-size")]
    let xml = groupProductDocument(boundaries: boundaries, timewise: timewise) { part, measure in
        measure == 0 ? "<attributes><staff-details><staff-size scaling=\"100\">\(part == "R" ? 75 : 125)</staff-size></staff-details></attributes>" : ""
    }
    let actual = try await PartGroupSnapshot(xml: xml, name: "common-notation-physical-size-\(timewise)")
    let layout = actual.presentation.viewportLayout
    let values = layout.header.groupMeters
    #expect(values.count == 1)
    #expect(values.first?.sourceIDs.count == 2)
    let value = try #require(values.first)
    let placed = try #require(value.placed(in: layout.staffGeometry.header, metrics: layout.engravingMetrics))
    let frame = layout.staffGeometry.header
    let span = Double((frame.staff(2).bottom - frame.staff(1).top) / frame.unit)
    let raw = try #require(GrandStaffMeterInk.make(value.meter, metrics: layout.engravingMetrics)).path.boundingBoxOfPath
    // Physical staff height determines the group span; both sources request the
    // same 100% notation, so neither member's physical percentage is a font ratio.
    #expect(abs(placed.ink.bounds.height - raw.height * span / 4) < 1e-9)
}

@MainActor @Test(arguments: [50, 100, 150], [false, true])
private func partGroupMeterDimensionsRespectIndependentStaffAndNotationSize(notation: Int, timewise: Bool) async throws {
    let children = "<group-symbol>square</group-symbol><group-time/>"
    let boundaries = [groupStart("scaled", children), "", groupStop("scaled")]
    let meters = Array(repeating: "<time color=\"#FF0000\"><beats>4</beats><beat-type>4</beat-type></time>", count: 2)
    func document(_ groups: [String]) -> String {
        groupProductDocument(boundaries: groups, timewise: timewise, meters: meters) { _, measure in
            measure == 0 ? "<attributes><staff-details><staff-size scaling=\"\(notation)\">75</staff-size></staff-details></attributes>" : ""
        }
    }
    let value = try await PartGroupSnapshot(xml: document(boundaries), name: "scaled-time-\(notation)-\(timewise)")
    let control = try await PartGroupSnapshot(xml: document(boundaries.map { $0.replacingOccurrences(of: "<group-time/>", with: "") }),
        name: "scaled-time-\(notation)-control-\(timewise)")
    value.compareSound(control)
    let layout = value.presentation.viewportLayout
    let frame = layout.staffGeometry.header
    let group = try #require(layout.header.groupMeters.first)
    let ink = try #require(group.placed(in: frame, metrics: layout.engravingMetrics))
    let raw = try #require(GrandStaffMeterInk.make(group.meter, metrics: layout.engravingMetrics)).path.boundingBoxOfPath
    let span = Double((frame.staff(2).bottom - frame.staff(1).top) / frame.unit)
    #expect(abs(ink.ink.bounds.height - raw.height * span / 4 * Double(notation) / 100) < 1e-9)
    #expect(abs(ink.ink.bounds.width - raw.width * span / 4 * Double(notation) / 100) < 1e-9)
    #expect(value.scroll.red > control.scroll.red && value.paperRed > control.paperRed)
}


@MainActor @Test(arguments: ["nested", "overlap-filtered", "number-reuse"], [false, true])
private func partGroupGraphsReachMappedColumnsAndBothNativeSurfaces(kind: String, timewise: Bool) async throws {
    let first = "<group-name color=\"#FF0000\">A</group-name><group-symbol>bracket</group-symbol>"
    let second = "<group-name color=\"#FF0000\">B</group-name><group-symbol>square</group-symbol>"
    let ids = kind == "overlap-filtered" ? ["R", "O", "L"] : ["R", "L"]
    let counts = kind == "overlap-filtered" ? [2, 1, 2] : [2, 2]
    let boundaries: [String], expected: [[String]]
    switch kind {
    case "nested":
        boundaries = [groupStart("outer", first) + groupStart("inner", second), groupStop("inner"), groupStop("outer")]
        expected = [["R", "L"], ["R"]]
    case "overlap-filtered":
        boundaries = [groupStart("overlap A", first), groupStart("overlap B", second), groupStop("overlap A"), groupStop("overlap B")]
        expected = [["R", "O"], ["O", "L"]]
    default:
        boundaries = [groupStart("same open token", first),
            groupStop("same open token") + groupStart("same open token", second), groupStop("same open token")]
        expected = [["R"], ["L"]]
    }
    func document(_ groups: [String]) -> String {
        groupProductDocument(boundaries: groups, counts: counts, ids: ids, timewise: timewise,
            meters: Array(repeating: "<time><beats>4</beats><beat-type>4</beat-type></time>", count: ids.count))
    }
    let actual = try await PartGroupSnapshot(xml: document(boundaries), name: "graphs-\(kind)-\(timewise)",
        selectedPartIDs: ["R", "L"], expectedMembers: expected)
    let control = try await PartGroupSnapshot(xml: document(Array(repeating: "", count: ids.count + 1)),
        name: "graphs-\(kind)-control-\(timewise)", selectedPartIDs: ["R", "L"], expectedMembers: [])
    actual.compareSound(control)
    let entries = actual.presentation.viewportLayout.header.groups.entries.filter {
        if case .partGroup = $0.group.identity { return true }; return false
    }
    #expect(entries.count == 2 && Set(entries.map { $0.group.identity }).count == 2)
    #expect(entries.allSatisfy { $0.drawsSymbol && $0.name != nil })
    let columns = Set(entries.map(\.automaticX))
    #expect(columns.count == (kind == "nested" ? 2 : 1))
    #expect(actual.scroll.red > 0 && actual.paperRed > 0)
    #expect(control.scroll.red == 0 && control.paperRed == 0)
    #expect(actual.scroll.hash != control.scroll.hash && actual.paperHash != control.paperHash)
}

@MainActor @Test(arguments: ["empty", "hidden", "visible", "abbr-empty", "abbr-hidden", "styled"], [false, true])
private func partGroupDisplayPresenceOverridesNamesWithoutChangingSound(kind: String, timewise: Bool) async throws {
    let abbreviation = kind.hasPrefix("abbr")
    let legacy = abbreviation ? "<group-name>Long name</group-name><group-abbreviation color=\"#FF0000\">Short</group-abbreviation>"
        : "<group-name color=\"#FF0000\">Legacy</group-name>"
    let element = abbreviation ? "group-abbreviation-display" : "group-name-display"
    let display: String
    switch kind {
    case "empty", "abbr-empty": display = "<\(element)/>"
    case "hidden", "abbr-hidden": display = "<\(element) print-object=\"no\"><display-text color=\"#FF0000\">Hidden</display-text></\(element)>"
    case "styled":
        display = "<\(element)><display-text color=\"#FF0000\" font-family=\"Georgia\" font-size=\"12\" font-style=\"italic\" underline=\"1\" relative-x=\"-10\" relative-y=\"4\">Keys B</display-text><accidental-text color=\"#FF0000\" font-size=\"12\" smufl=\"accidentalDoubleFlat\">other</accidental-text></\(element)>"
    default: display = "<\(element) print-object=\"yes\"><display-text color=\"#FF0000\">Visible</display-text></\(element)>"
    }
    let children = legacy + display + "<group-symbol>none</group-symbol>"
    let actual = try await PartGroupSnapshot(xml: groupProductDocument(
        boundaries: [groupStart("names", children), "", groupStop("names")], timewise: timewise),
        name: "display-presence-\(kind)-\(timewise)", secondSystem: abbreviation)
    let baseline = abbreviation ? "<group-name>Long name</group-name>" : ""
    let control = try await PartGroupSnapshot(xml: groupProductDocument(
        boundaries: [groupStart("names", baseline + "<group-symbol>none</group-symbol>"), "", groupStop("names")], timewise: timewise),
        name: "display-presence-\(kind)-control-\(timewise)", secondSystem: abbreviation)
    actual.compareSound(control)
    if ["empty", "hidden", "abbr-empty", "abbr-hidden"].contains(kind) {
        #expect(actual.scroll.red == 0 && actual.paperRed == 0)
        #expect(actual.scroll.hash == control.scroll.hash && actual.paperHash == control.paperHash)
    } else {
        #expect(actual.scroll.red > 0 && actual.paperRed > 0)
        #expect(actual.scroll.hash != control.scroll.hash && actual.paperHash != control.paperHash)
    }
}
