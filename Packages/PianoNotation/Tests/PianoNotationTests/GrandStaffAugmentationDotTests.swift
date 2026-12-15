import MusicCore
@testable import PianoNotation
import Testing

@Test
func augmentationDotsResolveWrittenPlacementAndCoordinatesIndependently() throws {
    let metrics = GrandStaffEngravingMetrics()
    let bounds = try #require(metrics.bounds(for: .augmentationDot))
    for size in ScoreNoteSize.allCases {
        let scale = metrics.glyphScale(size: size)
        for step in [-4, -3, 4, 5, 12, 13] {
            let automaticStep = step.isMultiple(of: 2) ? step - 1 : step
            let dots = GrandStaffAugmentationDot.layout(count: 3,
                attributes: [
                    .init(position: .init(defaultX: 24, defaultY: 15, relativeX: 10, relativeY: -10),
                        color: 0x80FF0000, placement: .above, fontSize: .points(18)),
                    .init(color: 0xFF0000FF, placement: .below, fontSize: .relative(.small)),
                    .init(placement: .above)
                ],
                staffStep: step, automaticStep: automaticStep,
                referenceLeft: -0.8, referenceRight: 1.2, noteSizeScale: scale, metrics: metrics)
            #expect(dots.count == 3)
            #expect(abs(dots[0].xOffsetStaffSpaces - 2.6) < 1e-9)
            #expect(dots[0].staffStep == 9)
            #expect(dots[0].scale == 2 * scale)
            #expect(dots[0].argb == 0x80ff0000)
            #expect(dots[1].argb == 0xff0000ff)
            #expect(abs(dots[1].scale - 0.85 * scale) < 1e-9)
            #expect(dots[1].staffStep == Double(step.isMultiple(of: 2) ? step - 1 : step))
            #expect(dots[2].staffStep == Double(step.isMultiple(of: 2) ? step + 1 : step))
            let ink = try #require(dots[0].inkBounds(metrics: metrics))
            #expect(abs(ink.width - bounds.width * scale * 2) < 1e-9)
            #expect(abs(ink.height - bounds.height * scale * 2) < 1e-9)
            #expect(dots[2].argb == nil)
        }
    }
}

@Test
func augmentationDotAutomaticSpacingRetainsAllWrittenOrdinalsAndHandlesInvalidAttributes() throws {
    let metrics = GrandStaffEngravingMetrics()
    for count in 0...8 {
        let baseline = GrandStaffAugmentationDot.layout(count: count, attributes: [],
            staffStep: 4, automaticStep: 3, referenceLeft: -0.6, referenceRight: 0.6,
            noteSizeScale: 1, metrics: metrics)
        let invalid = GrandStaffAugmentationDot.layout(count: count,
            attributes: Array(repeating: .init(position: .init(defaultX: .nan, relativeY: .infinity),
                declaredFields: [.placement, .color, .fontSize, .defaultX, .relativeY]), count: count),
            staffStep: 4, automaticStep: 3, referenceLeft: -0.6, referenceRight: 0.6,
            noteSizeScale: 1, metrics: metrics)
        #expect(baseline.count == count)
        #expect(invalid == baseline)
        #expect(baseline.allSatisfy { $0.staffStep == 3 })
        for (a, b) in zip(baseline, baseline.dropFirst()) {
            #expect(abs(b.xOffsetStaffSpaces - a.xOffsetStaffSpaces - metrics.dotSpacing) < 1e-9)
        }
    }
}

@Test(arguments: [50.0, 100.0, 150.0])
func writtenNoteComponentsUseGlobalCoordinatesUnderIndependentStaffScaling(inkPercent: Double) throws {
    let metrics = GrandStaffEngravingMetrics()
    let dimensions = GrandStaffStaffGeometry.Dimensions(.init(
        lineCount: 6, staffSizePercent: 75, notationSizePercent: inkPercent))
    let dots = GrandStaffAugmentationDot.layout(count: 2,
        attributes: [.init(position: .init(defaultX: 20, defaultY: -20, relativeX: 10, relativeY: -10)), .init()],
        staffStep: 4, automaticStep: 5, referenceLeft: -1, referenceRight: 1,
        noteSizeScale: 1, metrics: metrics, dimensions: dimensions)
    #expect(abs(dimensions.globalInk(dots[0].xOffsetStaffSpaces + 1) - 3) < 1e-9)
    #expect(abs(dimensions.globalInk(dots[0].staffStep / 2) - (dimensions.height - 3)) < 1e-9)
    #expect(abs(dimensions.globalInk(dots[1].staffStep / 2) - dimensions.baseline(5)) < 1e-9)
    let glyph = try #require(metrics.bounds(for: .accidentalSharp))
    let note = GrandStaffChordLayoutService.Note(id: "n", staffNumber: 1, staffStep: 4, voice: 1,
        sourceStem: .up, accidentalBounds: glyph,
        accidentalStyle: .init(attributes: .init(position: .init(defaultY: -20, relativeY: -10))),
        dimensions: dimensions)
    let result = GrandStaffChordLayoutService().makeLayout(chords: [.init(id: "c", tick: 0, notes: [note])])
    let accidental = try #require(result.chords.first?.accidentalLayouts["n"])
    #expect(abs(dimensions.globalInk(accidental.staffStep / 2) - (dimensions.height - 3)) < 1e-9)
}
