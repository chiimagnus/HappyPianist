import MIDIFile

/// Finite local alternatives. Uniform changes of tempo leave PPQN positions unchanged.
struct RhythmGrid {
    typealias Rhythm = MIDIPianoRhythm
    private static let q = Rhythm.ticksPerQuarter
    static let finest = q / 256
    struct Group: Hashable {
        let track: Int
        let start: Int
        let span: Int
        let count: Int
        var divided = false
        var step: Int { span / (divided ? 2 * count : count) }
        var normal: Int { count == 9 || divided ? 8 : count == 3 ? 2 : 4 }
        var end: Int { start + span }
        var quantum: Int { RhythmGrid.finest * normal / count }
        func binaryBoundary(after tick: Int) -> Int {
            let step = RhythmGrid.finest * normal
            return start + ((tick - start) / step + 1) * step
        }
        var id: String { "\(track).\(start).\(span).\(count).\(normal)" }
    }

    struct Placement {
        let raw: Int
        let binary: Bool
        var start: Int
        var gate: Int?
        var end: Int?
        var group: Group?
        var uncertain = false
        var alternativeEnd: Int?
    }

    var values: [Placement] = []
    var alternatives: [Rhythm.Issue] = []
    let tolerance: Int

    init(keys: PianoKeys, clock: RhythmClock, bars: WrittenBars,
         timing: Rhythm.Configuration.Timing) throws {
        tolerance = timing == .precise ? Self.q / 128 : Self.q / 16
        let limit = bars.measures.last?.span.endTick ?? 0
        var last: [Int: Int] = [:]
        var next = [Int?](repeating: nil, count: keys.attacks.count)
        for (i, note) in keys.attacks.enumerated() {
            try Task.checkCancellation()
            let raw = try clock.written(note.event.tick)
            let gate = try note.release.map { try clock.written($0.tick) - raw }
            let bar = bars.measures[bars.index(at: raw)]
            let step = min(Self.q / 16, 4 * Self.q / bar.meter.primaryBeatType)
            let binary = (raw - bar.span.startTick).isMultiple(of: step)
                && (gate.map { $0 > 0 && $0.isMultiple(of: step) } ?? false)
            let start = binary ? raw : Self.snap(raw, tolerance: tolerance)
            var placement = Placement(raw: raw, binary: binary, start: start, gate: gate)
            if let previous = last[note.key], keys.attacks[previous].event.tick < note.event.tick {
                next[previous] = i
                if values[previous].start >= start {
                    values[previous].uncertain = true
                    placement.uncertain = true
                }
            }
            last[note.key] = i
            values.append(placement)
        }
        try detectTuplets(keys: keys, bars: bars, next: next)
        for (i, note) in keys.attacks.enumerated() {
            try Task.checkCancellation()
            if let j = next[i], values[i].start >= values[j].start {
                for index in [i, j] {
                    let exact = Self.nearest(values[index].raw, step: Self.finest)
                    values[index].start = exact
                    values[index].group = nil
                    values[index].uncertain = true
                }
                guard values[i].start < values[j].start else {
                    throw Rhythm.Problem.unresolvedRepetition(note.event.id, keys.attacks[j].event.id)
                }
            }
            if values[i].start >= limit {
                // An unresolved attack at EOT can sit exactly on the final
                // boundary. Do not move it into a preceding silent bar.
                let onBoundary = note.event.tick == keys.end && values[i].raw == limit
                values[i].start = onBoundary ? limit : max(0, limit - Self.finest)
                values[i].group = nil
                values[i].uncertain = true
            }
        }
        var nextOnTrack: [Int: Int] = [:]
        var afterChord = [Int?](repeating: nil, count: keys.attacks.count)
        for i in keys.attacks.indices.reversed() {
            try Task.checkCancellation()
            let attack = keys.attacks[i]
            let track = attack.event.id.track
            if let j = nextOnTrack[track] {
                afterChord[i] = values[j].start == values[i].start ? afterChord[j] : j
            }
            nextOnTrack[track] = i
            guard let release = attack.release, release.tick > attack.event.tick,
                  let gate = values[i].gate else { continue }
            let onset = values[i].start
            if let g = values[i].group, onset == g.start, gate >= g.span - g.span / 10 {
                values[i].group = nil
            }
            var end: Int
            if values[i].binary, values[i].group == nil {
                end = onset + gate
            } else if let g = values[i].group, onset + gate <= g.end + min(tolerance, g.step / 4) {
                let unit = gate * 4 < 3 * g.step ? g.step / 2 : g.step
                end = min(g.end, onset + max(unit, Self.nearest(gate, step: unit)))
            } else {
                let portion = values[i].group?.end ?? onset
                end = portion + Self.length(gate, prefix: portion - onset, tolerance: tolerance)
            }
            if let j = next[i], release.tick <= keys.attacks[j].event.tick {
                guard values[j].start > onset else {
                    throw Rhythm.Problem.unresolvedRepetition(attack.event.id, keys.attacks[j].event.id)
                }
                if end > values[j].start {
                    let bound = values[j].start
                    if let g = values[i].group, bound < g.end {
                        end = bound - (bound - onset) % g.quantum
                    } else {
                        end = bound - bound % Self.finest
                    }
                    guard end > onset else {
                        throw Rhythm.Problem.unresolvedRepetition(attack.event.id, keys.attacks[j].event.id)
                    }
                }
            }
            values[i].end = min(end, limit)
            if let j = afterChord[i], values[i].group == nil,
               end > onset, end - onset <= Self.q, values[j].start == 2 * end - onset,
               next[i].map({ values[$0].start >= values[j].start }) ?? true {
                values[i].alternativeEnd = values[j].start
            } else if let j = afterChord[i], values[i].group == nil, end - onset > gate {
                // A slightly shortened syncopation may extend to the beat.
                // Keep the nearer endpoint until a caller confirms the reading.
                let bar = bars.measures[bars.index(at: end)]
                let beat = bar.beatTicks
                let gap = beat - (end - bar.span.startTick) % beat
                let aligned = end + gap
                if end - onset >= beat, gap <= beat / 8, aligned <= bar.span.endTick,
                   values[j].start >= aligned, next[i].map({ values[$0].start >= aligned }) ?? true {
                    values[i].alternativeEnd = aligned
                }
            }
            let error = abs((values[i].end ?? onset) - onset - gate)
            if error > max(tolerance, gate / 10) || gate < Self.finest ||
                abs(values[i].raw - onset) > Self.q / 480 ||
                (values[i].group == nil && !onset.isMultiple(of: Self.q / 32)) {
                values[i].uncertain = true
            }
        }
        try preferCoordinatedChords(keys: keys)
    }

