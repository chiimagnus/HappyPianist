import CoreGraphics
import Foundation
import MusicCore
import Testing
@testable import PianoNotation

private struct NativeArrowCase: Sendable {
    let direction: ScoreTechnicalArrow.Direction
    let style: ScoreTechnicalArrow.Style
    let headOnly: Bool

    static let all = ScoreTechnicalArrow.Direction.allCases.filter { $0 != .other }.flatMap { direction in
        ScoreTechnicalArrow.Style.allCases.filter { style in
            style != .other && (style != .combined || [.leftRight, .upDown, .northwestSoutheast, .northeastSouthwest].contains(direction))
        }.flatMap { style in [false, true].map { Self(direction: direction, style: style, headOnly: $0) } }
    }
}

@Test(arguments: NativeArrowCase.all)
private func technicalArrowsCoverAllDefinedDirectionStyleAndHeadCombinations(value: NativeArrowCase) throws {
    let arrow = ScoreTechnicalArrow(shape: .linear(direction: value.direction, style: value.style, headOnly: value.headOnly))
    let ink = try #require(GrandStaffSymbolInk.arrow(arrow, attributes: .init(), metrics: .init()))
    let box = ink.path.boundingBoxOfPath
    #expect(!ink.path.isEmpty && box.width > 0 && box.height > 0)
    #expect([Double(box.minX), Double(box.maxX), Double(box.minY), Double(box.maxY), ink.advance].allSatisfy { $0.isFinite })
}

private struct NativeArrowHeading: Sendable {
    let direction: ScoreTechnicalArrow.Direction
    let x: Double
    let y: Double
    let canonicalHead: String
    static let all: [Self] = [
        .init(direction: .right, x: 1, y: 0, canonicalHead: "arrowheadBlackRight"),
        .init(direction: .left, x: -1, y: 0, canonicalHead: "arrowheadBlackLeft"),
        .init(direction: .up, x: 0, y: 1, canonicalHead: "arrowheadBlackUp"),
        .init(direction: .down, x: 0, y: -1, canonicalHead: "arrowheadBlackDown"),
        .init(direction: .northeast, x: 1, y: 1, canonicalHead: "arrowheadBlackUpRight"),
        .init(direction: .northwest, x: -1, y: 1, canonicalHead: "arrowheadBlackUpLeft"),
        .init(direction: .southeast, x: 1, y: -1, canonicalHead: "arrowheadBlackDownRight"),
        .init(direction: .southwest, x: -1, y: -1, canonicalHead: "arrowheadBlackDownLeft")
    ]
}

@Test(arguments: NativeArrowHeading.all)
private func technicalArrowHeadsPointTowardTheirDeclaredDirection(value: NativeArrowHeading) throws {
    func samples(_ path: CGPath) throws -> (rear: Int, tip: Int, span: Double) {
        let box = path.boundingBoxOfPath
        let magnitude = hypot(value.x, value.y)
        var projections: [Double] = []
        for row in 0..<100 {
            for column in 0..<100 {
                let point = CGPoint(x: box.minX + (Double(column) + 0.5) / 100 * box.width,
                                    y: box.minY + (Double(row) + 0.5) / 100 * box.height)
                if path.contains(point) { projections.append((point.x * value.x + point.y * value.y) / magnitude) }
            }
        }
        let lower = try #require(projections.min()), upper = try #require(projections.max())
        let quarter = (upper - lower) / 4
        return (projections.filter { $0 < lower + quarter }.count,
                projections.filter { $0 > upper - quarter }.count, upper - lower)
    }
    let head = try #require(GrandStaffSymbolInk.arrow(.init(shape: .linear(
        direction: value.direction, style: .filled, headOnly: true)), attributes: .init(), metrics: .init()))
    let full = try #require(GrandStaffSymbolInk.arrow(.init(shape: .linear(
        direction: value.direction, style: .filled, headOnly: false)), attributes: .init(), metrics: .init()))
    let character = try #require(PianoNotationSMuFL.character(named: value.canonicalHead))
    let reference = GrandStaffWrittenTextInk.measure(character, attributes: .init(), musicFont: true,
                                                     referenceEmStaffSpaces: 2.88)
    let actual = try samples(head.path), expected = try samples(reference.path), body = try samples(full.path)
    // A pointed triangle has less ink near its forward tip than at its rear.
    // The separately encoded canonical glyph supplies the direction reference.
    #expect(actual.tip > 0 && actual.tip < actual.rear)
    #expect(expected.tip > 0 && expected.tip < expected.rear)
    #expect(body.span > actual.span * 1.4)
}

