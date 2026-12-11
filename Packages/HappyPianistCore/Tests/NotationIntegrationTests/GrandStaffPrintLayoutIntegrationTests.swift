import CoreGraphics
import CryptoKit
import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import Practice
import SwiftUI
import Testing

private enum PrintLayoutCase: String, CaseIterable, Sendable {
    case pageBreak, systemBreak, pageNumber, blankPage
    case pageMargins, oddEvenMargins, systemMargins, systemDistance, topSystemDistance
    case staffDistance, defaultStaffDistance, staffSpacing, measureDistance, measureWidth
    case measureNumbers, implicitMeasureNumber, systemDividers
    case smallTopSystemDistance, pageDimensions, localPageLayout, nonNumericPageNumber
    case suppressedBreaks, nameDisplay, abbreviationDisplay, hiddenName
    case systemNumbering, noMeasureNumbering

    var defaults: String {
        switch self {
        case .pageMargins:
            "<page-layout><page-margins><left-margin>180</left-margin><right-margin>80</right-margin><top-margin>90</top-margin><bottom-margin>60</bottom-margin></page-margins></page-layout>"
        case .oddEvenMargins:
            "<page-layout><page-margins type=\"odd\"><left-margin>180</left-margin><right-margin>40</right-margin><top-margin>90</top-margin><bottom-margin>60</bottom-margin></page-margins><page-margins type=\"even\"><left-margin>40</left-margin><right-margin>180</right-margin><top-margin>90</top-margin><bottom-margin>60</bottom-margin></page-margins></page-layout>"
        case .pageDimensions:
            "<page-layout><page-height>1500</page-height><page-width>950</page-width></page-layout>"
        case .defaultStaffDistance:
            "<staff-layout number=\"2\"><staff-distance>120</staff-distance></staff-layout>"
        default: ""
        }
    }

    var firstPrint: String {
        switch self {
        case .measureNumbers, .implicitMeasureNumber:
            "<print><measure-numbering color=\"#FF0000\" font-size=\"14\" relative-y=\"10\">measure</measure-numbering></print>"
        case .pageNumber:
            "<print new-page=\"yes\" page-number=\"9\"/>"
        case .topSystemDistance:
            "<print><system-layout><top-system-distance>240</top-system-distance></system-layout></print>"
        case .smallTopSystemDistance:
            "<print><system-layout><top-system-distance>120</top-system-distance></system-layout></print>"
        case .nonNumericPageNumber:
            "<print new-page=\"yes\" page-number=\"iv\"/>"
        case .nameDisplay:
            "<print><part-name-display><display-text color=\"#FF0000\" font-weight=\"bold\">Piano B</display-text><accidental-text color=\"#FF0000\">flat</accidental-text></part-name-display></print>"
        case .hiddenName:
            "<print><part-name-display print-object=\"no\"><display-text color=\"#FF0000\">Invisible</display-text></part-name-display></print>"
        case .systemNumbering:
            "<print><measure-numbering color=\"#FF0000\" staff=\"2\">system</measure-numbering></print>"
        case .noMeasureNumbering:
            "<print><measure-numbering color=\"#FF0000\">none</measure-numbering></print>"
        case .staffDistance:
            "<print><staff-layout number=\"2\"><staff-distance>120</staff-distance></staff-layout></print>"
        case .staffSpacing:
            "<print staff-spacing=\"120\"/>"
        default: ""
        }
    }

    var secondPrint: String {
        switch self {
        case .localPageLayout:
            "<print new-page=\"yes\"><page-layout><page-height>1600</page-height><page-width>1000</page-width><page-margins><left-margin>160</left-margin><right-margin>120</right-margin><top-margin>100</top-margin><bottom-margin>80</bottom-margin></page-margins></page-layout></print>"
        case .suppressedBreaks:
            "<print new-page=\"no\" new-system=\"no\" page-number=\"99\" blank-page=\"1\"/>"
        case .abbreviationDisplay:
            "<print new-system=\"yes\"><part-abbreviation-display><display-text color=\"#FF0000\">Pno.</display-text></part-abbreviation-display></print>"
        case .pageBreak, .oddEvenMargins:
            "<print new-page=\"yes\"/>"
        case .blankPage:
            "<print new-page=\"yes\" blank-page=\"1\"/>"
        case .systemBreak:
            "<print new-system=\"yes\"/>"
        case .systemMargins:
            "<print new-system=\"yes\"><system-layout><system-margins><left-margin>80</left-margin><right-margin>50</right-margin></system-margins></system-layout></print>"
        case .systemDistance:
            "<print new-system=\"yes\"><system-layout><system-distance>180</system-distance></system-layout></print>"
        case .measureDistance:
            "<print><measure-layout><measure-distance>60</measure-distance></measure-layout></print>"
        case .systemDividers:
            "<print new-system=\"yes\"><system-layout><system-distance>90</system-distance><system-dividers><left-divider print-object=\"yes\" color=\"#FF0000\"/><right-divider print-object=\"yes\" color=\"#FF0000\"/></system-dividers></system-layout></print>"
        default: ""
        }
    }
}