    /// A complete two-track chord released together, followed by a shared
    /// half-length gap, supports the longer detached reading. Keep both ends.
    private mutating func preferCoordinatedChords(keys: PianoKeys) throws {
        var i = 0
        var heldUntil = 0
        while i < values.count {
            let first = i
            let start = values[i].start
            let other = values[i].alternativeEnd
            var uniform = other != nil && start >= heldUntil
            var otherTrack = false
            while i < values.count && values[i].start == start {
                try Task.checkCancellation()
                if keys.attacks[i].event.id.track != keys.attacks[first].event.id.track { otherTrack = true }
                if values[i].alternativeEnd != other || other != 2 * (values[i].end ?? start) - start { uniform = false }
                heldUntil = max(heldUntil, values[i].end ?? start)
                i += 1
            }
            if uniform, otherTrack, i < values.count, let other, values[i].start == other {
                for j in first..<i {
                    values[j].alternativeEnd = values[j].end
                    values[j].end = other
                }
                heldUntil = other
            }
        }
    }

    static func nearest(_ t: Int, step: Int) -> Int { (t + step / 2) / step * step }

    private static func snap(_ raw: Int, tolerance: Int) -> Int {
        for power in 0...8 {
            let step = q >> power
            let t = nearest(raw, step: step)
            if abs(t - raw) <= min(tolerance, step / 3) { return t }
        }
        return nearest(raw, step: finest)
    }

