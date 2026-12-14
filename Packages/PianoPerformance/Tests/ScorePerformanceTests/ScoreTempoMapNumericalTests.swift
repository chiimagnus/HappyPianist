import Foundation
import MusicCore
import ScorePerformance
import Testing

private func clockTempo(_ tick: Int, _ bpm: Double, endTick: Int? = nil,
                        endBPM: Double? = nil) -> ScorePerformanceTempoEvent {
    .init(sourceDirectionID: nil, performedOccurrenceIndex: 0, tick: tick,
          quarterBPM: bpm, endTick: endTick, endQuarterBPM: endBPM)
}

private func clockClose(_ actual: Double, _ expected: Double) -> Bool {
    guard actual.isFinite else { return false }
    if expected == 0 { return actual == 0 }
    return actual > 0 && abs(actual - expected) <= max(abs(expected) * 1e-12, expected.ulp * 8)
}

private func saveClockObservation(_ name: String, _ value: [String: Any]) throws {
    guard let path = ProcessInfo.processInfo.environment["HAPPYPIANIST_TEMPO_CLOCK_EVIDENCE"] else { return }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        .write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
}

@Test(arguments: [1e-5, 1e-200])
private func tempoClockPreservesVerySlowPositiveQuarterSeconds(bpm: Double) throws {
    let q = ScoreTimebase.ticksPerQuarter
    let map = ScoreTempoMap(performanceEvents: [clockTempo(0, bpm)])
    let expected = 60 / bpm
    let actual = map.timeSeconds(atTick: q)
    try saveClockObservation("slow-" + String(bpm), ["quarterBPM": bpm, "tick": q,
        "expectedSeconds": expected, "actualSeconds": actual, "reportedBPM": map.quarterBPM(atTick: q)])
    #expect(map.quarterBPM(atTick: q) == bpm)
    #expect(clockClose(actual, expected))
    #expect(clockClose(map.durationSeconds(fromTick: 0, toTick: q), expected))
}

