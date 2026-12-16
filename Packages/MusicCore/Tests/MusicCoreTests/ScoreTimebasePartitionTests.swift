import MusicCore
import Testing

@Suite struct ScoreTimebasePartitionTests {
    @Test func remainderGoesToTheEarliestEntriesWithoutExtendingDuration() {
        #expect(ScoreTimebase.partitionTicks(duration: 10, count: 4) == [3, 3, 2, 2])
        #expect(ScoreTimebase.partitionTicks(duration: 2, count: 4) == [1, 1, 0, 0])
        #expect(ScoreTimebase.partitionTicks(duration: 0, count: 4) == [0, 0, 0, 0])
        #expect(ScoreTimebase.partitionTicks(duration: 7, count: 1) == [7])
        #expect(ScoreTimebase.partitionTicks(duration: 12, count: 4) == [3, 3, 3, 3])
    }

    @Test func nonpositiveCountHasNoPartitions() {
        for duration in [0, 1, 3_840, Int.max] {
            for count in [Int.min, -1, 0] {
                #expect(ScoreTimebase.partitionTicks(duration: duration, count: count).isEmpty)
            }
        }
    }

    @Test func finiteCombinationsConserveDurationAndStayBalanced() {
        for duration in 0 ... 128 {
            for count in 1 ... 32 {
                let result = ScoreTimebase.partitionTicks(duration: duration, count: count)
                #expect(result.count == count)
                #expect(result.reduce(0, +) == duration)
                #expect(result.allSatisfy { $0 >= 0 })
                #expect(zip(result, result.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 <= 1 })
                #expect((result.max() ?? 0) - (result.min() ?? 0) <= 1)
            }
        }
    }

    @Test func signedGraceTotalsRemainExactAboveIntCapacity() {
        let total = Int128(Int.max) * 2
        for count in [1, 2, 3, 7, 256] {
            let pieces = ScoreTimebase.partitionTicks(duration: total, count: count)
            #expect(pieces.count == count)
            #expect(pieces.reduce(0, +) == total)
            #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 <= 1 })
        }
        #expect(ScoreTimebase.partitionTicks(duration: total, count: 0).isEmpty)
        #expect(ScoreTimebase.partitionTicks(duration: Int128(Int.max) + 2, count: 2) ==
            [Int128(Int.max / 2) + 2, Int128(Int.max / 2) + 1])
    }

    @Test func maximumDurationDoesNotOverflowForSmallCounts() {
        #expect(ScoreTimebase.partitionTicks(duration: Int.max, count: 1) == [Int.max])
        #expect(ScoreTimebase.partitionTicks(duration: Int.max, count: 2) == [Int.max / 2 + 1, Int.max / 2])
        for count in [3, 7, 16, 256] {
            let result = ScoreTimebase.partitionTicks(duration: Int.max, count: count)
            #expect(result.count == count)
            #expect(result.reduce(0, +) == Int.max)
            #expect(zip(result, result.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 <= 1 })
        }
    }

    @Test func moreSubdivisionsThanTicksRetainZeroLengthEntries() {
        let result = ScoreTimebase.partitionTicks(duration: 3_840, count: 4_096)
        #expect(result.count == 4_096)
        #expect(result.prefix(3_840).allSatisfy { $0 == 1 })
        #expect(result.suffix(256).allSatisfy { $0 == 0 })
        #expect(result.reduce(0, +) == 3_840)
    }
}
