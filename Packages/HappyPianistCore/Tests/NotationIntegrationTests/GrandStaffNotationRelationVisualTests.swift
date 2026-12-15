import CoreGraphics
import MusicCore
import ScorePerformance
import PianoPerformance
import CryptoKit
import Foundation
import ImageIO
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test
func notationArpeggiateGroupsUseWrittenEndpointsAndColors() throws {
    for crossStaff in [false, true] {
        for shared in [false, true] {
            let lowerStaff = crossStaff ? 2 : 1
            let lowerOctave = crossStaff ? 3 : 4
            let lowerNumber = shared ? 1 : 2
            let controls: [(String, String, String, String, String, Bool, Bool)] = [
                ("opaque", "#FF0000", "", "", "up", false, false),
                ("half", "#80FF0000", "", "", "up", false, false),
                ("transparent", "#00FF0000", "", "", "up", false, false),
                ("shifted", "#FF0000", #" relative-x="-10" relative-y="10""#, #" relative-x="-10" relative-y="10""#, "up", false, false),
                ("endpoints", "#FF0000", #" relative-y="15""#, #" relative-y="-5""#, "up", false, false),
                ("down", "#FF0000", "", "", "down", false, false),
                ("unbroken", "#FF0000", #" unbroken="yes""#, #" unbroken="yes""#, "up", false, false),
                ("hidden", "#FF0000", "", "", "up", true, false),
                ("absent", "#FF0000", "", "", "up", false, true)
            ]
            let models = try controls.map { name, color, topStyle, bottomStyle, direction, hidden, absent in
                func notation(number: Int, style: String, arrow: String = "") -> String {
                    if absent { return "" }
                    let wrapper = hidden ? #" print-object="no""# : ""
                    return "<notations\(wrapper)><arpeggiate number=\"\(number)\" color=\"\(color)\"\(style)\(arrow)/></notations>"
                }
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>\(notation(number: 1, style: bottomStyle))</note>
                <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>\(notation(number: 1, style: topStyle))</note>
                <backup><duration>1</duration></backup>
                <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff>\(notation(number: lowerNumber, style: bottomStyle))</note>
                <note><chord/><pitch><step>G</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff>\(notation(number: lowerNumber, style: topStyle, arrow: " direction=\"\(direction)\""))</note>
                </measure></part></score-partwise>
                """
                return (name, try ruleVisualModel(xml: xml, tick: 0), hidden || absent)
            }
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let viewport = CGSize(width: width, height: 320)
                    var hashes: [String: String] = [:]
                    var colors: [String: Int] = [:]
                    var geometries: [String: [GrandStaffArpeggioInk.Geometry]] = [:]
                    for (name, model, suppressed) in models {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                            lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                        let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                        hashes[name] = snapshot.hash
                        colors[name] = snapshot.chromaticInk?.red ?? 0
                        let marks = presentation.notationLayout.marks.filter { if case .arpeggio = $0.kind { true } else { false } }
                        #expect(marks.count == (suppressed ? 0 : shared ? 1 : 2))
                        let box = try visualColoredBounds(snapshot)
                        if suppressed || name == "transparent" {
                            #expect(box.isNull)
                            continue
                        }
                        let layout = presentation.viewportLayout
                        let distance = Double((layout.staffBottomLineY(2) - layout.staffBottomLineY(1)) / layout.lineSpacing)
                        let translation = try #require(snapshot.contentTranslation)
                        // 测量后的 1/4 谱首已计入正文坐标。
                        let headerMeter = try #require(layout.headerMeterInk[1])
                        #expect(layout.context?.meters[1]?.displayText == "1/4")
                        #expect(!headerMeter.path.isEmpty)
                        let headerRight = layout.contextMinX
                            + (layout.header.meterOrigin + headerMeter.bounds.maxX) * layout.lineSpacing
                        #expect(layout.contentMinX > headerRight && layout.contentMinX < layout.contentMaxX)
                        #expect(layout.xPosition(0, clamped: false) == layout.contentMinX)
                        let bottom = layout.staffBottomLineY(1) + translation.y
                        var expected = CGRect.null
                        var resolved: [GrandStaffArpeggioInk.Geometry] = []
                        for mark in marks {
                            let ink = try #require(mark.arpeggioInk)
                            let geometry = try #require(ink.geometry(staffBottom: { Double($0 - 1) * distance }))
                            resolved.append(geometry)
                            let b = geometry.bounds
                            let x = layout.xPosition(mark.xPosition, clamped: false) + translation.x
                            expected = expected.union(CGRect(x: x + b.minX * layout.lineSpacing,
                                y: bottom + b.minY * layout.lineSpacing,
                                width: b.width * layout.lineSpacing, height: b.height * layout.lineSpacing))
                        }
                        geometries[name] = resolved
                        #expect(!box.isNull, "\(name) cross=\(crossStaff) shared=\(shared) \(width) \(theme)")
                        #expect(abs(box.minX - expected.minX) <= 3)
                        #expect(abs(box.maxX - expected.maxX) <= 3)
                        #expect(abs(box.minY - expected.minY) <= 3)
                        #expect(abs(box.maxY - expected.maxY) <= 3)
                    }
                    #expect(hashes["opaque"] == hashes["unbroken"])
                    #expect(hashes["hidden"] == hashes["absent"])
                    #expect(hashes["opaque"] != hashes["down"])
                    #expect(hashes["opaque"] != hashes["shifted"])
                    #expect(hashes["opaque"] != hashes["endpoints"])
                    let opaque = try #require(colors["opaque"])
                    let half = try #require(colors["half"])
                    #expect(opaque > 0)
                    #expect(abs(Double(half) / Double(opaque) - 0.5) < 0.04)
                    for (a, b) in zip(geometries["opaque"] ?? [], geometries["shifted"] ?? []) {
                        #expect(abs(b.bounds.minY - a.bounds.minY + 1) < 0.000001)
                        #expect(abs(b.bounds.height - a.bounds.height) < 0.000001)
                    }
                    for (a, b) in zip(geometries["opaque"] ?? [], geometries["endpoints"] ?? []) {
                        #expect(b.bounds.height > a.bounds.height)
                    }
                    print("NOTATION_ARPEGGIATE|cross=\(crossStaff)|shared=\(shared)|width=\(width)|theme=\(theme)|opaque=\(opaque)|half=\(half)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationNonArpeggiateStylesUseMeasuredBracketInk() throws {
    let controls: [(String, String, String, Bool, Bool)] = [
        ("plain", "", "", false, false),
        ("opaque", ##" color="#FF0000""##, "", false, false),
        ("lower-color", "", ##" color="#FF0000""##, false, false),
        ("half", ##" color="#80FF0000""##, "", false, false),
        ("transparent", ##" color="#00FF0000""##, "", false, false),
        ("conflict", ##" color="#FF0000""##, ##" color="#0000FF""##, false, false),
        ("relative", ##" color="#FF0000" relative-x="-15" relative-y="10""##, #" relative-y="-10""#, false, false),
        ("absolute", ##" color="#FF0000" default-x="-35" default-y="30""##, #" default-y="-20""#, false, false),
        ("equivalent", ##" color="#FF0000" default-x="-30" relative-x="-5" default-y="20" relative-y="10""##, #" default-y="-10" relative-y="-10""#, false, false),
        ("bottom-x", ##" color="#FF0000""##, #" default-x="-35""#, false, false),
        ("split-x", ##" color="#FF0000" default-x="-20""##, #" default-x="-40""#, false, false),
        ("source-id", ##" color="#FF0000" id="bracket-top""##, #" id="bracket-bottom""#, false, false),
        ("invalid", ##" color="#invalid" relative-x="nan" default-y="inf""##, "", false, false),
        ("top-hidden", ##" color="#FF0000""##, "", true, false),
        ("bottom-hidden", ##" color="#FF0000""##, "", false, true),
        ("both-hidden", ##" color="#FF0000""##, "", true, true)
    ]
    for cross in [false, true] {
        let lowerStaff = cross ? 2 : 1
        let lowerOctave = cross ? 3 : 4
        let models = try controls.map { name, top, bottom, topHidden, bottomHidden in
            let a = topHidden ? #" print-object="no""# : ""
            let b = bottomHidden ? #" print-object="no""# : ""
            let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <note><pitch><step>E</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations\(a)><non-arpeggiate type="top" number="1"\(top)/></notations></note>
            <backup><duration>1</duration></backup>
            <note><pitch><step>C</step><octave>\(lowerOctave)</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><staff>\(lowerStaff)</staff><notations\(b)><non-arpeggiate type="bottom" number="1"\(bottom)/></notations></note>
            </measure></part></score-partwise>
            """
            return (name, try ruleVisualModel(xml: xml, tick: 0), topHidden || bottomHidden)
        }
        for width in [480, 800, 1600] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: width, height: 320)
                var hashes: [String: String] = [:]
                var colors: [String: Int] = [:]
                var geometries: [String: GrandStaffNonArpeggiateInk.Geometry] = [:]
                for (name, model, hidden) in models {
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                    hashes[name] = snapshot.hash
                    colors[name] = snapshot.chromaticInk?.red ?? 0
                    let marks = presentation.notationLayout.marks.filter { $0.kind == .nonArpeggiate }
                    #expect(marks.count == (hidden ? 0 : 1))
                    let box = try visualColoredBounds(snapshot)
                    if hidden || ["plain", "transparent", "invalid"].contains(name) {
                        #expect(box.isNull)
                        continue
                    }
                    let mark = try #require(marks.first)
                    let ink = try #require(mark.nonArpeggiateInk)
                    let layout = presentation.viewportLayout
                    let distance = Double((layout.staffBottomLineY(2) - layout.staffBottomLineY(1)) / layout.lineSpacing)
                    let geometry = try #require(ink.geometry(staffBottom: { Double($0 - 1) * distance }, collisionLevel: mark.collisionLevel))
                    geometries[name] = geometry
                    let translation = try #require(snapshot.contentTranslation)
                    let baseline = layout.staffBottomLineY(1) + translation.y
                    let origin = layout.xPosition(mark.xPosition, clamped: false) + translation.x
                    let bounds = geometry.bounds
                    let expected = CGRect(x: origin + bounds.minX * layout.lineSpacing,
                        y: baseline + bounds.minY * layout.lineSpacing, width: bounds.width * layout.lineSpacing,
                        height: bounds.height * layout.lineSpacing)
                    #expect(!box.isNull, "\(name) cross=\(cross) \(width) \(theme)")
                    #expect(abs(box.minX - expected.minX) <= 2)
                    #expect(abs(box.maxX - expected.maxX) <= 2)
                    #expect(abs(box.minY - expected.minY) <= 2)
                    #expect(abs(box.maxY - expected.maxY) <= 2)
                    #expect(snapshot.chromaticInk?.blue == 0)
                }
                #expect(hashes["opaque"] == hashes["lower-color"])
                #expect(hashes["opaque"] == hashes["conflict"])
                #expect(hashes["opaque"] == hashes["source-id"])
                #expect(hashes["absolute"] == hashes["equivalent"])
                let slanted = try #require(geometries["split-x"])
                #expect(abs(slanted.upperX - slanted.lowerX) > 1)
                #expect(slanted.bounds.width > 2)
                let bottomPositioned = try #require(geometries["bottom-x"])
                #expect(bottomPositioned.upperX == bottomPositioned.lowerX)
                #expect(hashes["invalid"] == hashes["plain"])
                #expect(hashes["top-hidden"] == hashes["bottom-hidden"])
                #expect(hashes["top-hidden"] == hashes["both-hidden"])
                let opaque = try #require(colors["opaque"])
                let half = try #require(colors["half"])
                #expect(opaque > 0)
                #expect(abs(Double(half) / Double(opaque) - 0.5) < 0.05)
                let before = try #require(geometries["opaque"])
                let after = try #require(geometries["relative"])
                #expect(abs(after.bounds.minX - before.bounds.minX + 1.5) < 0.000001)
                #expect(abs(after.bounds.minY - before.bounds.minY + 1) < 0.000001)
                #expect(abs(after.bounds.maxY - before.bounds.maxY - 1) < 0.000001)
                print("NOTATION_NONARPEGGIATE_STYLE|cross=\(cross)|width=\(width)|theme=\(theme)|opaque=\(opaque)|half=\(half)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationTieAndSlurUseWrittenCurveInk() throws {
    let controls: [(String, String, String, Bool, Bool)] = [
        ("plain", "", "", false, false),
        ("solid", #" line-type="solid""#, "", false, false),
        ("opaque", ##" color="#FF0000""##, "", false, false),
        ("stop-color", "", ##" color="#FF0000""##, false, false),
        ("half", ##" color="#80FF0000""##, "", false, false),
        ("transparent", ##" color="#00FF0000""##, "", false, false),
        ("conflict", ##" color="#FF0000""##, ##" color="#0000FF""##, false, false),
        ("dashed", ##" color="#FF0000" line-type="dashed""##, "", false, false),
        ("custom-dash", ##" color="#FF0000" line-type="dashed" dash-length="10" space-length="8""##, "", false, false),
        ("dotted", ##" color="#FF0000" line-type="dotted""##, "", false, false),
        ("wavy", ##" color="#FF0000" line-type="wavy""##, "", false, false),
        ("under", ##" color="#FF0000" orientation="under""##, "", false, false),
        ("below", ##" color="#FF0000" placement="below""##, "", false, false),
        ("absolute", ##" color="#FF0000" default-y="30""##, #" default-y="30""#, false, false),
        ("equivalent", ##" color="#FF0000" default-y="20" relative-y="10""##, #" default-y="20" relative-y="10""#, false, false),
        ("controls", ##" color="#FF0000" bezier-x="10" bezier-y="20""##, #" bezier-x="-10" bezier-y="20""#, false, false),
        ("relative", ##" color="#FF0000" relative-x="2" relative-y="10""##, #" relative-x="2" relative-y="10""#, false, false),
        ("invalid", ##" color="#invalid" relative-x="nan" bezier-y="inf""##, "", false, false),
        ("hidden-start", ##" color="#FF0000""##, "", true, false),
        ("hidden-stop", ##" color="#FF0000""##, "", false, true),
        ("hidden-both", ##" color="#FF0000""##, "", true, true)
    ]
    for staff in [1, 2] {
        for kind in ["tied", "slur"] {
            let octave = staff == 1 ? 5 : 3
            let models = try controls.map { name, a, b, hideA, hideB in
                func note(type: String, attributes: String, hidden: Bool) -> String {
                    let step = kind == "tied" || type == "start" ? "C" : "E"
                    let sound = kind == "tied" ? "<tie type=\"\(type)\"/>" : ""
                    let printout = hidden ? #" print-object="no""# : ""
                    return "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>1</duration>\(sound)<voice>1</voice><type>quarter</type><staff>\(staff)</staff><notations\(printout)><\(kind) type=\"\(type)\"\(attributes)/></notations></note>"
                }
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                \(note(type: "start", attributes: a, hidden: hideA))
                \(note(type: "stop", attributes: b, hidden: hideB))
                </measure></part></score-partwise>
                """
                return (name, try ruleVisualModel(xml: xml, tick: 0), hideA || hideB)
            }
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let viewport = CGSize(width: width, height: 320)
                    var hashes: [String: String] = [:]
                    var red: [String: Int] = [:]
                    for (name, model, hidden) in models {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                            lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                        let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                        hashes[name] = snapshot.hash
                        red[name] = snapshot.chromaticInk?.red ?? 0
                        let count = kind == "tied" ? presentation.notationLayout.ties.count : presentation.notationLayout.slurs.count
                        #expect(count == (hidden ? 0 : 1))
                        if hidden || ["plain", "solid", "transparent", "invalid"].contains(name) {
                            #expect(red[name] == 0)
                        } else {
                            #expect((red[name] ?? 0) > 0, "\(name) staff=\(staff) \(kind) \(width) \(theme)")
                            #expect(snapshot.chromaticInk?.blue == 0)
                        }
                    }
                    #expect(hashes["plain"] == hashes["solid"] && hashes["plain"] == hashes["invalid"])
                    #expect(hashes["opaque"] == hashes["stop-color"] && hashes["opaque"] == hashes["conflict"])
                    #expect(hashes["under"] == hashes["below"])
                    #expect(hashes["absolute"] == hashes["equivalent"])
                    #expect(hashes["hidden-start"] == hashes["hidden-stop"] && hashes["hidden-start"] == hashes["hidden-both"])
                    #expect(hashes["transparent"] == hashes["hidden-both"])
                    let variants = ["opaque", "dashed", "custom-dash", "dotted", "wavy", "under", "absolute", "controls", "relative"]
                    #expect(Set(variants.compactMap { hashes[$0] }).count == variants.count)
                    let opaque = try #require(red["opaque"])
                    let half = try #require(red["half"])
                    #expect(opaque > 0 && abs(Double(half) / Double(opaque) - 0.5) < 0.06)
                    #expect((red["custom-dash"] ?? 0) < opaque && (red["dotted"] ?? 0) < opaque)
                    print("NOTATION_CURVE_STYLE|staff=\(staff)|kind=\(kind)|width=\(width)|theme=\(theme)|opaque=\(opaque)|half=\(half)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationCurvePairingPreservesContinuedAndLocalInk() throws {
    let red = ##" color="#FF0000""##
    for staff in [1, 2] {
        let octave = staff == 1 ? 5 : 3
        func model(_ declarations: [String]) throws -> VisualNotationModel {
            let notes = declarations.enumerated().map { _, declaration in
                "<note><pitch><step>C</step><octave>\(octave)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff>\(declaration)</note>"
            }.joined()
            return try ruleVisualModel(xml: """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                \(notes)
                </measure></part></score-partwise>
                """, tick: 0)
        }
        func notation(_ contents: String, hidden: Bool = false) -> String {
            "<notations" + (hidden ? #" print-object="no""# : "") + ">\(contents)</notations>"
        }
        var controls: [(String, VisualNotationModel, Int, Bool)] = [
            ("blank", try model(["", "", ""]), 0, false),
            ("let-ring", try model([notation("<tied type=\"let-ring\"\(red)/>"), "", ""]), 1, true),
            ("single", try model([notation("<tied type=\"start\"\(red)/><tied type=\"stop\"/>"), "", ""]), 1, true),
            ("local-hidden", try model([notation("<tied type=\"let-ring\"\(red)/>", hidden: true), "", ""]), 0, false)
        ]
        for kind in ["tied", "slur"] {
            let start = "<\(kind) type=\"start\" number=\"1\"\(red)/>"
            let incoming = "<\(kind) type=\"continue\" number=\"01\" bezier-x=\"-15\" bezier-y=\"12\""
            let stop = "<\(kind) type=\"stop\" number=\"1\"/>"
            controls += [
                ("\(kind)-continued", try model([notation(start), notation(incoming + "/>"), notation(stop)]), 2, true),
                ("\(kind)-hidden", try model([notation(start), notation(incoming + "/>", hidden: true), notation(stop)]), 0, false),
                ("\(kind)-unpaired", try model([notation(start), notation(incoming + "/>"), notation("<\(kind) type=\"stop\" number=\"2\"/>")]), 0, false)
            ]
            if kind == "slur" {
                let outgoing = #" bezier-x2="20" bezier-y2="-20""#
                controls.append(("slur-outgoing", try model([notation(start),
                    notation(incoming + outgoing + "/>"), notation(stop)]), 2, true))
            }
        }
        for width in [480, 800, 1600] {
            for theme in [ColorScheme.light, .dark] {
                let viewport = CGSize(width: width, height: 320)
                var hashes: [String: String] = [:]
                for (name, model, count, hasInk) in controls {
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    hashes[name] = snapshot.hash
                    #expect(presentation.notationLayout.ties.count + presentation.notationLayout.slurs.count == count)
                    #expect(((snapshot.chromaticInk?.red ?? 0) > 0) == hasInk, "\(name) staff=\(staff) \(width) \(theme)")
                    #expect(snapshot.chromaticInk?.blue == 0)
                }
                #expect(hashes["let-ring"] == hashes["single"])
                for name in ["local-hidden", "tied-hidden", "slur-hidden", "tied-unpaired", "slur-unpaired"] {
                    #expect(hashes[name] == hashes["blank"])
                }
                #expect(hashes["let-ring"] != hashes["blank"])
                #expect(hashes["tied-continued"] != hashes["slur-continued"])
                #expect(hashes["slur-continued"] != hashes["slur-outgoing"])
                print("NOTATION_CURVE_PAIRING|staff=\(staff)|width=\(width)|theme=\(theme)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
            }
        }
    }
}
@MainActor
@Test
func notationNoteLinesRenderExactWrittenStylesAndWiggleGlyphs() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationNoteLines")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_NOTE_LINE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let metrics = GrandStaffEngravingMetrics()
    let q = ScoreTimebase.ticksPerQuarter

    func xml(start: String, stop: String, pitch: String = "G", octave: Int = 4,
             staff: Int = 1, hidden: Bool = false) -> String {
        let visibility = hidden ? " print-object=\"no\"" : ""
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>1</staff>
        <notations\(visibility)>\(start)</notations></note>
        <note><pitch><step>\(pitch)</step><octave>\(octave)</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><staff>\(staff)</staff>
        <notations\(visibility)>\(stop)</notations></note>
        </measure></part></score-partwise>
        """
    }

    func checkInk(name: String, sourceXML: String, hiddenXML: String, controls: [(width: Int, snapshot: VisualSnapshot)],
                  verify: (GrandStaffNoteLineSegment) throws -> Void) throws -> [Int: String] {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(sourceXML.utf8))
        let hidden = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(hiddenXML.utf8))
        let sourcePlan = makeTestScorePerformancePlan(from: source)
        let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
        #expect(sourcePlan.noteEvents == hiddenPlan.noteEvents)
        #expect(sourcePlan.tempoEvents == hiddenPlan.tempoEvents)
        #expect(sourcePlan.controllerEvents == hiddenPlan.controllerEvents)
        let model = try ruleVisualModel(score: source, plan: sourcePlan, tick: q)
        let hiddenModel = try ruleVisualModel(score: hidden, plan: hiddenPlan, tick: q)
        let prepared = model.prepared
        #expect(model.projection.fallbacks.isEmpty)
        try #require(prepared.noteLines.count == 1)
        let line = try #require(prepared.noteLines.first)
        #expect(line.startTick == 0 && line.endTick == 2*q)
        guard case .note(let startID, _) = line.startIdentity,
              case .note(let endID, _) = line.endIdentity else {
            Issue.record("Expected note-owned line endpoints")
            return [:]
        }
        #expect(startID.sourceNoteID == source.notes[0].sourceID.map(MusicXMLCoreMapping.noteID))
        #expect(endID.sourceNoteID == source.notes[1].sourceID.map(MusicXMLCoreMapping.noteID))
        #expect(line.start.x < line.end.x && line.start.y.isFinite && line.end.y.isFinite)
        try verify(line)
        #expect(hiddenModel.prepared.noteLines.isEmpty)
        var hashes: [Int: String] = [:]
        for (width, absent) in controls {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            let actual = try visualSnapshot(model: model, scrollTick: Double(q),
                imageURL: width == 800 ? output?.appending(path: name + ".png") : nil,
                viewport: viewport, fullCanvas: true)
            let invisible = try visualSnapshot(model: hiddenModel, scrollTick: Double(q),
                viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && actual.hash != absent.hash,
                Comment(rawValue: "Missing line ink: \(name)/\(width)"))
            #expect(invisible.hash == absent.hash,
                Comment(rawValue: "Hidden line changed ink: \(name)/\(width)"))
            hashes[width] = actual.hash
            print("NOTATION_NOTE_LINE_PROBE|\(name)|width=\(width)|source=\(actual.hash)|hidden=\(invisible.hash)|absent=\(absent.hash)")
        }
        return hashes
    }

    let destinations: [(String, Int, Int, String)] = [
        ("G", 4, 1, "ascending"), ("F", 3, 1, "descending"), ("C", 4, 1, "unison"),
        ("G", 3, 2, "cross-staff")
    ]
    let references = try destinations.map { pitch, octave, staff, direction in
        (direction, try referenceSnapshots(ruleVisualModel(
            xml: xml(start: "", stop: "", pitch: pitch, octave: octave, staff: staff), tick: q),
            scrollTick: Double(q)))
    }
    let controlsByDirection = Dictionary(uniqueKeysWithValues: references)
    for kind in [ScoreNoteLinePairing.Kind.glissando, .slide] {
        for (pitch, octave, staff, direction) in destinations {
            let controls = try #require(controlsByDirection[direction])
            var hashes: [Int: [ScoreWrittenLineType: String]] = [:]
            for style in [nil] + ScoreWrittenLineType.allCases.map(Optional.some) {
                let lineType = style ?? (kind == .slide ? .solid : .wavy)
                let attribute = style.map { " line-type=\"\($0.rawValue)\"" } ?? ""
                let dash = lineType == .dashed ? " dash-length=\"8\" space-length=\"4\"" : ""
                let opening = "<\(kind.rawValue) type=\"start\" number=\"16\"\(attribute)\(dash)>\(kind == .slide ? "slide" : "gliss.")</\(kind.rawValue)>"
                let closing = "<\(kind.rawValue) type=\"stop\" number=\"16\"/>"
                let name = "\(kind.rawValue)-\(style?.rawValue ?? "default")-\(direction)"
                let actual = try checkInk(name: name,
                    sourceXML: xml(start: opening, stop: closing, pitch: pitch, octave: octave, staff: staff),
                    hiddenXML: xml(start: opening, stop: closing, pitch: pitch, octave: octave, staff: staff, hidden: true),
                    controls: controls
                ) { line in
                    #expect(line.kind == kind && line.appearance.lineType == lineType)
                    #expect(line.start.staffAnchor.staffNumbers == [1] && line.end.staffAnchor.staffNumbers == [staff])
                    #expect(line.label?.text == (kind == .slide ? "slide" : "gliss."))
                    #expect(line.wave?.tile == (lineType == .wavy ? .wiggleGlissando : nil))
                    if lineType == .dashed {
                        #expect(line.appearance.dashLength == 0.8 && line.appearance.spaceLength == 0.4)
                    }
                }
                for (width, hash) in actual {
                    if let prior = hashes[width]?[lineType] { #expect(prior == hash) }
                    else { hashes[width, default: [:]][lineType] = hash }
                }
            }
            #expect(hashes.values.allSatisfy { $0.count == 4 && Set($0.values).count == 4 })
        }
    }

    let defaultControls = try #require(controlsByDirection["ascending"])
    for side in ["above", "below"] {
        for glyph in ScoreNoteLineGlyph.allCases {
            let token = try #require(GrandStaffGlyphToken(rawValue: glyph.rawValue))
            let opening = "<ornaments><wavy-line type=\"start\" number=\"1\" placement=\"\(side)\" smufl=\"\(glyph.rawValue)\"/></ornaments>"
            let closing = "<ornaments><wavy-line type=\"stop\" number=\"1\" placement=\"\(side)\"/></ornaments>"
            _ = try checkInk(name: "\(glyph.rawValue)-\(side)",
                sourceXML: xml(start: opening, stop: closing),
                hiddenXML: xml(start: opening, stop: closing, hidden: true),
                controls: defaultControls
            ) { line in
                let wave = try #require(line.wave)
                #expect(line.kind == .wavyLine && line.appearance.lineType == .wavy)
                if glyph.isCap { #expect(wave.leading == token) }
                else { #expect(wave.tile == token && wave.leading == nil) }
                let halfHeight = wave.halfHeight(metrics: metrics)
                #expect(halfHeight > 0)
                #expect(line.start.y == line.end.y)
                let head = try #require(metrics.bounds(for: .noteheadHalf))
                // C4 is one ledger line below the treble staff; G4 lies inside it.
                // Clearance is from actual ink, not from the line's center.
                let clearance = metrics.accidentalNoteheadGap
                if side == "above" {
                    #expect(line.start.y + halfHeight <= -clearance + 1e-9)
                } else {
                    #expect(line.start.y - halfHeight >= 5 - head.minY + clearance - 1e-9)
                }
            }
        }
    }

    // Explicit positioning and the finite terminal glyph remain source-addressed.
    let opening = "<ornaments><wavy-line type=\"start\" placement=\"above\" smufl=\"wiggleCircularStart\" default-y=\"25\" relative-y=\"5\" color=\"#A04020\"/></ornaments>"
    let closing = "<ornaments><wavy-line type=\"stop\" placement=\"above\" smufl=\"wiggleCircularEnd\" default-y=\"25\" relative-y=\"5\"/></ornaments>"
    _ = try checkInk(name: "circular-caps-explicit",
        sourceXML: xml(start: opening, stop: closing), hiddenXML: xml(start: opening, stop: closing, hidden: true),
        controls: defaultControls) { line in
        #expect(line.start.y == -3 && line.end.y == -3)
        #expect(line.appearance.argb == 0xFFA04020)
        #expect(line.wave?.leading == .wiggleCircularStart && line.wave?.trailing == .wiggleCircularEnd)
        #expect(line.wave?.tile == .wiggleCircular)
    }
}