@Test(arguments: [false, true])
private func tempoClockIntegratesOrdinaryRampPartialIntervals(accelerando: Bool) throws {
    let q = ScoreTimebase.ticksPerQuarter
    let startBPM = accelerando ? 60.0 : 120.0
    let endBPM = accelerando ? 120.0 : 60.0
    let map = ScoreTempoMap(performanceEvents: [clockTempo(0, startBPM, endTick: 4 * q, endBPM: endBPM)])
    let expected = accelerando
        ? [4 * log(1.25), 4 * log(1.5), 4 * log(1.75), 4 * log(2)]
        : [-4 * log(0.875), -4 * log(0.75), -4 * log(0.625), -4 * log(0.5)]
    let actual = (1...4).map { map.timeSeconds(atTick: $0 * q) }
    let slice = map.durationSeconds(fromTick: q, toTick: 2 * q)
    try saveClockObservation(accelerando ? "ramp-60-to-120" : "ramp-120-to-60", [
        "startBPM": startBPM, "endBPM": endBPM, "endTick": 4 * q,
        "sampleTicks": (1...4).map { $0 * q }, "expectedSeconds": expected, "actualSeconds": actual,
        "expectedSlice": expected[1] - expected[0], "actualSlice": slice])
    for (a, e) in zip(actual, expected) { #expect(clockClose(a, e)) }
    #expect(clockClose(slice, expected[1] - expected[0]))
    #expect(map.quarterBPM(atTick: 2 * q) == 90)
}

@Test
private func tempoClockRetainsRealSlopeAcrossLongTickRange() throws {
    let endTick = 100_000_000_000_000
    let map = ScoreTempoMap(performanceEvents: [clockTempo(0, 60, endTick: endTick, endBPM: 120)])
    let quarters = Double(endTick) / Double(ScoreTimebase.ticksPerQuarter)
    let expected = quarters * log(2)
    let actual = map.timeSeconds(atTick: endTick)
    try saveClockObservation("long-ramp", ["startBPM": 60, "endBPM": 120, "endTick": endTick,
        "expectedSeconds": expected, "actualSeconds": actual, "middleBPM": map.quarterBPM(atTick: endTick / 2)])
    #expect(map.quarterBPM(atTick: endTick / 2) == 90)
    #expect(clockClose(actual, expected))
}

@Test
private func tempoClockLocalDurationRetainsSingleTickAtLargeOrigin() throws {
    let fromTick = 1 << 55
    let map = ScoreTempoMap(performanceEvents: [clockTempo(0, 60)])
    let expected = 1 / Double(ScoreTimebase.ticksPerQuarter)
    let actual = map.durationSeconds(fromTick: fromTick, toTick: fromTick + 1)
    try saveClockObservation("large-origin-single-tick", ["quarterBPM": 60,
        "fromTick": fromTick, "toTick": fromTick + 1,
        "absoluteStartSeconds": map.timeSeconds(atTick: fromTick),
        "absoluteEndSeconds": map.timeSeconds(atTick: fromTick + 1),
        "expectedSeconds": expected, "actualSeconds": actual])
    #expect(actual > 0)
    #expect(clockClose(actual, expected))
}

// Closed-form integrals rounded from 100-digit Decimal evaluation of the exact
// binary input values; no floating-point production helper supplies these oracles.
private let clockIntegralCases: [(String, Double, Double, Int, Double)] = [
    ("small-positive", 1e-300, 2e-300, 3840, 4.1588830833596717e301),
    ("large-positive", 1e300, 2e300, 3840, 4.1588830833596717e-299),
    ("overflowing-ratio", 1e-300, 1e300, 3840, 8.289306334778564e-296),
    ("near-equal", 1, 1.000000000001, 3840, 59.99999999997),
    ("near-equal-small", 1e-300, 1.000000000001e-300, 3840, 5.999999999997e301),
    ("near-equal-large", 1e300, 1.000000000001e300, 3840, 5.999999999996999e-299),
    ("adjacent-tempos", 60, 60.00000000000001, 3840, 0.9999999999999999),
    ("full-double-range", .leastNonzeroMagnitude, .greatestFiniteMagnitude, 3840, 4.853629654405316e-304),
    ("normal-boundary-single-tick", .leastNormalMagnitude, 4.450147717014403e-308, 1, 4.867445031022593e305),
    ("subnormal-constant-single-tick", 1e-310, 1e-310, 1, 1.5625000000000048e308)
]

@Test(arguments: clockIntegralCases)
private func tempoClockMatchesIndependentHighPrecisionIntegrals(example: (String, Double, Double, Int, Double)) throws {
    for reverse in example.1 == example.2 ? [false] : [false, true] {
        let first = reverse ? example.2 : example.1
        let last = reverse ? example.1 : example.2
        let ramp = clockTempo(0, first, endTick: example.3, endBPM: last)
        for archived in [false, true] {
            let map = archived
                ? ScoreTempoMap(performanceEvents: [ramp])
                : ScoreTempoMap(explicitTempoEvents: [clockTempo(0, first), clockTempo(example.3, last)], tempoRamps: [ramp])
            let absolute = map.timeSeconds(atTick: example.3)
            let duration = map.durationSeconds(fromTick: 0, toTick: example.3)
            try saveClockObservation("oracle-\(example.0)-\(reverse)-\(archived)", [
                "startBPM": first, "endBPM": last, "durationTicks": example.3,
                "expectedSeconds": example.4, "absoluteSeconds": absolute, "durationSeconds": duration])
            #expect(clockClose(absolute, example.4))
            #expect(clockClose(duration, example.4))
            #expect(map.quarterBPM(atTick: 0) == first)
            #expect(map.quarterBPM(atTick: example.3) == last)
            #expect(map.performanceEvents().contains(ramp))
        }
    }
}

@Test(arguments: [0, 1 << 55], [false, true])
private func tempoClockKeepsPartitionsAndBreakpointsEquivalent(origin: Int, accelerando: Bool) throws {
    let q = ScoreTimebase.ticksPerQuarter
    let first = accelerando ? 60.0 : 120.0
    let last = accelerando ? 120.0 : 60.0
    let full = clockTempo(origin, first, endTick: origin + 4 * q, endBPM: last)
    let prefix = [clockTempo(0, first)]
    let maps = [
        ScoreTempoMap(performanceEvents: prefix + [full]),
        ScoreTempoMap(performanceEvents: prefix + [full, clockTempo(origin + 2 * q, 90)]),
        ScoreTempoMap(performanceEvents: prefix + [
            clockTempo(origin, first, endTick: origin + 2 * q, endBPM: 90),
            clockTempo(origin + 2 * q, 90, endTick: origin + 4 * q, endBPM: last)])
    ]
    let offsets = [0, 1, q / 4, q, q + 1, 2 * q, 3 * q, 4 * q]
    func expected(_ start: Int, _ end: Int) -> Double {
        let from = Double(start) / Double(q)
        let delta = Double(end - start) / Double(q)
        return accelerando ? 4 * log1p(delta / (4 + from)) : -4 * log1p(-delta / (8 - from))
    }
    let whole = expected(0, 4 * q)
    var partitions: [Double] = []
    for map in maps {
        #expect(map.quarterBPM(atTick: origin + 2 * q) == 90)
        var sum = 0.0
        for (start, end) in zip(offsets, offsets.dropFirst()) {
            let actual = map.durationSeconds(fromTick: origin + start, toTick: origin + end)
            #expect(clockClose(actual, expected(start, end)))
            sum += actual
        }
        #expect(clockClose(sum, whole))
        #expect(clockClose(map.durationSeconds(fromTick: origin, toTick: origin + 4 * q), whole))
        if origin == 0 {
            for end in offsets { #expect(clockClose(map.timeSeconds(atTick: end), expected(0, end))) }
        }
        partitions.append(sum)
    }
    try saveClockObservation("partitions-\(origin)-\(accelerando)", ["origin": origin, "startBPM": first,
        "endBPM": last, "expectedSeconds": whole, "partitionSums": partitions])
}

@Test
private func tempoClockRetainsValidationAndDefaultPolicies() {
    let q = ScoreTimebase.ticksPerQuarter
    for invalid in [-1.0, 0, .nan, .infinity, -.infinity] {
        let empty = ScoreTempoMap(performanceEvents: [], defaultQuarterBPM: invalid)
        #expect(empty.quarterBPM(atTick: 0) == 120 && empty.timeSeconds(atTick: q) == 0.5)
        let filtered = ScoreTempoMap(explicitTempoEvents: [clockTempo(-1, 20), clockTempo(0, invalid), clockTempo(q, 60)], tempoRamps: [], defaultQuarterBPM: 240)
        #expect(filtered.quarterBPM(atTick: 0) == 60 && filtered.timeSeconds(atTick: q) == 1)
        #expect(filtered.performanceEvents().allSatisfy { $0.tick >= 0 && $0.quarterBPM.isFinite && $0.quarterBPM > 0 })
        let badRamps = ScoreTempoMap(explicitTempoEvents: [clockTempo(0, 60)], tempoRamps: [
            clockTempo(-1, 60, endTick: q, endBPM: 120),
            clockTempo(q, 60, endTick: q, endBPM: 120),
            clockTempo(0, invalid, endTick: q, endBPM: 120),
            clockTempo(0, 60, endTick: q, endBPM: invalid)])
        #expect(badRamps.performanceEvents() == [clockTempo(0, 60)])
        #expect(badRamps.timeSeconds(atTick: q) == 1)
    }
    let fallback = ScoreTempoMap(performanceEvents: [], defaultQuarterBPM: 1e-200)
    #expect(fallback.quarterBPM(atTick: 0) == 1e-200)
    #expect(clockClose(fallback.timeSeconds(atTick: q), 6e201))
}

@Test
private func tempoClockHandlesClampedAndMaximumTickBoundaries() {
    let q = ScoreTimebase.ticksPerQuarter
    let fixed = ScoreTempoMap(performanceEvents: [clockTempo(0, 60)])
    #expect(fixed.timeSeconds(atTick: .min) == 0)
    #expect(fixed.quarterBPM(atTick: .min) == 60)
    #expect(fixed.durationSeconds(fromTick: .min, toTick: -1) == 0)
    #expect(fixed.durationSeconds(fromTick: .min, toTick: q) == 1)
    #expect(fixed.durationSeconds(fromTick: q, toTick: 0) == 0)
    #expect(fixed.durationSeconds(fromTick: q, toTick: q) == 0)
    #expect(clockClose(fixed.durationSeconds(fromTick: .max - 1, toTick: .max), 1 / Double(q)))
    let ramp = ScoreTempoMap(performanceEvents: [clockTempo(0, 60, endTick: .max, endBPM: 120)])
    #expect(ramp.quarterBPM(atTick: Int.max / 2) == 90)
    #expect(ramp.quarterBPM(atTick: .max) == 120)
    #expect(clockClose(ramp.timeSeconds(atTick: .max), Double(Int.max) / Double(q) * log(2)))
    #expect(clockClose(ramp.durationSeconds(fromTick: .max - 1, toTick: .max), 0.5 / Double(q)))
}
