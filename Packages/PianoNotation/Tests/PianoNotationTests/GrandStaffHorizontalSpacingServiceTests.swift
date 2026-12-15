import MusicCore
@testable import PianoNotation
import Testing

struct GrandStaffHorizontalSpacingServiceTests {
    private let service = GrandStaffHorizontalSpacingService()

    @Test
    func writtenDurationControlsRhythmicDistance() throws {
        let layout = service.makeLayout(rhythmicColumns: [
            column(tick: 0, duration: ScoreTimebase.ticksPerQuarter / 16),
            column(tick: ScoreTimebase.ticksPerQuarter / 16, duration: ScoreTimebase.ticksPerQuarter),
            column(tick: ScoreTimebase.ticksPerQuarter + ScoreTimebase.ticksPerQuarter / 16, duration: ScoreTimebase.ticksPerQuarter / 16),
        ])
        let first = try #require(layout.rhythmicPositionsByTick[0])
        let second = try #require(layout.rhythmicPositionsByTick[ScoreTimebase.ticksPerQuarter / 16])
        let third = try #require(layout.rhythmicPositionsByTick[ScoreTimebase.ticksPerQuarter + ScoreTimebase.ticksPerQuarter / 16])

        #expect(third - second > second - first)
    }

    @Test
    func opticalExtentsPreventDenseColumnsFromOverlapping() throws {
        let layout = service.makeLayout(rhythmicColumns: [
            column(tick: 0, duration: 120, left: 2.8, right: 3.2),
            column(tick: 120, duration: 120, left: 3.4, right: 2.6),
        ])
        let first = try #require(layout.rhythmicPositionsByTick[0])
        let second = try #require(layout.rhythmicPositionsByTick[120])

        #expect(second - first >= 3.2 + 0.75 + 3.4 - 0.000_001)
    }

    @Test
    func barlineAttributeAndRhythmUseIndependentOrderedColumns() throws {
        let layout = service.makeLayout(
            rhythmicColumns: [column(tick: 480, duration: 240)],
            barlineTicks: [480],
            attributeTicks: [480]
        )
        let barline = try #require(layout.barlinePositionsByTick[480])
        let attribute = try #require(layout.attributePositionsByTick[480])
        let rhythm = try #require(layout.rhythmicPositionsByTick[480])

        #expect(barline < attribute)
        #expect(attribute < rhythm)
    }

    @Test
    func scrollSelectionTranslatesWithoutRescalingColumnDistances() throws {
        let layout = service.makeLayout(rhythmicColumns: [
            column(tick: 0, duration: 240),
            column(tick: 240, duration: 240),
            column(tick: 480, duration: 240),
        ])
        let first = try #require(layout.rhythmicPositionsByTick[0])
        let second = try #require(layout.rhythmicPositionsByTick[240])
        let width = 24.0
        let distanceAtStart = (0.5 + (second - layout.position(at: 0)) / width)
            - (0.5 + (first - layout.position(at: 0)) / width)
        let distanceAtEnd = (0.5 + (second - layout.position(at: 480)) / width)
            - (0.5 + (first - layout.position(at: 480)) / width)

        #expect(abs(distanceAtStart - distanceAtEnd) < 0.000_001)
    }

    @Test
    func writtenMeasureWidthAndDistancePreserveBoundaryAndColumnOrdering() throws {
        let natural = service.makeLayout(
            rhythmicColumns: [0, 240, 480, 720, 960].map { column(tick: $0, duration: 240) },
            barlineTicks: [0, 480, 960], attributeTicks: [480])
        let layout = natural.applyingWrittenMeasures([
            .init(startTick: 0, endTick: 480, minimumWidth: 30, leadingDistance: 0),
            .init(startTick: 480, endTick: 960, minimumWidth: 40, leadingDistance: 6)
        ])
        let start = try #require(layout.barlinePositionsByTick[0])
        let middle = try #require(layout.barlinePositionsByTick[480])
        let end = try #require(layout.barlinePositionsByTick[960])
        #expect(abs(middle - start - 30) < 0.000_001)
        #expect(abs(end - middle - 46) < 0.000_001)
        let attribute = try #require(layout.attributePositionsByTick[480])
        let rhythm = try #require(layout.rhythmicPositionsByTick[480])
        #expect(attribute > middle + 6 && rhythm > attribute)
        #expect(layout.position(at: 480) == rhythm)
        #expect(natural.applyingWrittenMeasures([]) == natural)
    }

    @Test
    func sourceAddressLookupPreservesVisitPartAndWrittenOrder() throws {
        typealias Spacing = GrandStaffHorizontalSpacingService
        var measures: [ScoreMeasureSpan] = []
        var rhythm: [Spacing.Position: Double] = [:]
        var attributes: [Spacing.Position: Double] = [:]
        var boundaries: [Spacing.BoundaryPosition: Double] = [:]
        var queries: [(ScoreMeasureSpan, ScoreSourceLocation, ScoreSourceLocation, Double)] = []
        for visit in 0..<1200 {
            let base = Double(visit * 100)
            for (part, shift) in [("P1", 0), ("P2", 5)] {
                let start = visit * 480 + shift
                let m = ScoreMeasureSpan(partID: part, measureNumber: visit % 6 + 1,
                    sourceMeasureIndex: visit % 6, sourceMeasureNumberToken: nil,
                    occurrenceIndex: visit, startTick: start, endTick: start + 480)
                measures.append(m)
                func source(_ path: [Int]) -> ScoreSourceLocation { .init(measure: m.occurrenceID, elementPath: path) }
                let partOffset = part == "P1" ? 0.0 : 2.0
                rhythm[.init(tick: start + 120, source: source([1]))] = base + 10 + partOffset
                rhythm[.init(tick: start + 120, source: source([3]))] = base + 20 + partOffset
                rhythm[.init(tick: start + 240, source: source([5]))] = base + 30 + partOffset
                attributes[.init(tick: start + 240, source: source([4, 0]))] = base + 25 + partOffset
                boundaries[.init(tick: start, source: source([]))] = base
                queries.append((m, source([2]), source([4, 1]), base + partOffset))
            }
        }
        let layout = Spacing.Layout(rhythmicPositions: rhythm, barlinePositions: boundaries,
            attributePositions: attributes, measureSpans: measures, structuralPartID: "P1")
        for (m, between, attribute, expected) in queries {
            #expect(layout.rhythmicPosition(atTick: m.startTick + 120, atSource: between) == expected + 20)
            #expect(layout.statePosition(atTick: m.startTick + 120, atSource: between) == expected + 15)
            #expect(layout.attributePosition(atTick: m.startTick + 240, atSource: attribute) == expected + 25)
            // Interpolation uses the minimum across Parts sharing a visit, never another visit.
            let base = Double(m.occurrenceIndex * 100)
            #expect(layout.position(at: Double(m.startTick + 180), atSource: between) == base + 20)
        }
    }

    private func column(
        tick: Int,
        duration: Int,
        left: Double = 0.8,
        right: Double = 0.8
    ) -> GrandStaffHorizontalSpacingService.RhythmicColumn {
        .init(tick: tick, durationTicks: duration, leftExtent: left, rightExtent: right)
    }
}
