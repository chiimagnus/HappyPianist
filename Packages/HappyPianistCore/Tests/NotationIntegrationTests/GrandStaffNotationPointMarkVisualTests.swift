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
func notationPointMarksUseIndependentWrittenColorsAndAlpha() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationPointColors")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_POINT_COLORS_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let families = ["fermata", "accent", "breath", "caesura", "turn", "compound", "standalone", "attached"]
    func source(family: String, color: String?, below: Bool, rest: Bool, ornamentColor: String? = nil) throws -> VisualNotationModel {
        let attrs = color.map { " color=\"\($0)\"" } ?? ""
        let side = below ? "below" : "above"
        let placement = " placement=\"\(side)\""
        let body: String
        switch family {
        case "fermata": body = "<fermata type=\"\(below ? "inverted" : "upright")\"\(attrs)>double-angled</fermata>"
        case "accent": body = "<articulations><accent\(placement)\(attrs)/></articulations>"
        case "breath": body = "<articulations><breath-mark\(placement)\(attrs)>comma</breath-mark></articulations>"
        case "caesura": body = "<articulations><caesura\(placement)\(attrs)>curved</caesura></articulations>"
        case "turn": body = "<ornaments><turn\(placement)\(attrs)/></ornaments>"
        case "compound": body = "<ornaments><mordent\(placement)\(attrs) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>"
        case "standalone": body = "<accidental-mark\(placement)\(attrs) parentheses=\"yes\" bracket=\"yes\">sharp</accidental-mark>"
        default:
            let ownerColor = ornamentColor.map { " color=\"\($0)\"" } ?? ""
            body = "<ornaments><turn\(placement)\(ownerColor)/><accidental-mark\(placement)\(attrs) parentheses=\"yes\">sharp</accidental-mark></ornaments>"
        }
        return try ruleVisualModel(xml: """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>4</octave></pitch>")<duration>1</duration><type>quarter</type>\(rest ? "" : "<stem>none</stem>")<notations>\(body)</notations></note>
            <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
            </measure></part></score-partwise>
            """, tick: 0)
    }
    for family in families {
        for below in [false, true] {
            for rest in [false, true] {
                let models = try [("default", nil), ("red", "#FF0000"), ("blue", "#0000FF"), ("half", "#80FF0000"), ("clear", "#00FF0000")].map { name, color in
                    (name, try source(family: family, color: color, below: below, rest: rest))
                }
                for width in [480, 800, 1600] {
                    // Full matrix of attachment and orientation; additional widths exercise note/rest placement.
                    for theme: ColorScheme in [.light, .dark] {
                        var results: [String: VisualSnapshot] = [:]
                        for (name, model) in models {
                            #expect(model.projection.fallbacks.isEmpty, "\(family)")
                            let imageURL = width == 800 && !rest && !below ? output?.appending(path: "\(family)-\(theme)-\(name).png") : nil
                            results[name] = try visualSnapshot(model: model, scrollTick: 0, imageURL: imageURL,
                                viewport: .init(width: CGFloat(width), height: 320), fullCanvas: true, inspectColors: true, colorScheme: theme)
                        }
                        let normal = try #require(results["default"]), red = try #require(results["red"]), blue = try #require(results["blue"])
                        let half = try #require(results["half"]), clear = try #require(results["clear"])
                        let a = try #require(red.chromaticInk?.red), b = try #require(half.chromaticInk?.red)
                        #expect(a > 0 && (blue.chromaticInk?.blueOverGreen ?? 0) > 0, "\(family) / \(below) / \(rest) / \(width) / \(theme)")
                        #expect(normal.chromaticInk?.red == 0 && normal.chromaticInk?.blueOverGreen == 0)
                        #expect(clear.chromaticInk?.red == 0 && clear.chromaticInk?.blueOverGreen == 0)
                        #expect(Double(b) > Double(a) * 0.38 && Double(b) < Double(a) * 0.64)
                        #expect(Set([normal.hash, red.hash, blue.hash, half.hash, clear.hash]).count == 5)
                        print("NOTATION_POINT_COLOR|\(family)|\(below)|\(rest)|\(width)|\(theme)|\(a)|\(b)|\(blue.chromaticInk?.blueOverGreen ?? 0)|\(normal.hash)|\(red.hash)|\(blue.hash)|\(half.hash)|\(clear.hash)")
                    }
                }
            }
        }
    }
    // An ornament and its auxiliary accidental retain independent colors.
    for width in [480, 800, 1600] {
        for theme: ColorScheme in [.light, .dark] {
            func snapshot(owner: String, auxiliary: String, name: String) throws -> VisualSnapshot {
                try visualSnapshot(model: source(family: "attached", color: auxiliary, below: false, rest: false, ornamentColor: owner),
                    scrollTick: 0, imageURL: width == 800 ? output?.appending(path: "ownership-\(theme)-\(name).png") : nil,
                    viewport: .init(width: CGFloat(width), height: 320), fullCanvas: true, inspectColors: true, colorScheme: theme)
            }
            let both = try snapshot(owner: "#FF0000", auxiliary: "#0000FF", name: "both")
            let ownerOnly = try snapshot(owner: "#FF0000", auxiliary: "#000000FF", name: "owner")
            let auxiliaryOnly = try snapshot(owner: "#00FF0000", auxiliary: "#0000FF", name: "auxiliary")
            #expect((both.chromaticInk?.red ?? 0) > 0 && (both.chromaticInk?.blueOverGreen ?? 0) > 0)
            #expect(ownerOnly.chromaticInk?.red == both.chromaticInk?.red && ownerOnly.chromaticInk?.blueOverGreen == 0)
            #expect(auxiliaryOnly.chromaticInk?.red == 0 && auxiliaryOnly.chromaticInk?.blueOverGreen == both.chromaticInk?.blueOverGreen)
        }
    }
}