private func printLayoutSource(_ variant: PrintLayoutCase?, timewise: Bool) throws -> MusicXMLScore {
    let defaults = "<defaults><scaling><millimeters>7</millimeters><tenths>40</tenths></scaling>\(variant?.defaults ?? "")</defaults>"
    let list = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let attributes = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    func note(_ step: String, _ octave: Int, _ staff: Int) -> String {
        "<note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>16</duration><voice>\(staff)</voice><type>whole</type><staff>\(staff)</staff></note>"
    }
    let measures = (1...3).map { number in
        let content = (number == 1 ? (variant?.firstPrint ?? "") + attributes : number == 2 ? variant?.secondPrint ?? "" : "")
            + note(["G", "A", "B"][number - 1], 4, 1) + "<backup><duration>16</duration></backup>" + note("F", 3, 2)
        let width = variant == .measureWidth && number == 2 ? " width=\"400\"" : ""
        let numbering = variant == .implicitMeasureNumber && number == 2 ? " implicit=\"yes\" text=\"ignored\"" :
            variant == .measureNumbers && number == 2 ? " text=\"2a\"" : ""
        return "<measure number=\"\(number)\"\(width)\(numbering)>" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let xml = "<\(root) version=\"4.0\">\(defaults)\(list)" + (timewise ? measures : "<part id=\"P1\">\(measures)</part>") + "</\(root)>"
    return try MusicXMLParser().parse(data: Data(xml.utf8))
}

private struct PaperInk {
    let staffLines: [Int]
    let red: Int
    let dark: Int
}

private func paperInk(_ image: CGImage) throws -> PaperInk {
    let width = image.width, height = image.height
    let bitmap = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
    bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let data = try #require(bitmap.data)
    let bytes = UnsafeRawBufferPointer(start: data, count: width * height * 4)
    var lines: [Int] = []
    var previousLine = -2
    var red = 0, dark = 0
    for y in 0..<height {
        var lineInk = 0
        for x in stride(from: 0, to: width, by: 2) {
            let i = (y * width + x) * 4
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            if max(r, g, b) < 245 { lineInk += 1; dark += 1 }
            if r > g + 30 && r > b + 30 { red += 1 }
        }
        if lineInk > width / 10 {
            if y > previousLine + 1 { lines.append(y) }
            previousLine = y
        }
    }
    return .init(staffLines: lines, red: red, dark: dark)
}

private func paperFingerprint(_ image: CGImage) throws -> String {
    let provider = try #require(image.dataProvider)
    let data = try #require(provider.data)
    return SHA256.hash(data: data as Data).map { String(format: "%02x", $0) }.joined()
}

@MainActor
@Test(arguments: PrintLayoutCase.allCases, [false, true])
private func writtenPrintLayoutChangesPaperWithoutChangingPerformance(
    variant: PrintLayoutCase, timewise: Bool
) async throws {
    let score = try printLayoutSource(variant, timewise: timewise)
    let baselineScore = try printLayoutSource(nil, timewise: timewise)
    let plan = makeTestScorePerformancePlan(from: score)
    let baselinePlan = makeTestScorePerformancePlan(from: baselineScore)
    #expect(plan.noteEvents == baselinePlan.noteEvents)
    let projection = ScoreNotationProjection(plan: plan, sourceScore: score)
    let baseline = ScoreNotationProjection(plan: baselinePlan, sourceScore: baselineScore)
    #expect(projection != baseline)
    func pages(_ score: MusicXMLScore, _ projection: ScoreNotationProjection) async throws -> [CGImage] {
        try await GrandStaffScorePaperRenderer.openingPages(
            projection: projection, measureSpans: score.measures,
            attributeTimeline: .init(timeSignatureEvents: score.timeSignatureEvents,
                keySignatureEvents: score.keySignatureEvents, clefEvents: score.clefEvents),
            title: "Layout control", composer: "Original fixture",
            size: CGSize(width: 900, height: 1250), maximumPages: 2)
    }
    let actual = try await pages(score, projection)
    let control = try await pages(baselineScore, baseline)
    #expect(control.count == 1)
    if [.pageBreak, .oddEvenMargins, .blankPage, .localPageLayout].contains(variant) {
        #expect(actual.count == 2)
    }
    let actualHashes = try actual.map(paperFingerprint)
    let controlHashes = try control.map(paperFingerprint)
    let unchanged: Set<PrintLayoutCase> = [.smallTopSystemDistance, .suppressedBreaks, .hiddenName, .noMeasureNumbering]
    if unchanged.contains(variant) {
        #expect(actualHashes == controlHashes)
    } else {
        #expect(actualHashes != controlHashes)
    }
    let written = projection.printLayout
    #expect(written.millimeters == 7 && written.tenths == 40)
    let first = written.measure(score.measures[0].sourceMeasureID)
    let second = written.measure(score.measures[1].sourceMeasureID)
    switch variant {
    case .topSystemDistance: #expect(first.system.topDistance == 24)
    case .smallTopSystemDistance: #expect(first.system.topDistance == 12)
    case .pageNumber: #expect(first.pageNumber == "9")
    case .nonNumericPageNumber: #expect(first.pageNumber == "iv")
    case .suppressedBreaks:
        #expect(second.newPage == false && second.newSystem == false && second.pageNumber == nil && second.blankPages == nil)
    case .pageDimensions: #expect(written.page.width == 95 && written.page.height == 150)
    case .localPageLayout:
        #expect(second.page.width == 100 && second.page.height == 160 && written.page.width == nil)
    case .measureWidth: #expect(second.width == 40)
    case .measureDistance: #expect(second.distance == 6)
    case .implicitMeasureNumber: #expect(second.isImplicit && second.label == "ignored")
    case .measureNumbers: #expect(second.label == "2a" && second.numbering?.frequency == .measure)
    case .systemNumbering: #expect(first.numbering?.staffNumber == 2 && second.numbering?.frequency == .system)
    case .hiddenName: #expect(first.partName?.isVisible == false)
    case .nameDisplay: #expect(first.partName?.runs.map(\.isAccidental) == [false, true])
    case .abbreviationDisplay: #expect(second.abbreviation?.runs.first?.text == "Pno.")
    default: break
    }
    if [.blankPage, .systemBreak, .pageBreak, .topSystemDistance, .smallTopSystemDistance,
        .staffDistance, .defaultStaffDistance, .staffSpacing, .measureNumbers, .implicitMeasureNumber,
        .systemNumbering, .systemDividers, .nameDisplay, .abbreviationDisplay, .hiddenName, .noMeasureNumbering].contains(variant) {
        let ink = try paperInk(actual[0])
        let reference = try paperInk(control[0])
        switch variant {
        case .blankPage:
            let blank = try paperInk(actual[1])
            #expect(blank.dark == 0 && blank.red == 0)
        case .systemBreak: #expect(ink.staffLines.count == 20)
        case .pageBreak:
            let next = try paperInk(actual[1])
            #expect(ink.staffLines.count == 10 && next.staffLines.count == 10)
        case .topSystemDistance:
            #expect(ink.staffLines.count == 10)
            #expect((ink.staffLines.first ?? 0) > (reference.staffLines.first ?? 0) + 20)
        case .smallTopSystemDistance: #expect(ink.staffLines == reference.staffLines)
        case .staffDistance, .defaultStaffDistance, .staffSpacing:
            #expect(ink.staffLines.count == 10)
            if ink.staffLines.count == 10 && reference.staffLines.count == 10 {
                #expect(ink.staffLines[5] - ink.staffLines[4] > reference.staffLines[5] - reference.staffLines[4] + 50)
            }
        case .hiddenName, .noMeasureNumbering: #expect(ink.red == 0)
        default: #expect(ink.red > 0)
        }
        print("PRINT_LAYOUT_INK|\(variant.rawValue)|\(timewise)|\(ink.staffLines)|red=\(ink.red)|reference=\(reference.staffLines)")
    }
    print("PRINT_LAYOUT|\(variant.rawValue)|\(timewise)|\(actualHashes.count)|\(actualHashes.joined(separator: ","))|\(controlHashes.joined(separator: ","))")
}

@Test(arguments: [false, true])
func printLayoutDoesNotChangeRollingNotationGeometry(timewise: Bool) throws {
    let score = try printLayoutSource(.measureWidth, timewise: timewise)
    let plain = try printLayoutSource(nil, timewise: timewise)
    let service = GrandStaffNotationLayoutService()
    let styled = ScoreNotationProjection(plan: makeTestScorePerformancePlan(from: score), sourceScore: score)
    let control = ScoreNotationProjection(plan: makeTestScorePerformancePlan(from: plain), sourceScore: plain)
    let actual = service.makeLayout(prepared: service.prepare(input: .init(projection: styled, measureSpans: score.measures)),
        viewportWidthStaffSpaces: 1000, scrollTick: 0)
    let baseline = service.makeLayout(prepared: service.prepare(input: .init(projection: control, measureSpans: plain.measures)),
        viewportWidthStaffSpaces: 1000, scrollTick: 0)
    #expect(actual.items == baseline.items && actual.barlines == baseline.barlines)
    let paper = service.makeLayout(prepared: service.prepare(input: .init(projection: styled,
        measureSpans: score.measures, usesWrittenPrintLayout: true)), viewportWidthStaffSpaces: 1000, scrollTick: 0)
    #expect(paper.items.map(\.id) == actual.items.map(\.id))
    #expect(paper.items.map(\.xPosition) != actual.items.map(\.xPosition))
}
