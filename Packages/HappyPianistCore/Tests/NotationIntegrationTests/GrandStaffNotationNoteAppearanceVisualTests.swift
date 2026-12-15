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

private let cautionaryAccidentalProbe = NotationVisualRuleProbe(rule: "T3 cautionary parentheses", file: "note-semantics", source: "cautionary=\"yes\" parentheses=\"yes\"", control: "cautionary=\"no\" parentheses=\"no\"")
@MainActor
@Test
func notationPrintoutControlsMatchIndependentInkControls() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/printout-notation.musicxml"), encoding: .utf8)
    let positive = xml.replacingOccurrences(of: "print-dot=\"no\"", with: "print-dot=\"yes\"")
        .replacingOccurrences(of: "print-leger=\"no\"", with: "print-leger=\"yes\"")
    let dotsOnly = xml.replacingOccurrences(of: "print-leger=\"no\"", with: "print-leger=\"yes\"")
    let ledgerOnly = xml.replacingOccurrences(of: "print-dot=\"no\"", with: "print-dot=\"yes\"")
    let omittedDots = dotsOnly.replacingOccurrences(of: "<dot/><dot/>", with: "")
    let defaultPrint = positive.replacingOccurrences(of: " print-dot=\"yes\"", with: "")
        .replacingOccurrences(of: " print-leger=\"yes\"", with: "")
    for tick in [0, 2 * ScoreTimebase.ticksPerQuarter, 4 * ScoreTimebase.ticksPerQuarter] {
        let variants = try [xml, positive, dotsOnly, ledgerOnly, omittedDots, defaultPrint].map {
            try ruleVisualModel(xml: $0, tick: tick)
        }
        for width in [480.0, 800.0, 1600.0] {
            for theme: ColorScheme in [.light, .dark] {
                let snapshots = try variants.map {
                    try visualSnapshot(model: $0, scrollTick: Double(tick),
                        viewport: CGSize(width: width, height: 320), fullCanvas: true, colorScheme: theme)
                }
                #expect(snapshots.allSatisfy { $0.sampledInkPixelCount > 100 })
                #expect(snapshots[1].hash == snapshots[5].hash)
                #expect(snapshots[2].hash == snapshots[4].hash)
                if tick == 0 {
                    #expect(snapshots[0].hash != snapshots[1].hash)
                    #expect(snapshots[2].hash != snapshots[1].hash)
                    #expect(snapshots[3].hash != snapshots[1].hash)
                    #expect(snapshots[0].hash != snapshots[2].hash)
                    #expect(snapshots[0].hash != snapshots[3].hash)
                }
                print("NOTATION_PRINTOUT|tick=\(tick)|width=\(width)|theme=\(theme)|hashes=\(snapshots.map(\.hash).joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationHiddenPrintoutComponentsDrawOnlyIndependentInk() throws {
    for isRest in [false, true] {
        let content = isRest
            ? "<rest><display-step>C</display-step><display-octave>6</display-octave></rest>"
            : "<pitch><step>C</step><alter>1</alter><octave>6</octave></pitch>"
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>4</divisions>
        <time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
        <note print-object="no" print-dot="yes" print-leger="yes">\(content)<duration>6</duration>
        <voice>1</voice><type>quarter</type><dot/>\(isRest ? "" : "<accidental>sharp</accidental>")</note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>8</duration><voice>1</voice><type>half</type></note>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type></note>
        </measure></part></score-partwise>
        """
        let model = try ruleVisualModel(xml: xml, tick: 0)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                size: viewport, lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0
            )
            let source = presentation.notationLayout
            let viewportLayout = presentation.viewportLayout
            func control(dots: Bool, ledger: Bool) -> GrandStaffNotationPresentation {
                let layout = GrandStaffNotationLayout(
                    items: source.items.filter { dots || $0.tick != 0 },
                    chords: source.chords,
                    rests: source.rests.filter { dots || $0.tick != 0 },
                    ties: source.ties, slurs: source.slurs, tuplets: source.tuplets,
                    barlines: source.barlines, beams: source.beams,
                    ledgerLines: source.ledgerLines.filter { ledger || $0.tick != 0 },
                    marks: source.marks, wedges: source.wedges, attributeChanges: source.attributeChanges,
                    context: source.context, doubleTremolos: source.doubleTremolos, noteLines: source.noteLines
                )
                return GrandStaffNotationPresentation(
                    notationLayout: layout, viewportLayout: viewportLayout,
                    focusedHand: presentation.focusedHand, chordsByID: presentation.chordsByID,
                    itemsByChordID: Dictionary(grouping: layout.items, by: { $0.chordID ?? "" }),
                    beamedChordIDs: presentation.beamedChordIDs,
                    defaultScrollAnchorY: presentation.defaultScrollAnchorY
                )
            }
            #expect(source.chords.allSatisfy { $0.tick != 0 })
            for theme: ColorScheme in [.light, .dark] {
                let snapshots = try [control(dots: false, ledger: false),
                    control(dots: true, ledger: false), control(dots: false, ledger: true),
                    presentation].map {
                    try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: $0,
                        viewport: viewport, fullCanvas: true, capturePixels: true, colorScheme: theme)
                }
                let blank = try #require(snapshots[0].pixels)
                let dots = try #require(snapshots[1].pixels)
                let ledger = try #require(snapshots[2].pixels)
                let combined = try #require(snapshots[3].pixels)
                let pixelWidth = snapshots[0].width
                let height = snapshots[0].height
                try #require(snapshots.allSatisfy { $0.width == pixelWidth && $0.height == height })
                try #require([blank, dots, ledger, combined].allSatisfy { $0.count == pixelWidth * height * 4 })
                let comparison = blank.withUnsafeBytes { a in
                    dots.withUnsafeBytes { b in
                        ledger.withUnsafeBytes { c in
                            combined.withUnsafeBytes { d in
                                vector_compare_layers(a.bindMemory(to: UInt8.self).baseAddress,
                                    b.bindMemory(to: UInt8.self).baseAddress,
                                    c.bindMemory(to: UInt8.self).baseAddress,
                                    d.bindMemory(to: UInt8.self).baseAddress, pixelWidth, height)
                            }
                        }
                    }
                }
                let dotBounds = comparison.dots.bounds ?? .null
                let dotCount = comparison.dots.count
                let ledgerCount = comparison.ledgerCount
                let unexpectedPixels = comparison.unexpectedPixels
                #expect(dotCount > 0)
                #expect(dotBounds.width < viewportLayout.lineSpacing && dotBounds.height < viewportLayout.lineSpacing)
                if isRest {
                    #expect(ledgerCount == 0)
                } else {
                    #expect(ledgerCount > 0)
                    #expect(comparison.ledgerBands == 2)
                }
                #expect(unexpectedPixels == 0)
                print("NOTATION_HIDDEN_PRINTOUT|rest=\(isRest)|width=\(width)|theme=\(theme)|dot=\(dotCount)|dotBounds=\(dotBounds.size)|ledger=\(ledgerCount)|rows=\(comparison.ledgerRows)|unexpected=\(unexpectedPixels)|hashes=\(snapshots.map(\.hash).joined(separator: ","))")
            }
        }
    }
}



@MainActor
@Test
func notationWrittenBeamStylesUseIndependentLevelAndHookInk() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/cross-measure-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    func styled(_ primary: String, _ secondary: String) -> String {
        xml.replacingOccurrences(of: "<beam number=\"1\" fan=\"accel\">begin</beam>",
            with: "<beam number=\"1\" fan=\"accel\" color=\"\(primary)\" id=\"primary-beam\">begin</beam>")
            .replacingOccurrences(of: "<beam number=\"2\">begin</beam>",
            with: "<beam number=\"2\" color=\"\(secondary)\" id=\"secondary-beam\">begin</beam>")
    }
    let full = styled("#FF0000", "#0000FF")
    let halfPrimary = styled("#80FF0000", "#0000FF")
    let halfSecondary = styled("#FF0000", "#800000FF")
    let clearPrimary = styled("#00FF0000", "#0000FF")
    let clearSecondary = styled("#FF0000", "#000000FF")
    let idsOnly = full.replacingOccurrences(of: #" color="[^"]+""#, with: "", options: .regularExpression)
    for pass in 0..<2 {
        let tick = (pass * 2 + 1) * ScoreTimebase.ticksPerQuarter
        for (width, theme) in [(480, ColorScheme.light), (800, .dark), (1600, .light),
                               (480, .dark), (800, .light), (1600, .dark)] {
            func render(_ input: String) throws -> VisualSnapshot {
                let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(input.utf8))
                let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
                let plan = makeTestScorePerformancePlan(from: expanded)
                let projection = try ScoreNotationProjection(sourceScore: source).associatingPerformance(
                    plan: plan, sourceScore: source, performedScore: expanded)
                let timeline = try MusicXMLCoreMapping.attributeTimeline(expanded)
                let model = VisualNotationModel(measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), projection: projection,
                    overlay: .empty, context: GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick))
                return try visualSnapshot(model: model, scrollTick: Double(tick),
                    viewport: CGSize(width: width, height: 320), fullCanvas: true,
                    inspectColors: true, colorScheme: theme)
            }
            let base = try render(full)
            let halfRed = try render(halfPrimary)
            let halfBlue = try render(halfSecondary)
            let noRed = try render(clearPrimary)
            let noBlue = try render(clearSecondary)
            let onlyIDs = try render(idsOnly)
            let plain = try render(xml)
            let red = try #require(base.chromaticInk?.red)
            let blue = try #require(base.chromaticInk?.blueOverGreen)
            let reducedRed = try #require(halfRed.chromaticInk?.red)
            let reducedBlue = try #require(halfBlue.chromaticInk?.blueOverGreen)
            #expect(red > reducedRed && reducedRed > 0)
            #expect(blue > reducedBlue && reducedBlue > 0)
            #expect(noRed.chromaticInk?.red == 0)
            #expect(noBlue.chromaticInk?.blueOverGreen == 0)
            #expect((noRed.chromaticInk?.blueOverGreen ?? 0) > 0)
            #expect((noBlue.chromaticInk?.red ?? 0) > 0)
            #expect(onlyIDs.hash == plain.hash)
            print("NOTATION_BEAM_STYLE|pass=\(pass)|width=\(width)|theme=\(theme)|red=\(red),\(reducedRed)|blue=\(blue),\(reducedBlue)|hashes=\([base,halfRed,halfBlue,noRed,noBlue,onlyIDs,plain].map(\.hash).joined(separator: ","))")
        }
    }

    let hookURL = testFixtureURL("NotationFidelity/ReferenceScores/written-beam-notation.musicxml")
    let hookXML = try String(contentsOf: hookURL, encoding: .utf8)
    let neutral = hookXML.replacingOccurrences(of: #" color="[^"]+""#, with: "", options: .regularExpression)
    let forward = neutral.replacingOccurrences(of: #"id="beam-0-8">forward hook"#,
        with: ##"id="beam-0-8" color="#FF0000">forward hook"##)
    let backward = forward.replacingOccurrences(of: #"id="beam-3-8">backward hook"#,
        with: ##"id="beam-3-8" color="#0000FF">backward hook"##)
    for width in [480.0, 800.0, 1600.0] {
        func renderHook(_ input: String) throws -> VisualSnapshot {
            try visualSnapshot(model: ruleVisualModel(xml: input, tick: 0), scrollTick: 0,
                viewport: CGSize(width: width, height: 320), fullCanvas: true, inspectColors: true)
        }
        let plain = try renderHook(neutral)
        let redOnly = try renderHook(forward)
        let both = try renderHook(backward)
        #expect(plain.chromaticInk?.red == 0 && plain.chromaticInk?.blueOverGreen == 0)
        #expect((redOnly.chromaticInk?.red ?? 0) > 0 && redOnly.chromaticInk?.blueOverGreen == 0)
        #expect((both.chromaticInk?.red ?? 0) > 0 && (both.chromaticInk?.blueOverGreen ?? 0) > 0)
        #expect(both.hash != redOnly.hash && redOnly.hash != plain.hash)
        print("NOTATION_BEAM_HOOK_STYLE|width=\(width)|hashes=\([plain,redOnly,both].map(\.hash).joined(separator: ","))")
    }
}

@MainActor
@Test
func notationAugmentationDotsUseIndependentWrittenInk() throws {
    let metrics = GrandStaffEngravingMetrics()
    for isRest in [false, true] {
        for onLine in [false, true] {
            for hidden in [false, true] {
                for (width, staff, theme) in [(480, 1, ColorScheme.light), (480, 2, .dark),
                    (800, 1, .dark), (800, 2, .light), (1600, 1, .light), (1600, 2, .dark)] {
                    let pitch = staff == 1 ? (onLine ? ("B", 4) : ("C", 5)) : (onLine ? ("D", 3) : ("E", 3))
                    let content = isRest
                        ? "<rest><display-step>\(pitch.0)</display-step><display-octave>\(pitch.1)</display-octave></rest>"
                        : "<pitch><step>\(pitch.0)</step><octave>\(pitch.1)</octave></pitch>"
                    let viewport = CGSize(width: width, height: 320)
                    func render(_ first: String, _ second: String, suppressed: Bool = false) throws -> VisualSnapshot {
                        let body = hidden ? "print-object=\"no\"" : ""
                        let xml = """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1"><attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
                        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                        <note \(body) print-dot="\(suppressed ? "no" : "yes")">\(content)<duration>14</duration><voice>1</voice><type>quarter</type>
                        <dot \(first)/><dot \(second)/><staff>\(staff)</staff></note>
                        <note><pitch><step>G</step><octave>4</octave></pitch><duration>16</duration><voice>1</voice><type>half</type><staff>1</staff></note>
                        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>16th</type><staff>1</staff></note>
                        </measure></part></score-partwise>
                        """
                        let model = try ruleVisualModel(xml: xml, tick: 0)
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                            size: viewport, lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                        let layout = presentation.notationLayout
                        let dots = isRest ? layout.rests.first(where: { $0.tick == 0 })?.augmentationDots
                            : layout.items.first(where: { $0.tick == 0 })?.augmentationDots
                        #expect((dots?.count ?? 0) == (suppressed ? 0 : 2))
                        if !suppressed {
                            #expect(dots?.first?.argb == 0xffff0000)
                            #expect(dots?.allSatisfy { $0.inkBounds(metrics: metrics) != nil } == true)
                        }
                        return try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                    }
                    let first = ##"color="#FF0000" default-x="30" placement="above""##
                    let second = ##"color="#0000FF" default-x="75" placement="below""##
                    let base = try render(first, second)
                    let moved = try render(first + #" relative-x="10" relative-y="10""#, second)
                    let placement = try render(first.replacingOccurrences(of: "above", with: "below"), second)
                    let larger = try render(first, second + #" font-size="18""#)
                    let half = try render(first, second.replacingOccurrences(of: "#0000FF", with: "#800000FF"))
                    let transparent = try render(first, second.replacingOccurrences(of: "#0000FF", with: "#000000FF"))
                    let suppressed = try render(first, second, suppressed: true)

                    let red = try visualColoredBounds(base, red: true)
                    let blue = try visualColoredBounds(base, red: false)
                    let movedRed = try visualColoredBounds(moved, red: true)
                    let placedRed = try visualColoredBounds(placement, red: true)
                    let largerBlue = try visualColoredBounds(larger, red: false)
                    #expect(!red.isNull && !blue.isNull)
                    #expect(abs(movedRed.midX - red.midX - 14) <= 1)
                    #expect(abs(abs(movedRed.midY - red.midY) - 14) <= 1)
                    #expect(try visualColoredBounds(moved, red: false) == blue)
                    if onLine {
                        #expect(abs(abs(placedRed.midY - red.midY) - 14) <= 1)
                    } else {
                        #expect(base.hash == placement.hash)
                    }
                    #expect(abs(largerBlue.width - blue.width * 2) <= 2)
                    #expect(abs(largerBlue.height - blue.height * 2) <= 2)
                    #expect(try visualColoredBounds(larger, red: true) == red)
                    let baseBlue = try #require(base.chromaticInk?.blue)
                    let halfBlue = try #require(half.chromaticInk?.blue)
                    #expect(baseBlue > halfBlue && halfBlue > 0)
                    #expect((transparent.chromaticInk?.blue ?? -1) == 0)
                    #expect(transparent.chromaticInk?.red == base.chromaticInk?.red)
                    #expect((suppressed.chromaticInk?.red ?? -1) == 0 && (suppressed.chromaticInk?.blue ?? -1) == 0)
                    print("NOTATION_DOT_STYLE|rest=\(isRest)|line=\(onLine)|hidden=\(hidden)|staff=\(staff)|width=\(width)|theme=\(theme)|red=\(red)|blue=\(blue)|moved=\(movedRed)|large=\(largerBlue)|alpha=\(baseBlue),\(halfBlue)|hashes=\([base,moved,placement,larger,half,transparent,suppressed].map(\.hash).joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationWrittenStemsUseIndependentColorAndEndpoints() throws {
    for direction in ["up", "down"] {
        for staff in [1, 2] {
            for beamed in [false, true] {
                for (width, theme) in [(480, ColorScheme.light), (800, .dark), (1600, .light)] {
                    func render(_ attrs: String, hidden: Bool = false) throws -> VisualSnapshot {
                        let pitch = "<pitch><step>C</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
                        let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                        let beam = beamed ? "<beam number=\"1\">begin</beam>" : ""
                        let following = beamed
                            ? "<note>\(pitch)<duration>2</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff><beam number=\"1\">end</beam></note>" : ""
                        let xml = """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
                        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                        <note\(visibility)>\(pitch)<duration>\(beamed ? 2 : 4)</duration><voice>1</voice><type>\(beamed ? "eighth" : "quarter")</type><stem \(attrs)>\(direction)</stem><staff>\(staff)</staff>\(beam)</note>\(following)
                        <note><rest/><duration>12</duration><voice>1</voice><type>half</type><dot/><staff>\(staff)</staff></note>
                        </measure></part></score-partwise>
                        """
                        let model = try ruleVisualModel(xml: xml, tick: 0)
                        return try visualSnapshot(model: model, scrollTick: 0,
                            viewport: CGSize(width: width, height: 320), fullCanvas: true,
                            inspectColors: true, capturePixels: true, colorScheme: theme)
                    }
                    let opaque = ##"color="#FF0000""##
                    let base = try render(opaque)
                    let half = try render(##"color="#80FF0000""##)
                    let transparent = try render(##"color="#00FF0000""##)
                    let extended = try render(opaque + #" relative-y="15""#)
                    let shortened = try render(opaque + #" relative-y="-15""#)
                    let reversed = try render(opaque + #" relative-y="-100""#)
                    let slanted = try render(opaque + #" relative-x="10""#)
                    let hidden = try render(opaque, hidden: true)
                    let hiddenPlain = try render("", hidden: true)
                    let red = try #require(base.chromaticInk?.red)
                    let halfRed = try #require(half.chromaticInk?.red)
                    #expect(red > halfRed && halfRed > 0)
                    #expect(transparent.chromaticInk?.red == 0)
                    #expect(hidden.chromaticInk?.red == 0)
                    #expect(hidden.hash == hiddenPlain.hash)
                    let baseBounds = try visualColoredBounds(base)
                    let extendedBounds = try visualColoredBounds(extended)
                    let shortenedBounds = try visualColoredBounds(shortened)
                    let slantedBounds = try visualColoredBounds(slanted)
                    #expect(!baseBounds.isNull)
                    #expect(extendedBounds.height > baseBounds.height)
                    if !beamed {
                        #expect(abs(extendedBounds.height - baseBounds.height - 21) <= 2)
                        #expect(abs(baseBounds.height - shortenedBounds.height - 21) <= 2)
                    }
                    #expect(try visualColoredBounds(reversed).size == baseBounds.size)
                    #expect(slantedBounds.width > baseBounds.width)
                    print("NOTATION_STEM_STYLE|direction=\(direction)|staff=\(staff)|beam=\(beamed)|width=\(width)|theme=\(theme)|base=\(baseBounds)|extended=\(extendedBounds)|shortened=\(shortenedBounds)|slanted=\(slantedBounds)|alpha=\(red),\(halfRed)|hashes=\([base,half,transparent,extended,shortened,reversed,slanted,hidden,hiddenPlain].map(\.hash).joined(separator: ","))")
                }
            }
        }
    }
}


@MainActor
@Test
func notationNoteColorInheritsIntoNativeInkWithIndependentOverrides() throws {
    for staff in [1, 2] {
        for rest in [false, true] {
            for width in [480.0, 800.0, 1600.0] {
                for theme: ColorScheme in [.light, .dark] {
                    func render(parent: String? = nil, component: String? = nil,
                                hidden: Bool = false, printDots: Bool = true,
                                explicitStem: Bool = true) throws -> VisualSnapshot {
                        let parentAttr = parent.map { " color=\"\($0)\"" } ?? ""
                        let componentAttr = component.map { " color=\"\($0)\"" } ?? ""
                        let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                        let pitch = "<pitch><step>F</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
                        let body = rest ? "<rest/>" : pitch
                        let accidental = rest ? "" : "<accidental\(componentAttr)>sharp</accidental>"
                        let stem = rest || !explicitStem ? "" : "<stem\(componentAttr)>up</stem>"
                        let head = rest ? "" : "<notehead\(componentAttr)>normal</notehead>"
                        let xml = """
                        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                        <part id="P1"><measure number="1" implicit="yes">
                        <attributes><divisions>8</divisions><time><beats>3</beats><beat-type>8</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                        <note\(parentAttr)\(visibility) print-dot="\(printDots ? "yes" : "no")">\(body)<duration>6</duration><voice>1</voice><type>eighth</type><dot\(componentAttr)/>\(accidental)\(stem)\(head)<staff>\(staff)</staff></note>
                        </measure></part></score-partwise>
                        """
                        return try visualSnapshot(model: ruleVisualModel(xml: xml, tick: 0), scrollTick: 0,
                            viewport: CGSize(width: width, height: 320), fullCanvas: true,
                            inspectColors: true, colorScheme: theme)
                    }
                    let plain = try render()
                    let red = try render(parent: "#FF0000")
                    let half = try render(parent: "#80FF0000")
                    let clear = try render(parent: "#00FF0000")
                    let blueChild = try render(parent: "#FF0000", component: "#0000FF")
                    let clearChild = try render(parent: "#FF0000", component: "#00000000")
                    let blueOnly = try render(parent: "#00FF0000", component: "#0000FF")
                    let invalidChild = try render(parent: "#FF0000", component: "#invalid")
                    let invalidParent = try render(parent: "#invalid")
                    let hidden = try render(parent: "#FF0000", hidden: true)
                    let hiddenComponent = try render(component: "#FF0000", hidden: true)
                    let hiddenNoDots = try render(parent: "#FF0000", hidden: true, printDots: false)
                    let hiddenPlain = try render(hidden: true, printDots: false)
                    let redInk = try #require(red.chromaticInk?.red)
                    let halfInk = try #require(half.chromaticInk?.red)
                    let partialRed = try #require(blueChild.chromaticInk?.red)
                    let partialBlue = try #require(blueChild.chromaticInk?.blue)
                    #expect(plain.chromaticInk?.red == 0 && plain.chromaticInk?.blue == 0)
                    #expect(redInk > halfInk && halfInk > 0)
                    #expect(clear.chromaticInk?.red == 0)
                    #expect(clear.hash != plain.hash)
                    #expect(partialRed > 0 && partialRed < redInk && partialBlue > 0)
                    #expect((clearChild.chromaticInk?.red ?? 0) > 0 && clearChild.chromaticInk?.blue == 0)
                    #expect(blueOnly.chromaticInk?.red == 0 && (blueOnly.chromaticInk?.blue ?? 0) > 0)
                    #expect(invalidChild.hash == red.hash)
                    #expect(invalidParent.hash == plain.hash)
                    #expect(hidden.hash == hiddenComponent.hash)
                    #expect((hidden.chromaticInk?.red ?? 0) > 0)
                    #expect(hiddenNoDots.hash == hiddenPlain.hash && hiddenNoDots.chromaticInk?.red == 0)
                    if !rest {
                        let automatic = try render(parent: "#FF0000", explicitStem: false)
                        #expect((automatic.chromaticInk?.red ?? 0) > 0)
                        print("NOTATION_NOTE_COLOR_AUTO|staff=\(staff)|width=\(width)|theme=\(theme)|hash=\(automatic.hash)")
                    }
                    print("NOTATION_NOTE_COLOR|staff=\(staff)|rest=\(rest)|width=\(width)|theme=\(theme)|red=\(redInk),\(halfInk)|override=\(partialRed),\(partialBlue)|hashes=\([plain,red,half,clear,blueChild,clearChild,blueOnly,invalidChild,invalidParent,hidden,hiddenComponent,hiddenNoDots,hiddenPlain].map(\.hash).joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationOrdinaryAccidentalsUseIndependentSizeAndPositionInk() throws {
    let metrics = GrandStaffEngravingMetrics()
    let fixed = #" default-x="-25" default-y="20""#
    let controls: [(String, String, Bool)] = [
        ("automatic", "", false),
        ("relative", #" relative-x="-10" relative-y="10""#, false),
        ("absolute", fixed, false),
        ("equivalent", #" default-x="-30" relative-x="5" default-y="10" relative-y="10""#, false),
        ("full", fixed + #" size="full""#, false),
        ("cue", fixed + #" size="cue""#, false),
        ("grace-cue", fixed + #" size="grace-cue""#, false),
        ("large", fixed + #" size="large""#, false),
        ("half", fixed + #" size="full" font-size="4.5""#, false),
        ("double", fixed + #" size="full" font-size="18""#, false),
        ("css", fixed + #" size="full" font-size="x-large""#, false),
        ("far", #" default-x="-25" default-y="90""#, false),
        ("invalid", #" size="invalid" font-size="invalid" relative-x="nan" default-y="inf""#, false),
        ("zero", #" font-size="0""#, false),
        ("hidden", fixed + #" size="large" font-size="18""#, true),
        ("hidden-plain", "", true)
    ]
    for staff in [1, 2] {
        for noteSize in [ScoreNoteSize.full, .cue, .graceCue, .large] {
            let models = try controls.map { name, attributes, hidden in
                let visibility = hidden ? #" print-object="no" print-spacing="no""# : ""
                return (name, try ruleVisualModel(xml: """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <note\(visibility)><pitch><step>F</step><alter>1</alter><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>4</duration><voice>1</voice><type size="\(noteSize.rawValue)">quarter</type><accidental parentheses="yes" bracket="yes" color="#FF0000"\(attributes)>sharp</accidental><staff>\(staff)</staff></note>
                    </measure></part></score-partwise>
                    """, tick: 0), hidden)
            }
            for width in [480, 800, 1600] {
                for theme in [ColorScheme.light, .dark] {
                    let viewport = CGSize(width: width, height: 320)
                    var hashes: [String: String] = [:]
                    var boxes: [String: CGRect] = [:]
                    var staffRelativeY: [String: CGFloat] = [:]
                    var scales: [String: Double] = [:]
                    for (name, model, hidden) in models {
                        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(size: viewport,
                            lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                        let snapshot = try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                            viewport: viewport, fullCanvas: true, inspectColors: true, capturePixels: true, colorScheme: theme)
                        hashes[name] = snapshot.hash
                        let box = try visualColoredBounds(snapshot)
                        if hidden {
                            #expect(box.isNull && snapshot.chromaticInk?.red == 0)
                            continue
                        }
                        let item = try #require(presentation.notationLayout.items.first)
                        let placement = try #require(item.accidentalLayout)
                        if name == "zero" {
                            #expect(placement.scale == 0)
                            #expect(placement.bounds.width == 0 && placement.bounds.height == 0)
                            #expect(box.isNull && snapshot.chromaticInk?.red == 0)
                            continue
                        }
                        let layout = presentation.viewportLayout
                        let bottom = layout.yPosition(staffStep: 0, staffNumber: staff) + layout.canvasYOffset
                        #expect(!box.isNull, "\(name) / \(staff) / \(noteSize) / \(width) / \(theme)")
                        #expect(abs(box.width - placement.bounds.width * layout.lineSpacing) <= 3)
                        #expect(abs(box.height - placement.bounds.height * layout.lineSpacing) <= 3)
                        #expect(abs(box.minY - (bottom - placement.bounds.maxY * layout.lineSpacing)) <= 3)
                        #expect(bottom - placement.bounds.maxY * layout.lineSpacing >= 0)
                        #expect(bottom - placement.bounds.minY * layout.lineSpacing <= layout.requiredHeight)
                        boxes[name] = box
                        staffRelativeY[name] = box.minY - bottom
                        scales[name] = placement.scale
                    }
                    let automatic = try #require(boxes["automatic"])
                    let relative = try #require(boxes["relative"])
                    #expect(abs(relative.minX - automatic.minX + 14) <= 2)
                    #expect(abs((staffRelativeY["relative"] ?? 0) - (staffRelativeY["automatic"] ?? 0) + 14) <= 2)
                    #expect(hashes["absolute"] == hashes["equivalent"])
                    #expect(hashes["automatic"] == hashes["invalid"])
                    #expect(hashes["hidden"] == hashes["hidden-plain"])
                    #expect(scales["automatic"] == metrics.glyphScale(size: noteSize))
                    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] { #expect(scales[size.rawValue] == metrics.glyphScale(size: size)) }
                    #expect(scales["half"] == 0.5 && scales["double"] == 2 && scales["css"] == 1.44)
                    #expect((boxes["double"]?.width ?? 0) > (boxes["full"]?.width ?? 0))
                    #expect((boxes["half"]?.height ?? 0) < (boxes["full"]?.height ?? 0))
                    print("NOTATION_ACCIDENTAL_STYLE|staff=\(staff)|size=\(noteSize.rawValue)|width=\(width)|theme=\(theme)|automatic=\(automatic)|relative=\(relative)|full=\(boxes["full"] ?? .null)|double=\(boxes["double"] ?? .null)|hashes=\(controls.compactMap { hashes[$0.0] }.joined(separator: ","))")
                }
            }
        }
    }
}

@MainActor
@Test
func notationDoubleStemsAndRestStemletsUseConnectedNativeInk() throws {
    func chromaticPixels(_ snapshot: VisualSnapshot, red: Bool) throws -> Set<Int> {
        let bytes = try #require(snapshot.pixels)
        return bytes.withUnsafeBytes {
            Set(notationPixelIndices($0, width: snapshot.width, height: snapshot.height,
                predicate: red ? VectorPixelRedDominant : VectorPixelBlue, contrast: 8).indices)
        }
    }
    for staff in [1, 2] {
        for (width, theme) in [(480, ColorScheme.light), (800, .dark), (1600, .light)] {
            let pitch = "<pitch><step>C</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
            let attrs = "<attributes><divisions>8</divisions><time><beats>3</beats><beat-type>8</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
            func render(notes: String, tick: Int = 0) throws -> VisualSnapshot {
                let xml = """
                <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                <part id="P1"><measure number="1" implicit="yes">\(attrs)\(notes)</measure></part></score-partwise>
                """
                return try visualSnapshot(model: ruleVisualModel(xml: xml, tick: tick),
                    scrollTick: Double(tick), viewport: CGSize(width: width, height: 320), fullCanvas: true,
                    inspectColors: true, capturePixels: true, colorScheme: theme)
            }
            func double(_ direction: String, color: String, kind: String, hidden: Bool = false) throws -> VisualSnapshot {
                let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                return try render(notes: """
                <note\(visibility)>\(pitch)<duration>\(kind == "quarter" ? 8 : 4)</duration><voice>1</voice><type>\(kind)</type>
                <stem color="\(color)">\(direction)</stem><staff>\(staff)</staff></note>
                """)
            }
            for kind in ["quarter", "eighth"] {
                let up = try double("up", color: "#FF0000", kind: kind)
                let down = try double("down", color: "#FF0000", kind: kind)
                let both = try double("double", color: "#FF0000", kind: kind)
                let half = try double("double", color: "#80FF0000", kind: kind)
                let clear = try double("double", color: "#00FF0000", kind: kind)
                let hidden = try double("double", color: "#FF0000", kind: kind, hidden: true)
                let none = try double("none", color: "#FF0000", kind: kind, hidden: true)
                let red = try #require(both.chromaticInk?.red)
                let redHalf = try #require(half.chromaticInk?.red)
                let upInk = try #require(up.chromaticInk?.red)
                let downInk = try #require(down.chromaticInk?.red)
                #expect(upInk > 0 && downInk > 0)
                #expect(red > max(upInk, downInk) * 3 / 2)
                #expect(redHalf > 0 && redHalf < red)
                #expect(clear.chromaticInk?.red == 0)
                #expect(hidden.chromaticInk?.red == 0 && hidden.hash == none.hash)
                let pixels = try chromaticPixels(both, red: true)
                // The two shafts occupy distinct horizontal attachment sides.
                let columns = Set(pixels.map { $0 % both.width })
                let left = try #require(columns.min())
                let right = try #require(columns.max())
                #expect(right - left >= 8)
                print("NOTATION_DOUBLE_STEM|staff=\(staff)|kind=\(kind)|width=\(width)|theme=\(theme)|red=\(red)|half=\(redHalf)|hashes=\([up,down,both,half,clear,hidden,none].map(\.hash).joined(separator: ","))")
            }
            for direction in ["up", "down"] {
                func stemlet(_ stem: String, hidden: Bool = false) throws -> VisualSnapshot {
                    let visibility = hidden ? " print-object=\"no\" print-spacing=\"no\"" : ""
                    let note = "<note>\(pitch)<duration>4</duration><voice>1</voice><type>eighth</type><stem>\(direction)</stem><staff>\(staff)</staff>"
                    return try render(notes: """
                    \(note)<beam number="1" color="#0000FF">begin</beam></note>
                    <note\(visibility)><rest/><duration>4</duration><voice>1</voice><type>eighth</type>\(stem)<staff>\(staff)</staff><beam number="1">continue</beam></note>
                    \(note)<beam number="1">end</beam></note>
                    """, tick: ScoreTimebase.ticksPerQuarter / 2)
                }
                let absent = try stemlet("")
                let none = try stemlet("<stem>none</stem>")
                let short = try stemlet("<stem color=\"#FF0000\">\(direction)</stem>")
                let half = try stemlet("<stem color=\"#80FF0000\">\(direction)</stem>")
                let clear = try stemlet("<stem color=\"#00FF0000\">\(direction)</stem>")
                let hidden = try stemlet("<stem color=\"#FF0000\">\(direction)</stem>", hidden: true)
                let hiddenAbsent = try stemlet("", hidden: true)
                #expect(absent.hash == none.hash)
                #expect(hidden.hash == hiddenAbsent.hash && hidden.chromaticInk?.red == 0)
                #expect(clear.chromaticInk?.red == 0)
                let red = try #require(short.chromaticInk?.red)
                let redHalf = try #require(half.chromaticInk?.red)
                #expect(red > redHalf && redHalf > 0)
                let redPixels = try chromaticPixels(short, red: true)
                let bluePixels = try chromaticPixels(short, red: false)
                let rows = Set(redPixels.map { $0 / short.width })
                let span = (rows.max() ?? 0) - (rows.min() ?? 0)
                #expect(span >= 8 && span <= 22)
                // A genuinely attached short stem touches primary beam ink.
                let touches = redPixels.contains { index in
                    (-2...2).contains { dy in
                        (-2...2).contains { dx in bluePixels.contains(index + dy * short.width + dx) }
                    }
                }
                #expect(touches)
                print("NOTATION_REST_STEMLET|staff=\(staff)|direction=\(direction)|width=\(width)|theme=\(theme)|red=\(red)|half=\(redHalf)|span=\(span)|connected=\(touches)|hashes=\([absent,none,short,half,clear,hidden,hiddenAbsent].map(\.hash).joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationInvisibleSpacingChangesOnlyRhythmicPlacement() throws {
    for isRest in [false, true] {
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            for theme: ColorScheme in [.light, .dark] {
                func snapshot(_ spacing: String) throws -> (VisualSnapshot, Double) {
                    let body = isRest ? "<rest/>" : "<pitch><step>B</step><octave>4</octave></pitch>"
                    let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
                    <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type></note>
                    <note print-object="no" \(spacing)>\(body)<duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
                    <note><pitch><step>A</step><octave>4</octave></pitch><duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
                    </measure></part></score-partwise>
                    """
                    let model = try ruleVisualModel(xml: xml, tick: 0)
                    let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                        size: viewport, lineSpacing: 14, prepared: model.prepared, overlay: model.overlay, context: model.context, focusedHand: nil, scrollTick: 0)
                    let layout = presentation.notationLayout
                    #expect(layout.items.count == 2 && layout.rests.isEmpty)
                    let first = try #require(layout.items.first)
                    let last = try #require(layout.items.last)
                    return (try visualSnapshot(model: model, scrollTick: 0, preparedPresentation: presentation,
                        viewport: viewport, fullCanvas: true, colorScheme: theme),
                        last.xPosition - first.xPosition)
                }
                let automatic = try snapshot("")
                let reserve = try snapshot("print-spacing=\"yes\"")
                let collapse = try snapshot("print-spacing=\"no\"")
                #expect(automatic.0.hash == reserve.0.hash)
                #expect(automatic.1 == reserve.1 && reserve.1 > collapse.1)
                #expect(reserve.0.hash != collapse.0.hash)
                print("NOTATION_INVISIBLE_SPACING|rest=\(isRest)|width=\(width)|theme=\(theme)|reserved=\(reserve.1)|collapsed=\(collapse.1)|hashes=\([automatic.0.hash,reserve.0.hash,collapse.0.hash].joined(separator: ","))")
            }
        }
    }
}

