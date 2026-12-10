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
                    ["placement": "above", "default-x": "24", "relative-x": "10",
                     "default-y": "15", "relative-y": "-10", "font-size": "18", "color": "#80FF0000"],
                    ["placement": "below", "font-size": "small", "color": "#0000FF"],
                    ["placement": "above"]
                ],
                staffStep: step, automaticStep: automaticStep,
                referenceLeft: -0.8, referenceRight: 1.2, noteScale: scale, metrics: metrics)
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
            noteScale: 1, metrics: metrics)
        let invalid = GrandStaffAugmentationDot.layout(count: count,
            attributes: Array(repeating: ["placement": "sideways", "color": "#invalid",
                "font-size": "NaN", "default-x": "NaN", "relative-y": "infinity"], count: count),
            staffStep: 4, automaticStep: 3, referenceLeft: -0.6, referenceRight: 0.6,
            noteScale: 1, metrics: metrics)
        #expect(baseline.count == count)
        #expect(invalid == baseline)
        #expect(baseline.allSatisfy { $0.staffStep == 3 })
        for (a, b) in zip(baseline, baseline.dropFirst()) {
            #expect(abs(b.xOffsetStaffSpaces - a.xOffsetStaffSpaces - metrics.dotSpacing) < 1e-9)
        }
    }
}