@Test
private func technicalArrowStylesHaveDifferentNativeStructures() throws {
    func ink(_ style: ScoreTechnicalArrow.Style) throws -> GrandStaffWrittenTextInk {
        try #require(GrandStaffSymbolInk.arrow(
            .init(shape: .linear(direction: .right, style: style, headOnly: false)),
            attributes: .init(), metrics: .init()))
    }
    let single = try ink(.single), double = try ink(.double)
    let filled = try ink(.filled), hollow = try ink(.hollow), paired = try ink(.paired)
    let sample = CGPoint(x: -single.path.boundingBoxOfPath.width * 0.25, y: 0)
    #expect(single.path.contains(sample))
    #expect(!double.path.contains(sample))
    #expect(filled.path.contains(sample))
    #expect(!hollow.path.contains(sample))
    #expect(!paired.path.contains(sample))
    #expect(paired.path.boundingBoxOfPath.height > single.path.boundingBoxOfPath.height * 2)
    let head = try #require(GrandStaffSymbolInk.arrow(
        .init(shape: .linear(direction: .right, style: .single, headOnly: true)),
        attributes: .init(), metrics: .init()))
    #expect(head.path.boundingBoxOfPath.width < single.path.boundingBoxOfPath.width)
}

@Test(arguments: [ScoreTechnicalArrow.Rotation.clockwise, .anticlockwise])
private func technicalCircularArrowsKeepTheirDeclaredRotation(value: ScoreTechnicalArrow.Rotation) throws {
    let ink = try #require(GrandStaffSymbolInk.arrow(.init(shape: .circular(value)), attributes: .init(), metrics: .init()))
    #expect(!ink.path.isEmpty && ink.path.boundingBoxOfPath.width > 0)
    let opposite = try #require(GrandStaffSymbolInk.arrow(
        .init(shape: .circular(value == .clockwise ? .anticlockwise : .clockwise)), attributes: .init(), metrics: .init()))
    #expect(ink.path != opposite.path)
}

@Test
private func technicalArrowOverridesAndUnspecifiedValuesStayDistinct() throws {
    let shape = ScoreTechnicalArrow.Shape.linear(direction: .other, style: .other, headOnly: false)
    #expect(GrandStaffSymbolInk.arrow(.init(shape: shape), attributes: .init(), metrics: .init()) == nil)
    #expect(GrandStaffSymbolInk.arrow(.init(shape: shape, smuflName: "notARealSMuFLGlyph"),
        attributes: .init(), metrics: .init()) == nil)
    #expect(GrandStaffSymbolInk.arrow(.init(shape: shape, smuflName: "guitarStrumUp"),
        attributes: .init(), metrics: .init()) != nil)
    #expect(GrandStaffSymbolInk.arrow(.init(shape: .linear(direction: .right, style: .combined, headOnly: false)),
        attributes: .init(), metrics: .init()) == nil)
}

@Test
private func technicalArrowFontSizeIsCheckedBeforeTheNativeTransform() throws {
    let arrow = ScoreTechnicalArrow(shape: .linear(direction: .upDown, style: .hollow, headOnly: false))
    let ordinary = try #require(GrandStaffSymbolInk.arrow(arrow, attributes: .init(fontSize: .points(12)), metrics: .init()))
    let large = try #require(GrandStaffSymbolInk.arrow(arrow, attributes: .init(fontSize: .points(900)), metrics: .init()))
    #expect(abs(large.path.boundingBoxOfPath.width / ordinary.path.boundingBoxOfPath.width - 75) < 1e-10)
    #expect(GrandStaffSymbolInk.arrow(arrow, attributes: .init(fontSize: .points(1e300)), metrics: .init()) == nil)
}

@Test(arguments: [false, true], [false, true])
private func technicalArrowSingleStyleUsesOpenUnicodeHeads(explicit: Bool, headOnly: Bool) throws {
    // MusicXML single/paired/combined use the Unicode open V head; filled is a
    // separate polygonal style. Compare with the independently encoded font.
    let actual = try #require(GrandStaffSymbolInk.arrow(.init(shape: .linear(
        direction: .right, style: explicit ? .single : nil, headOnly: headOnly)),
        attributes: .init(), metrics: .init()))
    let name = headOnly ? "arrowheadOpenRight" : "arrowOpenRight"
    let character = try #require(PianoNotationSMuFL.character(named: name))
    let reference = GrandStaffWrittenTextInk.measure(character, attributes: .init(), musicFont: true,
                                                     referenceEmStaffSpaces: 2.88)
    let a = actual.path.boundingBoxOfPath, b = reference.path.boundingBoxOfPath
    var differentSamples = 0
    for row in 0..<100 {
        for column in 0..<100 {
            let x = (Double(column) + 0.5) / 100, y = (Double(row) + 0.5) / 100
            let actualPoint = CGPoint(x: a.minX + x * a.width, y: a.minY + y * a.height)
            let referencePoint = CGPoint(x: b.minX + x * b.width, y: b.minY + y * b.height)
            if actual.path.contains(actualPoint) != reference.path.contains(referencePoint) { differentSamples += 1 }
        }
    }
    #expect(differentSamples == 0)
    #expect(abs(a.width - b.width) < 1e-12 && abs(a.height - b.height) < 1e-12)
}
