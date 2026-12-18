import CoreGraphics
import CryptoKit
import Foundation
import MusicCore
import ScorePerformance
import MusicXML
import NotationRasterTestSupport
@testable import PianoNotation
@testable import ScorePreparation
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
    let list = "<part-list><score-part id=\"P1\"><part-name print-object=\"no\">Piano</part-name></score-part></part-list>"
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
    return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
}

private struct PaperInk {
    let staffLines: [Int]
    let red: Int
    let dark: Int
    let redCenter: CGPoint?
    let blueCenter: CGPoint?
}

private func paperInk(_ image: CGImage) throws -> PaperInk {
    let width = image.width, height = image.height
    let bitmap = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
    bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let data = try #require(bitmap.data)
    var lines = [Int](repeating: 0, count: height)
    let ink = lines.withUnsafeMutableBufferPointer {
        vector_print_paper(data.assumingMemoryBound(to: UInt8.self), width, height, $0.baseAddress)
    }
    func center(_ x: Int, _ y: Int, _ count: Int) -> CGPoint? {
        count > 0 ? CGPoint(x: Double(x) / Double(count), y: Double(y) / Double(count)) : nil
    }
    return .init(staffLines: Array(lines.prefix(ink.lineCount)), red: ink.red, dark: ink.dark,
        redCenter: center(ink.redX, ink.redY, ink.red), blueCenter: center(ink.blueX, ink.blueY, ink.blue))
}

private func paperFingerprint(_ image: CGImage) throws -> String {
    let provider = try #require(image.dataProvider)
    let data = try #require(provider.data)
    return SHA256.hash(data: data as Data).map { String(format: "%02x", $0) }.joined()
}