    /// Prefer the coarsest plausible notated interval. A short release gap is
    /// common in exported scores; its ticks still belong to the performance.
    private static func length(_ gate: Int, prefix: Int, tolerance: Int) -> Int {
        // A tied note has one release gap, measured against its whole gate.
        let tail = max(1, gate - prefix)
        for power in 0...8 {
            let step = q >> power
            let held = nearest(tail, step: step)
            let spaced = nearest(max(1, (gate * 20 + 9) / 19 - prefix), step: step)
            let allowance = min(max(tolerance, gate / 100), step / 3)
            if held > 0, abs(held - tail) <= allowance { return held }
            if spaced > 0, abs((prefix + spaced) * 19 / 20 - gate) <= allowance { return spaced }
        }
        return max(finest, nearest(tail, step: finest))
    }

    /// Require evidence at multiple different slots on the same track.
    /// A chord repeated at one position never increases the support count.
    private mutating func detectTuplets(keys: PianoKeys, bars: WrittenBars, next: [Int?]) throws {
        guard values.count >= 2 else { return }
        let q = Self.q
        let windows = [(q / 4, 0), (q / 2, 0), (q, 0), (2 * q, 0), (2 * q, q)]
        for count in [9, 7, 5, 3] {
            // Compare unequal subdivisions before a coarser triplet can
            // claim just the first and last attacks of a denser group.
            if count == 3 { try detectUnequalTuplets(keys: keys, bars: bars, windows: windows) }
            for (span, shift) in windows {
                var slots: [Group: UInt16] = [:]
                var nonbinary: Set<Group> = []
                var lengths: [Group: UInt16] = [:]
                var sustained: [Group: UInt16] = [:]
                var members: [(index: Int, group: Group, at: Int)] = []
                let step = span / count
                let slack = min(tolerance, step / 6)
                for (i, position) in values.enumerated() {
                    if i.isMultiple(of: 256) { try Task.checkCancellation() }
                    guard position.group == nil else { continue }
                    let tick = position.raw
                    let bar = bars.measures[bars.index(at: tick)].span
                    let base = bar.startTick + shift
                    guard tick + slack >= base else { continue }
                    let origin = base + (tick - base + slack) / span * span
                    guard origin + span <= bar.endTick else { continue }
                    let offset = Self.nearest(max(0, tick - origin), step: step)
                    guard offset < span, abs(tick - origin - offset) <= slack else { continue }
                    // A brief independent strike near a supported chord
                    // cannot silently acquire half of a much longer slot.
                    if let gate = position.gate, gate * 4 < step { continue }
                    // A fresh strike before this slot's end contradicts a full slot.
                    if let j = next[i], values[j].raw + slack < origin + offset + step { continue }
                    let group = Group(track: keys.attacks[i].event.id.track, start: origin, span: span, count: count)
                    let bit: UInt16 = 1 << (offset / step)
                    slots[group, default: 0] |= bit
                    if !position.binary { nonbinary.insert(group) }
                    if let gate = position.gate {
                        if abs(gate - step) <= max(Self.q / 480, step / 8) {
                            lengths[group, default: 0] |= bit
                        } else if offset + 2 * step <= span, abs(gate - 2 * step) <= max(Self.q / 480, step / 4) {
                            sustained[group, default: 0] |= bit
                        }
                    }
                    members.append((i, group, origin + offset))
                }
                for (j, item) in members.enumerated() {
                    if j.isMultiple(of: 256) { try Task.checkCancellation() }
                    guard nonbinary.contains(item.group), let mask = slots[item.group] else { continue }
                    // A missing attack can mean a rest or a longer note.
                    // A two-slot gate is evidence only across a vacant slot.
                    if mask.nonzeroBitCount < count {
                        let extended = (sustained[item.group] ?? 0) & ~(mask >> 1)
                        let support = (lengths[item.group] ?? 0) | extended
                        guard mask.nonzeroBitCount == count - 1, support == mask else { continue }
                    }
                    values[item.index].start = item.at
                    values[item.index].group = item.group
                }
            }
        }
    }
}
