import MIDIFile
import MusicCore

struct WrittenBars {
    typealias Rhythm = MIDIPianoRhythm
    private typealias Problem = Rhythm.Problem
    private static let quarter = Rhythm.ticksPerQuarter
    private struct Meter {
        let tick: Int
        let value: ScoreMeter
        let origin: Rhythm.Origin
        let length: Int

        init(_ value: ScoreMeter, at tick: Int, origin: Rhythm.Origin) throws {
            if value.isSenzaMisura { throw Problem.unsupportedMeter }
            guard let part = value.components.first else { throw Problem.invalidMeter }
            for component in value.components {
                guard component.beatType > 0, !component.beatGroups.isEmpty,
                      component.beatGroups.allSatisfy({ $0 > 0 }) else { throw Problem.invalidMeter }
            }
            // Bound individual values and their count before summing user input.
            guard value.components.count == 1, part.beatGroups.count <= 255,
                  part.beatGroups.allSatisfy({ $0 <= 255 }), part.beats <= 255,
                  part.beatType.nonzeroBitCount == 1 else { throw Problem.unsupportedMeter }
            // The smallest written value is a 1024th, or 1/256 quarter.
            // A valid denominator can exceed this reader's notation grid.
            let whole = 4 * quarter
            guard whole.isMultiple(of: part.beatType), whole / part.beatType >= RhythmGrid.finest else {
                throw Problem.unsupportedMeter
            }
            self.tick = tick
            self.value = value
            self.origin = origin
            length = quarter * 4 * part.beats / part.beatType
        }
    }

    let measures: [Rhythm.Measure]
    let padded: Bool

    init(reading: MIDIPianoRhythm) {
        measures = reading.measures
        padded = reading.issues.contains(.paddedLastMeasure)
    }

    init(timeline: MIDIPianoTimeline, keys: PianoKeys, clock: RhythmClock,
         configuration: Rhythm.Configuration) throws {
        let end = try clock.written(keys.end)
        var changes: [Meter] = []
        var current: MIDIPianoTimeline.Change?
        func record(_ change: MIDIPianoTimeline.Change) throws {
            guard case let .meter(value, _, _) = change.value, value != changes.last?.value else { return }
            let at = try clock.written(change.tick)
            if change.tick > 0, at <= (changes.last?.tick ?? 0), let id = change.sources.last {
                throw Problem.offGridMeter(id)
            }
            changes.append(try Meter(value, at: at, origin: .declared(change.sources)))
        }
        for change in timeline.changes {
            try Task.checkCancellation()
            guard case .meter = change.value, change.tick < keys.end || change.tick == 0 else { continue }
            if let prior = current, change.tick != prior.tick { try record(prior) }
            current = change
        }
        if let current { try record(current) }

        let declared = changes.first?.tick == 0
        if let confirmed = configuration.initialMeter {
            guard !declared else { throw Problem.invalidMeter }
            changes.insert(try Meter(confirmed, at: 0, origin: .confirmed), at: 0)
        }
        var pickup = 0
        if let value = configuration.pickup {
            let units = Int128(value.units) * Int128(Self.quarter)
            guard value.units >= 0, value.unitsPerQuarter > 0,
                  units % Int128(value.unitsPerQuarter) == 0,
                  let ticks = Int(exactly: units / Int128(value.unitsPerQuarter)),
                  ticks.isMultiple(of: Self.quarter / 256) else { throw Problem.invalidPickup }
            pickup = ticks
        }
        let first = changes.first.flatMap { $0.tick == 0 ? $0 : nil }
        if first == nil || configuration.pickup == nil {
            let next = changes.dropFirst(first == nil ? 0 : 1).first?.tick
            let accent = try Self.pattern(keys: keys, clock: clock, until: next ?? end, meter: first)
            if first == nil {
                guard let accent else { throw Problem.chooseMeter }
                changes.insert(try Meter(accent.meter, at: 0, origin: .inferred), at: 0)
            }
            if configuration.pickup == nil, let accent, accent.phase > 0,
               let initial = changes.first, (next ?? end) % initial.length == accent.phase,
               let firstAttack = keys.attacks.first, try clock.written(firstAttack.event.tick) < accent.phase {
                pickup = accent.phase
            }
        }
        guard let initial = changes.first, pickup < initial.length else { throw Problem.invalidPickup }
        var bars: [Rhythm.Measure] = []
        var start = 0
        var i = 0
        repeat {
            try Task.checkCancellation()
            guard bars.count < 65_536 else { throw Problem.capacityExceeded }
            if i + 1 < changes.count, changes[i + 1].tick == start { i += 1 }
            let meter = changes[i]
            let partial = bars.isEmpty && pickup > 0
            let stop = start + (partial ? pickup : meter.length)
            if i + 1 < changes.count, changes[i + 1].tick < stop,
               case let .declared(ids) = changes[i + 1].origin, let id = ids.last {
                throw Problem.offGridMeter(id)
            }
            let span = ScoreMeasureSpan(partID: "piano", measureNumber: bars.count + 1,
                                        sourceMeasureIndex: bars.count, sourceMeasureNumberToken: nil,
                                        occurrenceIndex: bars.count, startTick: start, endTick: stop)
            bars.append(.init(span: span, meter: meter.value, meterOrigin: meter.origin,
                              pickup: partial ? (configuration.pickup == nil ? .inferred : .confirmed) : nil))
            start = stop
        } while start < end
        measures = bars
        padded = start > end
    }

