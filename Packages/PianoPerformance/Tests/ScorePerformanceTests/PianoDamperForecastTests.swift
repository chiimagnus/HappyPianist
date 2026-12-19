import ScorePerformance
import Testing

struct PianoDamperForecastTests {
    private typealias N = PianoDamperForecast.Note

    private func arpeggio(at start: Double = 1, bass: Int = 48, quarter: Double = 0.6) -> [N] {
        let scale = quarter / 0.6
        return [
            .init(midi: bass, onset: start, release: start + 0.100 * scale, quarterSeconds: quarter),
            .init(midi: bass + 16, onset: start + 0.190 * scale, release: start + 0.310 * scale, quarterSeconds: quarter),
            .init(midi: bass + 19, onset: start + 0.370 * scale, release: start + 0.590 * scale, quarterSeconds: quarter),
        ]
    }

    private func plan(_ notes: [N], breaks: [Double] = []) -> [ClosedRange<Double>] {
        PianoDamperForecast.windows(notes: notes, phraseBoundaries: breaks)
    }

    @Test func compatibleBrokenChordBridgesARealGapAndClearsBeforeTheNextBass() throws {
        let original = arpeggio() + arpeggio(at: 1.64, bass: 43)
        let events = plan(original)
        try #require(events.count == 2)
        #expect(abs(events[0].lowerBound - 1.055) < 1e-9)
        #expect(events[0].lowerBound < original[0].release)
        #expect(events[0].upperBound > original[2].onset)
        #expect(events[0].upperBound < original[3].onset - 0.05)
        #expect(events[1].upperBound <= original[5].release + 0.10)
        #expect(plan(Array(original.reversed())) == events)
    }

    @Test func samePitchReattackAndUnrecognizedHarmonyAreNotCovered() {
        let sameKey = N(midi: 64, onset: 1.49, release: 1.9, quarterSeconds: 0.6)
        let events = plan(arpeggio() + [sameKey])
        #expect(events.count == 1 && events[0].upperBound < sameKey.onset - 0.05)
        let foreign = N(midi: 66, onset: 1.47, release: 1.9, quarterSeconds: 0.6)
        #expect((plan(arpeggio() + [foreign]).last?.upperBound ?? .infinity) < foreign.onset - 0.05)

        let incompatibleCarry = N(midi: 66, onset: 0.9, release: 1.4, quarterSeconds: 0.6)
        #expect(plan([incompatibleCarry] + arpeggio()).isEmpty)

        let unknown = [N(midi: 48, onset: 1, release: 1.1, quarterSeconds: 0.6),
                       N(midi: 66, onset: 1.19, release: 1.31, quarterSeconds: 0.6),
                       N(midi: 67, onset: 1.37, release: 1.59, quarterSeconds: 0.6)]
        #expect(plan(unknown).isEmpty)
    }

    @Test func detachedRestAndPauseEachOverridePrediction() {
        let pattern = arpeggio()
        let staccato = N(midi: 64, onset: 1.19, release: 1.31, quarterSeconds: 0.6, isDetached: true)
        #expect(plan([pattern[0], staccato, pattern[2]]).isEmpty)
        let rest = N(midi: 64, onset: 1.29, release: 1.31, quarterSeconds: 0.6)
        #expect(plan([pattern[0], rest, pattern[2]]).isEmpty)
        #expect(plan(pattern, breaks: [1.37]).isEmpty)
    }

    @Test func repeatedPhraseUsesItsOwnClockAndFasterPulseShortensTheTail() throws {
        let first = arpeggio()
        let second = arpeggio(at: 2.1, quarter: 0.30)
        let events = plan(first + second, breaks: [1.65, 2.1])
        try #require(events.count == 2)
        #expect(events[0].upperBound < 1.65)
        #expect(events[1].lowerBound - second[0].onset < events[0].lowerBound - first[0].onset)
        #expect(events[1].upperBound - second[2].release < 0.05)
    }

    @Test func aNoteReleasedBeforeThePedalCannotSupplyResonance() {
        let notes = [N(midi: 64, onset: 1.000, release: 1.030, quarterSeconds: 0.5),
                     N(midi: 48, onset: 1.020, release: 1.400, quarterSeconds: 0.5),
                     N(midi: 67, onset: 1.220, release: 1.500, quarterSeconds: 0.5)]
        #expect(plan(notes).isEmpty)
    }

    @Test func silentPitchDoesNotCompleteASustainedTriad() {
        let notes = [
            N(midi: 67, onset: 0.990, release: 1.025, quarterSeconds: 0.5),
            N(midi: 48, onset: 1.000, release: 1.450, quarterSeconds: 0.5),
            N(midi: 64, onset: 1.240, release: 1.310, quarterSeconds: 0.5),
            N(midi: 60, onset: 1.490, release: 1.550, quarterSeconds: 0.5),
            N(midi: 69, onset: 1.720, release: 1.840, quarterSeconds: 0.5),
        ]
        #expect(plan(notes).isEmpty)
    }

    @Test func thePedalDoesNotCatchAnAlreadyHeldDetachedToneOrRepeatedPhysicalKey() {
        let notes = [
            N(midi: 48, onset: 1.0, release: 1.23, quarterSeconds: 0.5),
            N(midi: 64, onset: 1.08, release: 1.13, quarterSeconds: 0.5),
            N(midi: 67, onset: 1.31, release: 1.51, quarterSeconds: 0.5),
        ]
        #expect(plan(notes).count == 1)
        // C4 belongs to the same harmony as C3, but it was written detached.
        let detached = N(midi: 60, onset: 0.9, release: 1.115, quarterSeconds: 0.5, isDetached: true)
        #expect(plan([detached] + notes).isEmpty)
        let alreadyDamped = N(midi: 60, onset: 0.9, release: 1.035, quarterSeconds: 0.5, isDetached: true)
        #expect(plan([alreadyDamped] + notes).count == 1)
        let upcomingRepeat = N(midi: 64, onset: 0.9, release: 1.07, quarterSeconds: 0.5)
        #expect(plan([upcomingRepeat] + notes).isEmpty)
    }

    @Test func sustainedChordAndInvalidTimelineAbstain() {
        let sustained = [48, 64, 67].map { N(midi: $0, onset: 1, release: 1.4, quarterSeconds: 0.6) }
        #expect(plan(sustained).isEmpty)
        #expect(plan(arpeggio(), breaks: [.infinity]).isEmpty)
        #expect(plan(arpeggio() + [.init(midi: 900, onset: 1, release: 2, quarterSeconds: 0.6)]).isEmpty)
        #expect(plan(arpeggio(quarter: 0.005)).isEmpty)
    }
}
