import MusicCore

extension RhythmGrid {
    private struct Window: Hashable {
        let track: Int
        let start: Int
    }

    private struct Candidate {
        let group: Group
        let members: [(index: Int, tick: Int)]
        let support: Int
        let cost: Int
        let uncertainTail: Bool
    }

    /// Four or more onsets can fit both a fine division and a coarser
    /// triplet with subdivisions. Compare them before committing the attacks.
    mutating func detectUnequalTuplets(keys: PianoKeys, bars: WrittenBars,
                                       windows: [(Int, Int)]) throws {
        var choices: [Candidate] = []
        for (span, shift) in windows {
            var regions: [Window: [Int]] = [:]
            for (i, position) in values.enumerated() {
                if i.isMultiple(of: 256) { try Task.checkCancellation() }
                let t = position.raw
                let bar = bars.measures[bars.index(at: t)].span
                let base = bar.startTick + shift
                guard t >= base else { continue }
                let start = base + (t - base) / span * span
                guard start + span <= bar.endTick else { continue }
                let key = Window(track: keys.attacks[i].event.id.track, start: start)
                regions[key, default: []].append(i)
            }
            for (key, indices) in regions where indices.count >= 4 {
                try Task.checkCancellation()
                for count in [7, 9] {
                    let group = Group(track: key.track, start: key.start, span: span, count: count, divided: count == 7)
                    if let choice = try alternative(group, indices: indices) { choices.append(choice) }
                }
            }
        }
        try choices.sort {
            try Task.checkCancellation()
            return ($0.cost, -$0.support, $0.group.span, $0.group.start, $0.group.track, $0.group.count)
                < ($1.cost, -$1.support, $1.group.span, $1.group.start, $1.group.track, $1.group.count)
        }
        for choice in choices {
            try Task.checkCancellation()
            let group = choice.group
            if choice.members.contains(where: { values[$0.index].group != nil }) {
                let ratio = ScoreTimeModification(actualNotes: group.count, normalNotes: group.normal)
                alternatives.append(.alternativeTuplet(attacks: choice.members.map { keys.attacks[$0.index].event.id },
                                                       startTick: group.start, endTick: group.end, ratio: ratio))
                for (i, _) in choice.members { values[i].uncertain = true }
                continue
            }
            for (i, tick) in choice.members {
                try Task.checkCancellation()
                values[i].group = group
                values[i].start = tick
                if choice.uncertainTail { values[i].uncertain = true }
            }
        }
    }

    /// The same track must support every step of an unequal group. Chord
    /// members at one onset contribute a single vote. Compare held and
    /// slightly detached gates over the complete phrase, not just its prefix.
    private func alternative(_ group: Group, indices: [Int]) throws -> Candidate? {
        let step = group.step
        let slack = min(2 * tolerance, step / 3)
        var members: [(index: Int, tick: Int)] = []
        var starts: [Int] = []
        for i in indices {
            try Task.checkCancellation()
            let position = values[i]
            // Repeated strikes which already share a proposed onset
            // must be separated before they can support a complete group.
            guard position.group == nil, !position.uncertain, let gate = position.gate,
                  gate * 4 >= step else { return nil }
            let tick = group.start + Self.nearest(position.raw - group.start, step: step)
            guard tick < group.end, abs(tick - position.raw) <= slack else { return nil }
            if tick != members.last?.tick { starts.append(members.count) }
            members.append((i, tick))
        }
        // Exact binary subdivisions already explain a dotted rhythm.
        guard starts.count >= 4, members.first?.tick == group.start,
              indices.contains(where: { !(values[$0].raw - group.start).isMultiple(of: group.span / 32) })
        else { return nil }
        var cost = 0
        var unequal = false
        var uncertainTail = false
        for (index, first) in starts.enumerated() {
            let last = index + 1 == starts.count
            let after = last ? members.count : starts[index + 1]
            let onset = members[first].tick
            let duration = (last ? group.end : members[after].tick) - onset
            if duration != step { unequal = true }
            var best: Int?
            var crosses = false
            for (i, _) in members[first..<after] {
                try Task.checkCancellation()
                guard let gate = values[i].gate else { return nil }
                let error = min(abs(gate - duration), abs(gate - duration * 19 / 20))
                if error <= max(Rhythm.ticksPerQuarter / 480, duration / 10) {
                    best = min(best ?? Int.max, abs(onset - values[i].raw) + error)
                } else if last && gate > duration {
                    crosses = true
                } else {
                    // An unrelated short strike cannot borrow the gate
                    // of another chord member at the same grid point.
                    return nil
                }
            }
            if let best { cost += best }
            else if crosses {
                cost += step
                uncertainTail = true
            } else { return nil }
        }
        guard unequal else { return nil }
        return Candidate(group: group, members: members, support: starts.count,
                         cost: cost * Rhythm.ticksPerQuarter / group.span, uncertainTail: uncertainTail)
    }
}