@MainActor
@Test
func notationOmittedTypesMatchExplicitRhythmInk() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/omitted-type-notation.musicxml"), encoding: .utf8)
    let omitted = xml.replacingOccurrences(of: "<type>[^<]+</type>", with: "", options: .regularExpression)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let omission = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(omitted.utf8))
    #expect(makeTestScorePerformancePlan(from: score).noteEvents == makeTestScorePerformancePlan(from: omission).noteEvents)
    for tick in [0, ScoreTimebase.ticksPerQuarter, 3 * ScoreTimebase.ticksPerQuarter] {
        let explicit = try ruleVisualModel(xml: xml, tick: tick)
        let inferred = try ruleVisualModel(xml: omitted, tick: tick)
        #expect(inferred.projection.fallbacks.isEmpty)
        for width in [480.0, 800.0, 1600.0] {
            for theme: ColorScheme in [.light, .dark] {
                let viewport = CGSize(width: width, height: 320)
                let actual = try visualSnapshot(model: inferred, scrollTick: Double(tick), viewport: viewport, fullCanvas: true, colorScheme: theme)
                let control = try visualSnapshot(model: explicit, scrollTick: Double(tick), viewport: viewport, fullCanvas: true, colorScheme: theme)
                #expect(actual.sampledInkPixelCount > 100 && actual.hash == control.hash)
                print("NOTATION_OMITTED_TYPE|tick=\(tick)|width=\(width)|theme=\(theme)|source=\(actual.hash)|control=\(control.hash)")
            }
        }
    }
}