@MainActor
@Test
private func physicalPaperFallbackSizesUnspecifiedPagesWithoutOverridingWrittenDimensions() async throws {
    func page(_ variant: PrintLayoutCase?, staffSpace: CGFloat) async throws -> CGImage {
        let score = try printLayoutSource(variant, timewise: false)
        let projection = try ScoreNotationProjection(sourceScore: score)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), title: "Desk layout", composer: "",
            size: CGSize(width: 1000, height: 1414), maximumPages: 1, fallbackStaffSpace: staffSpace)
        return try #require(pages.first)
    }

    let regular = try paperInk(await page(nil, staffSpace: 12))
    let fitted = try paperInk(await page(nil, staffSpace: 8.5))
    try #require(regular.staffLines.count >= 5)
    try #require(fitted.staffLines.count >= 5)
    #expect(fitted.staffLines[4] - fitted.staffLines[0] < regular.staffLines[4] - regular.staffLines[0])

    let authored = try await page(.pageDimensions, staffSpace: 12)
    let authoredWithFallback = try await page(.pageDimensions, staffSpace: 8.5)
    #expect(try paperFingerprint(authored) == paperFingerprint(authoredWithFallback))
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
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let baseline = try ScoreNotationProjection(sourceScore: baselineScore)
        .associatingPerformance(plan: baselinePlan, sourceScore: baselineScore, performedScore: baselineScore)
    #expect(projection != baseline)
    func pages(_ score: MusicXMLScore, _ projection: ScoreNotationProjection) async throws -> [CGImage] {
        try await GrandStaffScorePaperRenderer.openingPages(
            projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score),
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
    let first = written.measure(MusicXMLCoreMapping.measureID(score.measures[0].sourceMeasureID))
    let second = written.measure(MusicXMLCoreMapping.measureID(score.measures[1].sourceMeasureID))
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
    case .hiddenName: #expect(first.partLabels.first?.name?.isVisible == false)
    case .nameDisplay: #expect(first.partLabels.first?.name?.runs.map(\.isAccidental) == [false, true])
    case .abbreviationDisplay: #expect(second.partLabels.first?.abbreviation?.runs.first?.text == "Pno.")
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

private enum PartNameCase: String, CaseIterable, Sendable {
    case plain, styled, display, hiddenPlain, hiddenDisplay, emptyDisplay, abbreviation, changed

    var header: String {
        switch self {
        case .plain, .changed: "<part-name>Piano</part-name>"
        case .styled: "<part-name color=\"#FF0000\" font-weight=\"bold\">Piano</part-name>"
        case .display: "<part-name>Piano</part-name><part-name-display><display-text color=\"#FF0000\" xml:space=\"preserve\"> Grand </display-text><accidental-text color=\"#FF0000\">flat</accidental-text></part-name-display>"
        case .hiddenPlain: "<part-name print-object=\"no\">Piano</part-name>"
        case .hiddenDisplay: "<part-name>Piano</part-name><part-name-display print-object=\"no\"><display-text>Hidden</display-text></part-name-display>"
        case .emptyDisplay: "<part-name>Piano</part-name><part-name-display/>"
        case .abbreviation: "<part-name>Piano</part-name><part-abbreviation>Pno.</part-abbreviation><part-abbreviation-display><display-text color=\"#FF0000\">Keys</display-text></part-abbreviation-display>"
        }
    }

    var secondPrint: String {
        if self == .changed {
            return "<print new-system=\"yes\"><part-name-display><display-text color=\"#FF0000\">Grand</display-text></part-name-display><part-abbreviation-display><display-text color=\"#FF0000\">G.</display-text></part-abbreviation-display></print>"
        }
        return "<print new-system=\"yes\"/>"
    }
}

@MainActor
@Test(arguments: PartNameCase.allCases, [false, true])
private func writtenPartNamesFollowSourceAndSystemScope(variant: PartNameCase, timewise: Bool) async throws {
    func score(_ header: String, secondPrint: String) throws -> MusicXMLScore {
        let list = "<part-list><score-part id=\"P1\">\(header)</score-part></part-list>"
        let attributes = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note>"
        let measures = (1...2).map { number in
            let content = (number == 1 ? attributes : secondPrint) + note
            return "<measure number=\"\(number)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
        }.joined()
        let root = timewise ? "score-timewise" : "score-partwise"
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(("<\(root) version=\"4.0\">" + list
            + (timewise ? measures : "<part id=\"P1\">\(measures)</part>") + "</\(root)>").utf8))
    }
    let source = try score(variant.header, secondPrint: variant.secondPrint)
    let hidden = try score("<part-name print-object=\"no\">Piano</part-name>", secondPrint: "<print new-system=\"yes\"/>")
    let plan = makeTestScorePerformancePlan(from: source)
    let hiddenPlan = makeTestScorePerformancePlan(from: hidden)
    #expect(plan.noteEvents == hiddenPlan.noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
    let first = projection.printLayout.measure(MusicXMLCoreMapping.measureID(source.measures[0].sourceMeasureID))
    let second = projection.printLayout.measure(MusicXMLCoreMapping.measureID(source.measures[1].sourceMeasureID))
    switch variant {
    case .plain, .changed, .abbreviation:
        #expect(first.partLabels.first?.name?.runs.first?.text == "Piano")
    case .styled:
        let native = try #require(source.resolvedPrintLayout(primaryPartID: "P1").measures[source.measures[0].sourceMeasureID]?.partLabels.first?.name)
        #expect(native.runs.first?.style.sourceAttributes.sourceValue(for: "color") == "#FF0000")
        #expect(first.partLabels.first?.name == MusicXMLCoreMapping.nameDisplay(native))
    case .display:
        #expect(first.partLabels.first?.name?.runs.map(\.text) == [" Grand ", "flat"])
        #expect(first.partLabels.first?.name?.runs.map(\.isAccidental) == [false, true])
    case .hiddenPlain, .hiddenDisplay:
        #expect(first.partLabels.first?.name?.isVisible == false)
    case .emptyDisplay:
        #expect(first.partLabels.first?.name?.runs.isEmpty == true)
    }
    switch variant {
    case .changed:
        #expect(second.partLabels.first?.name?.runs.first?.text == "Grand")
        #expect(second.partLabels.first?.abbreviation?.runs.first?.text == "G.")
    case .abbreviation:
        #expect(second.partLabels.first?.abbreviation?.runs.first?.text == "Keys")
    default:
        #expect(second.partLabels.first?.abbreviation == nil)
    }
    func pages(_ score: MusicXMLScore, _ projection: ScoreNotationProjection) async throws -> [CGImage] {
        try await GrandStaffScorePaperRenderer.openingPages(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), title: "Part labels", composer: "",
            size: CGSize(width: 900, height: 1250), maximumPages: 1)
    }
    let actual = try await pages(source, projection)
    let control = try await pages(hidden, ScoreNotationProjection(sourceScore: hidden)
        .associatingPerformance(plan: hiddenPlan, sourceScore: hidden, performedScore: hidden))
    let actualHashes = try actual.map(paperFingerprint)
    let controlHashes = try control.map(paperFingerprint)
    if [.hiddenPlain, .hiddenDisplay, .emptyDisplay].contains(variant) {
        #expect(actualHashes == controlHashes)
    } else {
        #expect(actualHashes != controlHashes)
    }
    let ink = try paperInk(try #require(actual.first))
    if [.styled, .display, .abbreviation, .changed].contains(variant) {
        #expect(ink.red > 0)
    } else {
        #expect(ink.red == 0)
    }
}