    /// Compare repeated strong attacks on an eighth grid. Isolated accents,
    /// even dynamics and equally supported periods require a choice.
    private static func pattern(keys: PianoKeys, clock: RhythmClock, until end: Int,
                                meter: Meter?) throws -> (meter: ScoreMeter, phase: Int)? {
        let step = quarter / 2
        let window = min(512 * step, end)
        var pulses: [Int: Int] = [:]
        for note in keys.attacks {
            try Task.checkCancellation()
            let t = try clock.written(note.event.tick)
            if t >= window { break }
            let ix = (t + step / 2) / step
            if abs(t - ix * step) <= step / 8 {
                pulses[ix] = max(pulses[ix] ?? 0, note.velocity)
            }
        }
        guard pulses.count >= 6 else { return nil }
        let mean = pulses.values.reduce(0, +) / pulses.count
        let peaks = pulses.filter { $0.value >= mean + 12 }.keys.sorted()
        guard peaks.count >= 3 else { return nil }
        let periods: [Int]
        if let meter {
            guard meter.length.isMultiple(of: step) else { return nil }
            periods = [meter.length / step]
        } else {
            periods = [4, 6, 8, 10, 12, 14, 18, 24]
        }
        var candidates: [(period: Int, phase: Int, score: Int)] = []
        for period in periods {
            let grouped = Dictionary(grouping: peaks, by: { $0 % period })
            for (phase, times) in grouped where times.count >= 3 {
                let slots = 1 + max(0, window - 1 - phase * step) / (period * step)
                let score = 200 * times.count / (slots + peaks.count)
                if score >= 80 { candidates.append((period, phase, score)) }
            }
        }
        candidates.sort { $0.score > $1.score }
        guard let best = candidates.first,
              candidates.count == 1 || best.score >= candidates[1].score + 10 else { return nil }
        let phase = best.phase * step
        if let meter { return (meter.value, phase) }
        let period = best.period
        let simple = pulses.keys.count { ($0 - best.phase).isMultiple(of: 2) }
        let compound = pulses.keys.count { ($0 - best.phase).isMultiple(of: 3) }
        if period.isMultiple(of: 6), simple == compound { return nil }
        let eighths = !period.isMultiple(of: 2) || (period.isMultiple(of: 6) && compound > simple)
        let value = ScoreMeter(beats: eighths ? period : period / 2, beatType: eighths ? 8 : 4)
        return (value, phase)
    }

    func index(at tick: Int) -> Int {
        var lo = 0
        var hi = measures.count
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if measures[mid].span.startTick <= tick { lo = mid } else { hi = mid }
        }
        return lo
    }
}

extension MIDIPianoRhythm.Measure {
    var beatTicks: Int {
        let unit = 4 * MIDIPianoRhythm.ticksPerQuarter / meter.primaryBeatType
        let compound = meter.primaryBeatType >= 8 && meter.totalBeats > 3 && meter.totalBeats.isMultiple(of: 3)
        return compound ? unit * 3 : unit
    }
}