@MainActor
@Test
func notationCueSizeIsIndependentOfCueSilence() throws {
    // A cue note already defaults to cue size; only an explicit full override changes ink.
    try compareNotationSourceRulePixels(.init(
        rule: "T3 cue size explicit vs full", file: "note-semantics",
        source: " size=\"cue\"", control: " size=\"full\"", secondMeasure: true
    ))
    try compareNotationSourceRulePixels(.init(
        rule: "T3 cue size explicit vs implicit", file: "note-semantics",
        source: " size=\"cue\"", control: "", secondMeasure: true, expectsDifference: false
    ))
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/cue-notation.musicxml"), encoding: .utf8)
    let probes: [(String, Int, String, String)] = [
        ("cue-full", 1, "size=\"full\">quarter", "size=\"cue\">quarter"),
        ("sounding-small", 2, "<step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type size=\"cue\">",
            "<step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type size=\"full\">"),
        ("large", 3, "size=\"large\">quarter", "size=\"full\">quarter"),
        ("grace-cue", 4, "<voice>1</voice><type>eighth</type></note>", "<voice>1</voice><type size=\"full\">eighth</type></note>"),
        ("grace-full", 5, "size=\"full\">eighth", "size=\"cue\">eighth"),
        ("rest", 7, "<rest/><duration>4</duration><voice>1</voice><type size=\"cue\">",
            "<rest/><duration>4</duration><voice>1</voice><type size=\"full\">")
    ]
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true,
        arpeggiateEnabled: true, wordsSemanticsEnabled: true))
    for (name, beat, token, replacement) in probes {
        try #require(xml.components(separatedBy: token).count == 2)
        let control = xml.replacingOccurrences(of: token, with: replacement)
        let controlScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(control.utf8))
        let controlPlan = makeTestScorePerformancePlan(from: controlScore, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true,
        arpeggiateEnabled: true, wordsSemanticsEnabled: true))
        #expect(plan.noteEvents == controlPlan.noteEvents)
        let tick = beat * ScoreTimebase.ticksPerQuarter
        let sourceModel = try ruleVisualModel(xml: xml, tick: tick)
        let controlModel = try ruleVisualModel(xml: control, tick: tick)
        for width in [480.0, 800.0, 1600.0] {
            let viewport = CGSize(width: width, height: 320)
            let actual = try visualSnapshot(model: sourceModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            let comparison = try visualSnapshot(model: controlModel, scrollTick: Double(tick), viewport: viewport, fullCanvas: true)
            #expect(actual.sampledInkPixelCount > 100 && comparison.sampledInkPixelCount > 100)
            #expect(actual.hash != comparison.hash, Comment(rawValue: name))
            print("NOTATION_CUE_SIZE_PROBE|\(name)|width=\(width)|source=\(actual.hash)|control=\(comparison.hash)")
        }
    }
}

