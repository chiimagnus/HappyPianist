import MusicCore
@testable import PianoNotation
import Testing

private func directionInk(_ runs: [ScoreWrittenPointMark.Run],
                          kind: GrandStaffNotationMark.Kind,
                          attributes: ScoreWrittenStyle = .init()) throws -> GrandStaffPointInk {
    let source = ScoreWrittenPointMark(
        owner: .direction(.init(sourceID: .init(partID: "P1", sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1", sourceOrdinal: 0), occurrenceIndex: 0)),
        sourceElementOrdinal: 0, horizontalOriginTick: 0, style: attributes, runs: runs)
    return try #require(GrandStaffPointInk.make(source: source, kind: kind))
}

@Test
func allWrittenDynamicTokensUseDistinctMeasuredMusicInk() throws {
    let tokens = "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init)
    let values = try tokens.map { try directionInk([.dynamic($0)], kind: .dynamic) }
    #expect(values.allSatisfy { $0.bounds.width > 0 && $0.bounds.height > 0 })
    for i in values.indices {
        for j in values.indices where j > i {
            #expect(values[i].path != values[j].path, "\(tokens[i]) / \(tokens[j])")
        }
    }
    let compound = try directionInk([.dynamic("sfz"), .dynamic("p")], kind: .dynamic)
    #expect(compound.bounds.width > values[try #require(tokens.firstIndex(of: "sfz"))].bounds.width)
}

@Test
func writtenDirectionInkMeasuresBeatUnitsNavigationAndPedalSigns() throws {
    for beat in ScoreNoteType.allCases {
        let plain = try directionInk([.beat(beat, dots: 0)], kind: .tempo)
        let dotted = try directionInk([.beat(beat, dots: 2)], kind: .tempo)
        #expect(plain.bounds.width > 0 && plain.bounds.height > 0)
        #expect(dotted.bounds.width > plain.bounds.width)
        #expect(dotted.path != plain.path)
    }
    let symbols = ["segno", "segnoSerpent1", "segnoSerpent2", "coda", "codaSquare",
                   "keyboardPedalP", "keyboardPedalPed", "keyboardPedalS", "keyboardPedalSost", "keyboardPedalUp"]
    let values = try symbols.map { try directionInk([.symbol($0)], kind: .symbol) }
    #expect(values.allSatisfy { $0.bounds.width > 0 && $0.bounds.height > 0 })
    for i in values.indices {
        for j in values.indices where j > i {
            #expect(values[i].path != values[j].path, "\(symbols[i]) / \(symbols[j])")
        }
    }
}

@Test
func writtenDirectionInkUsesMeasuredSizeAlignmentEnclosureAndRotation() throws {
    let plain = try directionInk([.text("dolce")], kind: .text)
    let large = try directionInk([.text("dolce")], kind: .text, attributes: .init(fontSize: .points(18)))
    #expect(abs(large.bounds.width / plain.bounds.width - 2) < 1e-8)
    #expect(abs(large.bounds.height / plain.bounds.height - 2) < 1e-8)
    let aligned = try directionInk([.text("dolce")], kind: .text, attributes: .init(horizontalAlignment: .right, verticalAlignment: .top))
    #expect(abs(aligned.bounds.maxX) < 1e-8)
    #expect(abs(aligned.bounds.maxY) < 1e-8)
    let boxed = try directionInk([.text("dolce")], kind: .rehearsal, attributes: .init(enclosure: .rectangle))
    #expect(boxed.bounds.width > plain.bounds.width && boxed.bounds.height > plain.bounds.height)
    let turned = try directionInk([.text("dolce")], kind: .text, attributes: .init(rotation: 90))
    #expect(abs(turned.bounds.width - plain.bounds.height) < 1e-8)
    #expect(abs(turned.bounds.height - plain.bounds.width) < 1e-8)
}

@Test
func writtenBoundaryFermatasUseAllShapeAndOrientationInk() throws {
    let owner = ScoreWrittenPointMark.Owner.barline(
        measure: .init(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 0), occurrenceIndex: 1),
        ordinal: 0)
    var inks: [GrandStaffPointInk] = []
    for shape in ScoreFermataAppearance.Shape.allCases {
        for orientation in ScoreFermataAppearance.Orientation.allCases {
            let appearance = ScoreFermataAppearance(shape: shape, orientation: orientation)
            let source = ScoreWrittenPointMark(owner: owner, sourceElementOrdinal: inks.count,
                horizontalOriginTick: 0, style: .init(), runs: [.fermata])
            let ink = try #require(GrandStaffPointInk.make(source: source, kind: .fermata,
                fermataAppearance: appearance))
            #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
            inks.append(ink)
        }
    }
    for i in inks.indices {
        for j in inks.indices where j > i {
            #expect(inks[i].path != inks[j].path)
        }
    }
    #expect(inks.count == 16)
}

@Test func dynamicTextDefaultsRespectExplicitTypographyReset() throws {
    let absent = try directionInk([.text("dolce")], kind: .dynamic)
    let defaults = try directionInk([.text("dolce")], kind: .dynamic,
        attributes: .init(fontStyle: .italic, fontWeight: .bold))
    let normal = try directionInk([.text("dolce")], kind: .dynamic,
        attributes: .init(fontStyle: .normal, fontWeight: .normal))
    let reset = try directionInk([.text("dolce", style: .init(declaredFields: [.fontStyle, .fontWeight]))],
        kind: .dynamic, attributes: .init(fontStyle: .italic, fontWeight: .bold))
    #expect(absent.path == defaults.path)
    #expect(reset.path == normal.path)
    #expect(reset.bounds == normal.bounds)
    #expect(normal.path != defaults.path)
}