@MainActor
@Test
func notationPointPositionsUseWrittenOriginsAndActualInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationPointPosition")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_POINT_POSITION_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let families = ["fermata", "accent", "breath", "caesura", "turn", "compound", "standalone", "attached", "delayed"]
    for family in families {
        for staff in [1, 2] {
            for below in [false, true] {
                for rest in [false, true] {
                    let direction = below ? -1 : 1
                    let side = below ? "below" : "above"
                    let defaultY = direction * (family == "attached" ? 30 : 80)
                    let relativeY = direction * 15
                    let controls = [("automatic", ""), ("relative", "relative-x=\"20\" relative-y=\"\(relativeY)\""),
                        ("combined", "default-x=\"30\" default-y=\"\(defaultY)\" relative-x=\"-10\" relative-y=\"\(-relativeY)\""),
                        ("absolute", "default-x=\"20\" default-y=\"\(defaultY - relativeY)\"")]
                    let models = try controls.map { name, position in
                        (name, try pointMarkVisualModel(family: family, staff: staff, below: below,
                            rest: rest, attributes: position))
                    }
                    for width in [480, 800, 1600] {
                        let viewport = CGSize(width: CGFloat(width), height: 320)
                        for theme: ColorScheme in [.light, .dark] {
                            var snapshots: [String: VisualSnapshot] = [:]
                            for (name, model) in models {
                                #expect(model.projection.fallbacks.isEmpty)
                                let imageURL = width == 800 && staff == 1 && !rest ? output?.appending(path: "\(family)-\(side)-\(theme)-\(name).png") : nil
                                snapshots[name] = try visualSnapshot(model: model, scrollTick: 0,
                                    imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                            }
                            let a = try #require(snapshots["automatic"]), b = try #require(snapshots["relative"])
                            let c = try #require(snapshots["combined"]), d = try #require(snapshots["absolute"])
                            #expect(a.hash != b.hash && a.hash != c.hash && b.hash != c.hash, "\(family) / \(staff) / \(side) / \(rest) / \(width) / \(theme)")
                            #expect(c.hash == d.hash)
                            #expect([a, b, c, d].allSatisfy { ($0.chromaticInk?.red ?? 0) > 0 })
                            print("NOTATION_POINT_POSITION|\(family)|\(staff)|\(side)|\(rest)|\(width)|\(theme)|\(a.hash)|\(b.hash)|\(c.hash)|\(d.hash)|\(a.chromaticInk?.red ?? 0)|\(b.chromaticInk?.red ?? 0)|\(c.chromaticInk?.red ?? 0)")
                        }
                    }
                }
            }
        }
    }
}

@MainActor
private func pointMarkVisualModel(family: String, staff: Int, below: Bool, rest: Bool, attributes: String) throws -> VisualNotationModel {
    let side = below ? "below" : "above"
    let a = "color=\"#FF0000\" \(attributes)"
    let p = "placement=\"\(side)\""
    let body: String
    switch family {
    case "fermata": body = "<fermata type=\"\(below ? "inverted" : "upright")\" \(a)>double-angled</fermata>"
    case "accent": body = "<articulations><accent \(p) \(a)/></articulations>"
    case "breath": body = "<articulations><breath-mark \(p) \(a)>comma</breath-mark></articulations>"
    case "caesura": body = "<articulations><caesura \(p) \(a)>curved</caesura></articulations>"
    case "turn": body = "<ornaments><turn \(p) \(a)/></ornaments>"
    case "compound": body = "<ornaments><mordent \(p) \(a) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>"
    case "standalone": body = "<accidental-mark \(p) \(a) parentheses=\"yes\">sharp</accidental-mark>"
    case "delayed": body = "<ornaments><delayed-turn \(p) \(a)/></ornaments>"
    default: body = "<ornaments><turn \(p) color=\"#0000FF\"/><accidental-mark \(p) \(a)>flat</accidental-mark></ornaments>"
    }
    return try ruleVisualModel(xml: """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch>")<duration>1</duration><type>quarter</type>\(rest ? "" : "<stem>none</stem>")<staff>\(staff)</staff><notations>\(body)</notations></note>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """, tick: 0)
}