@MainActor
@Test
func notationLegalNoteSymbolsAreNotOmitted() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/note-semantics.musicxml"), encoding: .utf8)
    let model = try ruleVisualModel(xml: xml, tick: 0)
    let layout = GrandStaffNotationLayoutService().makeLayout(
        prepared: model.prepared,
        context: model.context, viewportWidthStaffSpaces: 240
    )
    let diamond = try #require(model.projection.sourceNotes.first { $0.appearance.notehead == .shape(.diamond) })
    let occurrence = try #require(model.projection.performedOccurrences.first { $0.sourceNoteID == diamond.id })
    let diamondItem = try #require(layout.items.first { $0.occurrenceID == occurrence.id.description })
    #expect(diamondItem.noteheadGlyphToken == .noteheadDiamondBlack)
    let microtone = try #require(model.projection.sourceNotes.first { $0.writtenPitch?.alter == 0.5 })
    let microtoneOccurrence = try #require(model.projection.performedOccurrences.first { $0.sourceNoteID == microtone.id })
    let quarterSharp = try #require(layout.items.first { $0.occurrenceID == microtoneOccurrence.id.description })
    #expect(quarterSharp.displayedAccidental?.ink.glyphName == GrandStaffGlyphToken.accidentalQuarterToneSharpStein.rawValue)
    let sourceScore = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let cautionarySourceID = try #require(sourceScore.notes.first { $0.appearance.accidental.cautionary == true }?.sourceID)
    let cautionary = try #require(model.projection.sourceNotes.first { $0.id == MusicXMLCoreMapping.noteID(cautionarySourceID) })
    let cautionaryOccurrence = try #require(model.projection.performedOccurrences.first { $0.sourceNoteID == cautionary.id })
    let cautionaryItem = try #require(layout.items.first { $0.occurrenceID == cautionaryOccurrence.id.description })
    #expect(cautionaryItem.displayedAccidental?.ink.enclosures == [.accidentalParentheses])
    try compareNotationSourceRulePixels(cautionaryAccidentalProbe)
    try compareNotationSourceRulePixels(.init(
        rule: "T3 diamond notehead", file: "note-semantics",
        source: "<notehead>diamond</notehead>", control: "<notehead>normal</notehead>"
    ))
    try compareNotationSourceRulePixels(.init(
        rule: "T3 quarter-tone accidental", file: "note-semantics",
        source: ">quarter-sharp</accidental>", control: ">sharp</accidental>"
    ))

    let source = xml.replacingOccurrences(of: "<notehead>diamond</notehead>",
                                           with: "<notehead filled=\"no\" parentheses=\"yes\">diamond</notehead>")
        .replacingOccurrences(of: "cautionary=\"yes\" parentheses=\"yes\"",
                              with: "cautionary=\"yes\" parentheses=\"yes\" bracket=\"yes\"")
    let styled = try ruleVisualModel(xml: source, tick: 0)
    let styledLayout = GrandStaffNotationLayoutService().makeLayout(
        prepared: styled.prepared,
        context: styled.context, viewportWidthStaffSpaces: 240
    )
    let styledDiamond = try #require(styledLayout.items.first { $0.occurrenceID == diamondItem.occurrenceID })
    #expect(styledDiamond.noteheadGlyphToken == .noteheadDiamondHalf)
    #expect(styledDiamond.noteheadParenthesized)
    let styledAccidental = try #require(styledLayout.items.first { $0.occurrenceID == cautionaryItem.occurrenceID })
    #expect(styledAccidental.displayedAccidental?.ink.enclosures == [.accidentalParentheses, .accidentalBrackets])
    #expect(styled.projection.performedOccurrences == model.projection.performedOccurrences)
    #expect(styled.projection.sourceNotes.map(\.writtenPitch) == model.projection.sourceNotes.map(\.writtenPitch))
    #expect(styled.projection.sourceNotes.map(\.writtenDurationTicks) == model.projection.sourceNotes.map(\.writtenDurationTicks))

    let tick = Double(ScoreTimebase.ticksPerQuarter * 2)
    for width in [480.0, 800.0, 1600.0] {
        let viewport = CGSize(width: width, height: 320)
        let normalInk = try visualSnapshot(model: model, scrollTick: tick, viewport: viewport, fullCanvas: true)
        let styledInk = try visualSnapshot(model: styled, scrollTick: tick, viewport: viewport, fullCanvas: true)
        #expect(normalInk.hash != styledInk.hash)
        #expect(normalInk.sampledInkPixelCount > 100 && styledInk.sampledInkPixelCount > 100)
    }
}
