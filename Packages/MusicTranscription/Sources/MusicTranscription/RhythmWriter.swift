import MIDIFile
import MusicCore

struct RhythmWriter {
    typealias Rhythm = MIDIPianoRhythm
    typealias Group = RhythmGrid.Group
    private static let q = Rhythm.ticksPerQuarter
    private let bars: WrittenBars
    private var remaining = 1_048_576
    private var boundaries: [Int: Group] = [:]
    private var unresolvedRests: [Rhythm.Issue] = []

    private struct Figure {
        let type: ScoreNoteType
        let dots: Int
        let units: Int
    }

    private static let figures: [Figure] = {
        var list: [Figure] = []
        for (power, type) in ScoreNoteType.allCases.enumerated() {
            let base = (q / 256) << power
            for dots in 0...2 where base.isMultiple(of: 1 << dots) {
                list.append(.init(type: type, dots: dots, units: 2 * base - (base >> dots)))
            }
        }
        return list.sorted { $0.units > $1.units }
    }()

    static func write(timeline: MIDIPianoTimeline, keys: PianoKeys, clock: RhythmClock,
                      bars: WrittenBars, configuration: Rhythm.Configuration) throws -> Rhythm {
        let grid = try RhythmGrid(keys: keys, clock: clock, bars: bars, timing: configuration.timing)
        var writer = RhythmWriter(bars: bars)
        var groups: [String: Group] = [:]
        for position in grid.values {
            try Task.checkCancellation()
            if let g = position.group {
                groups[g.id] = g
                if position.start > g.start { writer.boundaries[position.start] = g }
                if let end = position.end, end < g.end { writer.boundaries[end] = g }
            }
        }
        var notes: [Rhythm.Note] = []
        var occupied: [Range<Int>] = []
        var uncertain: [Range<Int>] = []
        var issues = keys.issues + grid.alternatives
        if bars.padded { issues.append(.paddedLastMeasure) }
        var possibleNesting: Set<Group> = []
        let sourceEnd = try clock.written(keys.end)
        for (i, attack) in keys.attacks.enumerated() {
            try Task.checkCancellation()
            let id = attack.event.id
            let position = grid.values[i]
            let start = position.start
            let fragments: [Rhythm.Fragment]
            if let end = position.end, start < end {
                fragments = try writer.spell(start..<end, group: position.group, isRest: false)
                occupied.append(start..<end)
            } else {
                fragments = []
                if attack.release?.tick == attack.event.tick { issues.append(.zeroGate(id)) }
                // Only the key collector can prove all orderings have ended.
                // Never start a rest before that bound, or in a padded tail.
                let until = try clock.written(attack.occupancyEnd)
                let earliest = min(start, position.raw)
                if earliest < (bars.measures.last?.span.endTick ?? 0) {
                    let first = bars.measures[bars.index(at: earliest)].span.startTick
                    let last = bars.measures[bars.index(at: max(start, until - 1))].span.endTick
                    let step = RhythmGrid.finest
                    let ceiling = (until + step - 1) / step * step
                    let limit = until > start && last <= sourceEnd ? min(last, ceiling) : last
                    uncertain.append(first..<limit)
                }
            }
            if position.uncertain { issues.append(.uncertainTiming(id)) }
            if let group = position.group, group.count == 9, possibleNesting.insert(group).inserted {
                issues.append(.possibleNestedTuplet(groupID: group.id))
            }
            if let other = position.alternativeEnd {
                issues.append(.possibleDetached(id, alternativeEnd: other))
            }
            notes.append(.init(id: id, release: attack.release?.id, confirmedByTrack: attack.confirmed,
                               onsetTick: start, fragments: fragments))
        }
        occupied.append(contentsOf: uncertain)
        try occupied.sort {
            try Task.checkCancellation()
            return $0.lowerBound < $1.lowerBound
        }
        var rests: [Rhythm.Fragment] = []
        var cursor = 0
        for interval in occupied {
            try Task.checkCancellation()
            if interval.lowerBound > cursor {
                try rests.append(contentsOf: writer.spell(cursor..<interval.lowerBound, group: nil, isRest: true))
            }
            cursor = max(cursor, interval.upperBound)
        }
        if let end = bars.measures.last?.span.endTick, cursor < end {
            try rests.append(contentsOf: writer.spell(cursor..<end, group: nil, isRest: true))
        }
        issues.append(contentsOf: writer.unresolvedRests)
        return Rhythm(timeline: timeline, configuration: configuration, measures: bars.measures,
                      notes: notes, rests: rests, issues: issues, tupletGroups: groups,
                      uncertainOccupancy: try merging(uncertain))
    }