@MainActor
@Test(arguments: [false, true], [false, true])
func writtenSplitPartNamesRemainIndependentOfSourcePartOrder(lowerFirst: Bool, timewise: Bool) async throws {
    let order = lowerFirst ? ["lower", "upper"] : ["upper", "lower"]
    let list = order.map { id in
        "<score-part id=\"\(id)\"><part-name>Piano \(id == "upper" ? "RH" : "LH")</part-name><part-name-display><display-text color=\"\(id == "upper" ? "#FF0000" : "#0000FF")\">\(id)</display-text></part-name-display><part-abbreviation>\(id == "upper" ? "RH" : "LH")</part-abbreviation></score-part>"
    }.joined()
    func content(_ id: String, _ index: Int) -> String {
        let upper = id == "upper"
        let attrs = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>\(upper ? "G" : "F")</sign><line>\(upper ? 2 : 4)</line></clef></attributes>"
        let print = upper ? "<print new-system=\"yes\"/>" : "<print><part-abbreviation-display print-object=\"no\"/></print>"
        let note = "<note><pitch><step>C</step><octave>\(upper ? 5 : 3)</octave></pitch><duration>4</duration><type>whole</type></note>"
        return (index == 1 ? attrs : print) + note
    }
    let body = timewise ? (1...2).map { index in
        "<measure number=\"\(index)\">" + order.map { "<part id=\"\($0)\">\(content($0, index))</part>" }.joined() + "</measure>"
    }.joined() : order.map { id in
        "<part id=\"\(id)\">" + (1...2).map { "<measure number=\"\($0)\">\(content(id, $0))</measure>" }.joined() + "</part>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data("<\(root) version=\"4.0\"><part-list>\(list)</part-list>\(body)</\(root)>".utf8))
    let instruments = MusicXMLPianoInstrumentClassifier().classify(in: source)
    let instrument = try #require(instruments.first)
    #expect(instruments.count == 1 && instrument.grandStaffPartAssignments.count == 2)
    let projection = try ScoreNotationProjection(sourceScore: source, instruments: instruments)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source, instruments: instruments)
    for measure in source.measures {
        let labels = projection.printLayout.measure(MusicXMLCoreMapping.measureID(measure.sourceMeasureID)).partLabels
        #expect(labels.map(\.partID) == ["upper", "lower"])
        #expect(labels.map(\.staffNumbers) == [[1], [2]])
        #expect(labels.map { $0.name?.runs.first?.text } == ["upper", "lower"])
        #expect(labels.last?.abbreviation?.isVisible == (measure.sourceMeasureIndex == 1))
    }
    let page = try #require(try await GrandStaffScorePaperRenderer.openingPages(
        projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: try instrument.attributeTimeline(for: source),
        title: "Split piano", composer: "", size: CGSize(width: 900, height: 1250), maximumPages: 1).first)
    let ink = try paperInk(page)
    let red = try #require(ink.redCenter)
    let blue = try #require(ink.blueCenter)
    #expect(red.y < blue.y - 30)
}

@MainActor
@Test(arguments: [false, true])
func writtenPartLabelPositionUsesGlobalStaffSpaces(timewise: Bool) async throws {
    func render(_ position: String) async throws -> PaperInk {
        let attrs = "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>"
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type><staff>1</staff></note>"
        let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name><part-name-display><display-text color=\"#FF0000\" \(position)>Keyboard</display-text></part-name-display></score-part></part-list>"
        let body = timewise ? "<measure number=\"1\"><part id=\"P1\">\(attrs)\(note)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(attrs)\(note)</measure></part>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data("<\(root) version=\"4.0\">\(header)\(body)</\(root)>".utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
        let page = try #require(try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score),
            title: "Position", composer: "", size: CGSize(width: 900, height: 1250), maximumPages: 1).first)
        return try paperInk(page)
    }
    let natural = try await render("")
    let relative = try await render("relative-y=\"20\"")
    let absolute = try await render("default-y=\"10\" relative-y=\"20\"")
    let a = try #require(natural.redCenter)
    let b = try #require(relative.redCenter)
    let c = try #require(absolute.redCenter)
    #expect(natural.staffLines == relative.staffLines && relative.staffLines == absolute.staffLines)
    #expect(a.y > b.y + 20)
    #expect(b.y > c.y + 20)
}

@Test(arguments: [false, true])
func printLayoutDoesNotChangeRollingNotationGeometry(timewise: Bool) throws {
    let score = try printLayoutSource(.measureWidth, timewise: timewise)
    let plain = try printLayoutSource(nil, timewise: timewise)
    let service = GrandStaffNotationLayoutService()
    let styled = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let control = try ScoreNotationProjection(sourceScore: plain)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: plain), sourceScore: plain, performedScore: plain)
    let actual = service.makeLayout(prepared: service.prepare(input: .init(projection: styled, measureSpans: score.measures.map(MusicXMLCoreMapping.measure))),
        viewportWidthStaffSpaces: 1000, scrollTick: 0)
    let baseline = service.makeLayout(prepared: service.prepare(input: .init(projection: control, measureSpans: plain.measures.map(MusicXMLCoreMapping.measure))),
        viewportWidthStaffSpaces: 1000, scrollTick: 0)
    #expect(actual.items == baseline.items && actual.barlines == baseline.barlines)
    let paper = service.makeLayout(prepared: service.prepare(input: .init(projection: styled,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure), usesWrittenPrintLayout: true)), viewportWidthStaffSpaces: 1000, scrollTick: 0)
    #expect(paper.items.map(\.id) == actual.items.map(\.id))
    #expect(paper.items.map(\.xPosition) != actual.items.map(\.xPosition))
}