@MainActor
@Test
func notationPointFontSizesUseMeasuredInk() throws {
    let output: URL?
    if ProcessInfo.processInfo.environment["NOTATION_SEMANTIC_RED"] == "1" {
        let directory = notationTestTemporaryDirectory.appending(path: "PianoNotationPointSize")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        print("NOTATION_POINT_SIZE_OUTPUT|\(directory.path)")
        output = directory
    } else { output = nil }
    let cases: [(String, String, Double)] = [("automatic", "", 1), ("half", "font-size=\"4.5\"", 0.5),
        ("normal", "font-size=\"9\"", 1), ("double", "font-size=\"18\"", 2),
        ("xx-small", "font-size=\"xx-small\"", 0.6), ("x-small", "font-size=\"x-small\"", 0.75),
        ("small", "font-size=\"small\"", 0.85), ("medium", "font-size=\"medium\"", 1),
        ("large", "font-size=\"large\"", 1.2), ("x-large", "font-size=\"x-large\"", 1.44),
        ("xx-large", "font-size=\"xx-large\"", 1.73)]
    let metrics = GrandStaffEngravingMetrics()
    for family in ["fermata", "accent", "breath", "caesura", "turn", "compound", "standalone", "attached", "delayed"] {
        // Geometry integration separately exhausts all staff/rest/side combinations.
        // Rotate those conditions across widths and themes here to limit raster cost.
        for (width, staff, rest, below, theme) in [(480, 1, true, true, ColorScheme.light),
            (480, 2, false, false, .dark), (800, 1, false, false, .light),
            (800, 1, false, false, .dark), (1600, 2, true, false, .light), (1600, 2, false, true, .dark)] {
            let viewport = CGSize(width: CGFloat(width), height: 320)
            for fixed in [false, true] {
                var baseline: GrandStaffGlyphBounds?
                var snapshots: [String: VisualSnapshot] = [:]
                for (name, size, ratio) in cases {
                    let y = (below ? -1 : 1) * (family == "attached" ? 30 : 65)
                    let position = fixed ? "default-x=\"20\" default-y=\"\(y)\"" : ""
                    let model = try pointMarkVisualModel(family: family, staff: staff, below: below,
                        rest: rest, attributes: "\(position) \(size)")
                    #expect(model.projection.fallbacks.isEmpty)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                        lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                    let mark = try #require(presentation.notationLayout.marks.first { mark in
                        switch mark.kind {
                        case .fermata, .articulation, .ornament, .accidentalMark: true
                        default: false
                        }
                    })
                    let bounds: GrandStaffGlyphBounds
                    if let auxiliary = mark.ornamentInk?.accidentals.first {
                        bounds = auxiliary.ink.bounds
                    } else if let ink = mark.pointInkBounds(metrics: metrics) {
                        bounds = ink
                    } else {
                        let token = try #require(mark.glyphToken)
                        let ink = try #require(metrics.bounds(for: token))
                        let scale = metrics.ordinaryMarkScale
                        bounds = .init(minX: ink.minX * scale, minY: ink.minY * scale,
                            maxX: ink.maxX * scale, maxY: ink.maxY * scale)
                    }
                    if baseline == nil { baseline = bounds }
                    let reference = try #require(baseline)
                    #expect(abs(bounds.width - reference.width * ratio) < 1e-8)
                    #expect(abs(bounds.height - reference.height * ratio) < 1e-8)
                    let imageURL = width == 800 && ["half", "automatic", "double"].contains(name)
                        ? output?.appending(path: "\(family)-\(fixed ? "fixed" : "auto")-\(theme)-\(name).png") : nil
                    let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        imageURL: imageURL, viewport: viewport, fullCanvas: true, inspectColors: true, colorScheme: theme)
                    #expect((snapshot.chromaticInk?.red ?? 0) > 0, "\(family) / \(fixed) / \(width) / \(theme) / \(name)")
                    snapshots[name] = snapshot
                    print("NOTATION_POINT_SIZE|\(family)|\(fixed)|\(width)|\(staff)|\(rest)|\(below)|\(theme)|\(name)|\(ratio)|\(bounds.width)|\(bounds.height)|\(snapshot.chromaticInk?.red ?? 0)|\(snapshot.hash)")
                }
                #expect(snapshots["automatic"]?.hash == snapshots["normal"]?.hash && snapshots["normal"]?.hash == snapshots["medium"]?.hash)
                #expect(Set(["automatic", "half", "double", "xx-small", "x-small", "small", "large", "x-large", "xx-large"].compactMap { snapshots[$0]?.hash }).count == 9)
                let half = try #require(snapshots["half"]?.chromaticInk?.red)
                let normal = try #require(snapshots["automatic"]?.chromaticInk?.red)
                let double = try #require(snapshots["double"]?.chromaticInk?.red)
                #expect(half < normal && normal < double)
            }
        }
    }
}
