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

    private func column(
        tick: Int,
        duration: Int,
        left: Double = 0.8,
        right: Double = 0.8
    ) -> GrandStaffHorizontalSpacingService.RhythmicColumn {
        .init(tick: tick, durationTicks: duration, leftExtent: left, rightExtent: right)
    }
}