    private static func merging(_ intervals: [Range<Int>]) throws -> [Range<Int>] {
        let ordered = try intervals.sorted {
            try Task.checkCancellation()
            return $0.lowerBound < $1.lowerBound
        }
        var merged: [Range<Int>] = []
        for interval in ordered where !interval.isEmpty {
            try Task.checkCancellation()
            if let last = merged.last, interval.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, interval.upperBound)
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    static func voiceRests(rhythm: Rhythm, notes: [MIDIPianoVoices.Note], order: [Int]) throws
        -> (rests: [MIDIPianoVoices.Rest], gaps: [MIDIPianoVoices.Gap]) {
        var writer = RhythmWriter(bars: WrittenBars(reading: rhythm))
        var lanes: [Int: [Int]] = [:]
        for index in order {
            try Task.checkCancellation()
            guard let voice = notes[index].voice else { continue }
            if let previous = lanes[voice]?.last,
               rhythm.notes[previous].onsetTick == rhythm.notes[index].onsetTick { continue }
            lanes[voice, default: []].append(index)
        }
        var rests: [MIDIPianoVoices.Rest] = []
        var gaps: [MIDIPianoVoices.Gap] = []
        for voice in lanes.keys.sorted() {
            var prior: Rhythm.Fragment?
            var staff = MIDIPianoVoices.Staff.upper
            func write(_ interval: Range<Int>, until next: Rhythm.Fragment?) throws {
                guard !interval.isEmpty else { return }
                writer.boundaries.removeAll(keepingCapacity: true)
                if let prior, let id = prior.tuplet?.groupID, let group = rhythm.tupletGroups[id],
                   prior.endTick < group.end { writer.boundaries[prior.endTick] = group }
                if let next, let id = next.tuplet?.groupID, let group = rhythm.tupletGroups[id],
                   next.startTick > group.start { writer.boundaries[next.startTick] = group }
                func writeSilence(_ range: Range<Int>) throws {
                    for fragment in try writer.spell(range, group: nil, isRest: true) {
                        rests.append(.init(voice: voice, staff: staff, fragment: fragment))
                    }
                    for issue in writer.unresolvedRests {
                        if case let .unresolvedRest(range) = issue { gaps.append(.init(voice: voice, interval: range)) }
                    }
                    writer.unresolvedRests.removeAll(keepingCapacity: true)
                }

                let occupancy = rhythm.uncertainOccupancy
                var lower = 0
                var upper = occupancy.count
                while lower < upper {
                    let middle = lower + (upper - lower) / 2
                    if occupancy[middle].upperBound <= interval.lowerBound {
                        lower = middle + 1
                    } else {
                        upper = middle
                    }
                }
                var cursor = interval.lowerBound
                for block in occupancy[lower...] {
                    try Task.checkCancellation()
                    guard block.lowerBound < interval.upperBound else { break }
                    if cursor < block.lowerBound { try writeSilence(cursor..<block.lowerBound) }
                    let overlap = max(cursor, block.lowerBound)..<min(interval.upperBound, block.upperBound)
                    gaps.append(.init(voice: voice, interval: overlap))
                    cursor = overlap.upperBound
                }
                try writeSilence(cursor..<interval.upperBound)
            }
            for index in lanes[voice, default: []] {
                try Task.checkCancellation()
                let fragments = rhythm.notes[index].fragments
                guard let first = fragments.first, let last = fragments.last else { continue }
                if let prior, prior.measureIndex == first.measureIndex {
                    try write(prior.endTick..<first.startTick, until: first)
                } else {
                    if let prior {
                        try write(prior.endTick..<rhythm.measures[prior.measureIndex].span.endTick, until: nil)
                    }
                    staff = notes[index].staff
                    try write(rhythm.measures[first.measureIndex].span.startTick..<first.startTick, until: first)
                }
                staff = notes[index].staff
                prior = last
            }
            if let prior {
                try write(prior.endTick..<rhythm.measures[prior.measureIndex].span.endTick, until: nil)
            }
        }
        return (rests, gaps)
    }

    private mutating func spell(_ interval: Range<Int>, group: Group?, isRest: Bool) throws -> [Rhythm.Fragment] {
        var fragments: [Rhythm.Fragment] = []
        var cursor = interval.lowerBound
        while cursor < interval.upperBound {
            try Task.checkCancellation()
            let index = bars.index(at: cursor)
            let bar = bars.measures[index]
            var end = min(interval.upperBound, bar.span.endTick)
            var active: Group?
            if let group, cursor < group.end {
                active = group
                end = min(end, group.end)
            } else if !cursor.isMultiple(of: RhythmGrid.finest), let g = boundaries[cursor] {
                active = g
                end = min(end, g.end)
                if !(end - cursor).isMultiple(of: g.quantum) {
                    end = min(end, g.binaryBoundary(after: cursor))
                }
            } else if !end.isMultiple(of: RhythmGrid.finest), let g = boundaries[end] {
                if cursor < g.start {
                    end = g.start
                } else if (end - cursor).isMultiple(of: g.quantum) {
                    active = g
                } else {
                    end = min(end, g.binaryBoundary(after: cursor))
                }
            }
            let a = active?.count ?? 1
            let n = active?.normal ?? 1
            let nominal = (end - cursor) * a / n
            guard (end - cursor).isMultiple(of: active?.quantum ?? RhythmGrid.finest) else {
                // Two independently supported grids can leave a remainder
                // shorter than their next shared binary boundary. Preserve it
                // explicitly rather than moving either attack or inventing a tuplet.
                guard isRest, end > cursor, end - cursor < 8 * RhythmGrid.finest else {
                    throw Rhythm.Problem.unrepresentableRhythm
                }
                unresolvedRests.append(.unresolvedRest(cursor..<end))
                cursor = end
                continue
            }
            var largest = nominal
            if active == nil {
                let beat = bar.beatTicks
                let offset = (cursor - bar.span.startTick) % beat
                let exact = Self.figures.contains { $0.units == nominal }
                let simpleSyncopation = nominal == beat && offset * 2 == beat
                let crosses = !isRest && !simpleSyncopation && nominal + offset > beat &&
                    !(nominal + offset).isMultiple(of: beat)
                if offset > 0 && (!exact || crosses) { largest = min(largest, beat - offset) }
            }
            // Finish this rhythmic region on its own grid, even if the first
            // written figure ends halfway through a tuplet slot.
            repeat {
                try Task.checkCancellation()
                guard remaining > 0 else { throw Rhythm.Problem.capacityExceeded }
                remaining -= 1
                guard let figure = Self.figures.first(where: {
                    $0.units <= largest && $0.units.isMultiple(of: RhythmGrid.finest)
                }) else { throw Rhythm.Problem.unrepresentableRhythm }
                let next = cursor + figure.units * n / a
                let change = active.map { ScoreTimeModification(actualNotes: $0.count, normalNotes: $0.normal) }
                let tuplet = active.map { g in
                    ScoreTuplet(sourceID: nil, groupID: g.id,
                                role: cursor == g.start ? .start : next == g.end ? .stop : .continuation)
                }
                fragments.append(.init(measureIndex: index, startTick: cursor, endTick: next,
                                       rhythm: .init(noteType: figure.type, dotCount: figure.dots, timeModification: change),
                                       tuplet: tuplet, tieFromPrevious: !isRest && cursor > interval.lowerBound,
                                       tieToNext: !isRest && next < interval.upperBound))
                cursor = next
                largest = (end - cursor) * a / n
            } while active != nil && cursor < end
        }
        return fragments
    }
}
