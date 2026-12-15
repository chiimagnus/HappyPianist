import Foundation
import MusicCore
@testable import PianoNotation
import Testing

@Test
func pointCoordinateHeaderKeyRejectsUnrepresentableGroupBeforeNativePaths() throws {
    for value in [1e20, -1e20, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
        let style = ScoreWrittenStyle(position: .init(defaultX: value, defaultY: value))
        let key = ScoreKeySignature(fifths: 3, style: style)
        let context = GrandStaffNotationContext(keySignatures: [1: key])
        #expect(context.keyRun(staffNumber: 1) == nil)
        #expect(context.keySignatures[1]?.style.position.defaultY == value)
        let corrected = ScoreKeySignature(fifths: 3, style: .init(position: .init(
            defaultX: value, defaultY: value, relativeX: -value, relativeY: -value)))
        #expect(GrandStaffNotationContext(keySignatures: [1: corrected]).keyRun(staffNumber: 1) != nil)
    }
}

@Test
func pointCoordinateWaveSamplingBoundsCountBeforeNativeConversion() {
    for length in [1e20, 1e200, 1e300] {
        let curve = GrandStaffCurveGeometry(start: .zero, end: .init(x: length, y: 0),
            quadraticControl: .init(x: length / 2, y: -1))
        let points = curve.wavePoints(spacing: 16)
        #expect(points.count == 8193)
        #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }
    let curve = GrandStaffCurveGeometry(start: .zero, end: .init(x: 1, y: 0),
        quadraticControl: .init(x: 0.5, y: -1))
    #expect(curve.wavePoints(spacing: 0).isEmpty)
}

@Test
func pointCoordinateStemClearanceRejectsUnrepresentableStepRanges() {
    let metrics = GrandStaffEngravingMetrics()
    func item(_ step: Int) -> GrandStaffNotationItem {
        .init(occurrenceID: "owner", staffNumber: 1, voice: 1, hand: .right, tick: 0,
            xPosition: 0, staffStep: step, displayedAccidental: nil, highlightedHands: [], fingerings: [],
            noteType: .quarter, noteheadInk: .glyph(.noteheadBlack), chordID: "chord",
            noteheadXOffset: 0, accidentalLayout: nil, augmentationDots: [], beamID: nil,
            durationTicks: 480, isGrace: false, noteSize: .full, articulations: [], dotCount: 0)
    }
    for above in [false, true] {
        let appearance = ScoreArticulationAppearance(writtenArticulation: .accent,
            style: .init(placement: above ? .above : .below))
        let chord = GrandStaffNotationChord(id: "chord", tick: 0, xPosition: 0, itemIDs: ["owner"],
            stem: .init(direction: above ? .up : .down, isVisible: true,
                startItemID: "owner", endItemID: "owner", xOffset: 0),
            noteType: .quarter, noteSize: .full)
        let end = item(above ? .max : .min)
        #expect(appearance.staffStepRange(item: end, chord: chord, stemEndItem: end,
            isBeamed: false, collisionLevel: 0, metrics: metrics) == nil)
        let ordinary = item(0)
        let tiny = GrandStaffStaffGeometry.Dimensions(.init(staffSizePercent: 1e-280, notationSizePercent: 100))
        #expect(appearance.staffStepRange(item: ordinary, chord: chord, stemEndItem: ordinary,
            isBeamed: false, collisionLevel: 0, metrics: metrics, dimensions: tiny) == nil)
        let zero = GrandStaffStaffGeometry.Dimensions(.init(staffSizePercent: 0, notationSizePercent: 100))
        #expect(appearance.staffStepRange(item: ordinary, chord: chord, stemEndItem: ordinary,
            isBeamed: false, collisionLevel: 0, metrics: metrics, dimensions: zero) == 0...0)
    }
}

@Test
func pointCoordinateGeometryChecksComposedValuesWithoutErasingSourcePositions() throws {
    let metrics = GrandStaffEngravingMetrics()
    for value in [1e20, -1e20, Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
        func mark(relative: Double?) throws -> GrandStaffNotationMark {
            let appearance = ScoreArticulationAppearance(writtenArticulation: .staccato,
                style: .init(position: .init(defaultX: value, defaultY: value,
                    relativeX: relative, relativeY: relative)))
            return try #require(appearance.notationMark(occurrenceID: "owner", index: 0, tick: 0,
                staffNumber: 1, voice: 1, minimumStaffStep: 0, maximumStaffStep: 0,
                rightInkExtent: 1, leftInkExtent: 1, metrics: metrics))
        }
        let unrepresentable = try mark(relative: nil)
        #expect(unrepresentable.articulationAppearance?.style.position.defaultX == value)
        #expect(unrepresentable.writtenPosition?.defaultX == value / 10)
        #expect(!unrepresentable.hasRepresentablePointGeometry(metrics: metrics))
        let corrected = try mark(relative: -value)
        #expect(corrected.writtenPosition?.x(automatic: 25, origin: 3) == 3)
        #expect(corrected.writtenPosition?.y(automatic: 25, origin: 4) == 4)
        #expect(corrected.hasRepresentablePointGeometry(metrics: metrics))
    }
}

@Test
func pointCoordinateOrdinaryInkUsesNativeRepresentabilityWithoutAFontCap() throws {
    for size in [900.0, 1e300] {
        let appearance = ScoreArticulationAppearance(writtenArticulation: .accent,
            style: .init(fontSize: .points(size)))
        let mark = appearance.notationMark(occurrenceID: "owner", index: 0, tick: 0,
            staffNumber: 1, voice: 1, minimumStaffStep: 0, maximumStaffStep: 0,
            rightInkExtent: 1, leftInkExtent: 1)
        if size == 900 {
            let ink = try #require(mark?.pointInkBounds(metrics: .init()))
            #expect(ink.width > 50)
        } else {
            #expect(mark == nil)
        }
        #expect(appearance.style.fontSize == .points(size))
    }
}
