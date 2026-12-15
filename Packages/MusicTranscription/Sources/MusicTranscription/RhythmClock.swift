import MIDIFile

/// Source ticks are projected once onto a separate written axis. Each timing
/// segment carries 32 fractional bits into the next; one rounding error is
/// at most 2^-33 written units. The original clock is never resampled.
struct RhythmClock {
    private typealias Problem = MIDIPianoRhythm.Problem
    private static let quarter = UInt128(MIDIPianoRhythm.ticksPerQuarter)
    private struct Segment {
        let tick: UInt64
        let offset: UInt128
        let numerator: UInt128
        let denominator: UInt128

        func fixed(_ time: UInt64) throws -> UInt128 {
            let product = UInt128(time - tick) * numerator
            let (whole, remainder) = product.quotientAndRemainder(dividingBy: denominator)
            guard whole < UInt128(Int.max / 256) else { throw Problem.capacityExceeded }
            let value = offset + (whole << 32) + ((remainder << 32) + denominator / 2) / denominator
            guard value < UInt128(Int.max / 256) << 32 else { throw Problem.capacityExceeded }
            return value
        }
    }
    private var segments: [Segment] = []

    init(timeline: MIDIPianoTimeline, configuration: MIDIPianoRhythm.Configuration, end: UInt64) throws {
        let anchors = configuration.quarterAnchors
        if !anchors.isEmpty {
            guard anchors.first == 0, anchors.count > 1, let last = anchors.last, last >= end,
                  configuration.microsecondsPerQuarter == nil else { throw Problem.invalidAnchors }
            for i in 1..<anchors.count {
                try Task.checkCancellation()
                let t = anchors[i - 1]
                guard anchors[i] > t else { throw Problem.invalidAnchors }
                segments.append(Segment(tick: t, offset: UInt128(i - 1) * Self.quarter << 32,
                                        numerator: Self.quarter, denominator: UInt128(anchors[i] - t)))
            }
            return
        }

        var tempo = configuration.microsecondsPerQuarter
        if tempo == 0 { throw Problem.invalidTempo }
        if case .ticksPerQuarter = timeline.source.division, tempo != nil { throw Problem.invalidTempo }
        var thirtySeconds: UInt8 = 8
        var time: UInt64 = 0
        var index = 0
        let changes = timeline.changes
        repeat {
            var oldTempo = tempo
            let oldThirtySeconds = thirtySeconds
            while index < changes.count, changes[index].tick == time {
                try Task.checkCancellation()
                switch changes[index].value {
                case let .meter(_, _, n): thirtySeconds = n
                case let .tempo(value):
                    if time == 0, configuration.microsecondsPerQuarter != nil { throw Problem.invalidTempo }
                    tempo = value
                case .key: break
                }
                index += 1
            }
            let n = Self.quarter * UInt128(thirtySeconds)
            let numerator: UInt128
            let denominator: UInt128
            switch timeline.source.division {
            case let .ticksPerQuarter(ticks):
                numerator = n
                denominator = UInt128(ticks) * 8
                oldTempo = tempo // PPQN is independent of the playback tempo.
            case let .smpte(rate, ticks):
                guard let tempo else { throw Problem.chooseTempo }
                let fps = rate.framesPerSecond
                numerator = n * UInt128(fps.denominator) * 1_000_000
                denominator = 8 * UInt128(fps.numerator) * UInt128(ticks) * UInt128(tempo)
            }
            if time == 0 || tempo != oldTempo || thirtySeconds != oldThirtySeconds {
                let offset = try segments.last?.fixed(time) ?? 0
                segments.append(Segment(tick: time, offset: offset, numerator: numerator, denominator: denominator))
            }
            guard index < changes.count else { break }
            time = changes[index].tick
        } while time <= end
        _ = try written(end)
    }

    func written(_ tick: UInt64) throws -> Int {
        var lo = 0
        var hi = segments.count
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if segments[mid].tick <= tick { lo = mid } else { hi = mid }
        }
        return Int((try segments[lo].fixed(tick) + (1 << 31)) >> 32)
    }
}
