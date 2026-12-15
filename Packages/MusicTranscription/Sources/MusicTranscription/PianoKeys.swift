import MIDIFile

/// Pair only uniquely attributable key-up events. Pedals remain in the source;
/// neither a damper release nor a channel stop is an individual note-off.
struct PianoKeys {
    typealias Event = MIDIFileDocument.Event
    typealias Issue = MIDIPianoRhythm.Issue

    struct Attack {
        let event: Event
        let key: Int
        let velocity: Int
        var release: Event?
        var confirmed = false
        /// Last possible occupancy of the group when key-ups cannot be paired.
        var unresolvedEnd: UInt64
        var occupancyEnd: UInt64 { release?.tick ?? unresolvedEnd }
    }

    private struct Gate {
        var attacks: [Int] = []
        var releases: [Event] = []
        var maxHeld = 0
        var hasUnorderedStop = false
    }

    var attacks: [Attack] = []
    var issues: [Issue] = []
    var end: UInt64 = 0

    init(timeline: MIDIPianoTimeline, confirmTrackPairs: Bool) throws {
        var routes: [MIDIPianoSelection.Route: Int] = [:]
        var byRoute: [[Event]] = []
        for track in timeline.tracks {
            var hasAttack = false
            for event in track.events {
                try Task.checkCancellation()
                guard case let .channel(c) = event.message,
                      c.kind == .noteOn || c.isNoteRelease || Self.stops(c),
                      let stream = timeline.channels[track.index][event.id.index] else { continue }
                let route = MIDIPianoSelection.Route(stream, format: timeline.source.format)
                if routes[route] == nil {
                    routes[route] = byRoute.count
                    byRoute.append([])
                }
                if let index = routes[route] { byRoute[index].append(event) }
                if c.kind == .noteOn && !c.isNoteRelease { hasAttack = true }
                end = max(end, event.tick)
            }
            if hasAttack, let last = timeline.source.tracks[track.index].last {
                end = max(end, last.tick)
            }
        }
        for route in byRoute.indices {
            try byRoute[route].sort {
                try Task.checkCancellation()
                return $0.tick < $1.tick
            }
            try collect(byRoute[route], route: route, confirm: confirmTrackPairs)
        }
        try attacks.sort {
            try Task.checkCancellation()
            return ($0.event.tick, $0.event.id.track, $0.event.id.index)
                < ($1.event.tick, $1.event.id.track, $1.event.id.index)
        }
    }

    private static func stops(_ c: MIDIFileDocument.ChannelMessage) -> Bool {
        c.kind == .controlChange && (c.data1 == 120 || c.data1 >= 123)
    }

    private mutating func collect(_ events: [Event], route: Int, confirm: Bool) throws {
        var held: [UInt8: Gate] = [:]
        var i = 0
        while i < events.count {
            let first = i
            let tick = events[i].tick
            var tracks: [UInt8: Int] = [:]
            var parallel: Set<UInt8> = []
            var lastStops: [Int: Int] = [:]
            while i < events.count && events[i].tick == tick {
                try Task.checkCancellation()
                let event = events[i]
                if case let .channel(c) = event.message {
                    if Self.stops(c) {
                        lastStops[event.id.track] = event.id.index
                    } else if let t = tracks[c.data1], t != event.id.track {
                        parallel.insert(c.data1)
                    } else {
                        tracks[c.data1] = event.id.track
                    }
                }
                i += 1
            }

            // Only events for this pitch and channel stops can compete. A
            // simultaneous note on a different key cannot reorder a local stop.
            if lastStops.count > 1 {
                parallel.formUnion(tracks.keys)
                parallel.formUnion(held.keys)
            } else if let track = lastStops.keys.first {
                for (pitch, other) in tracks where other != track { parallel.insert(pitch) }
            }
            var simultaneous: [UInt8: [Event]] = [:]
            for event in events[first..<i] {
                try Task.checkCancellation()
                guard case let .channel(c) = event.message else { continue }
                if Self.stops(c) {
                    if lastStops.count == 1 {
                        for pitch in held.keys.sorted() where !parallel.contains(pitch) {
                            if let gate = held.removeValue(forKey: pitch) {
                                try finish(gate, at: tick, stop: event)
                            }
                        }
                    }
                } else if parallel.contains(c.data1) {
                    simultaneous[c.data1, default: []].append(event)
                } else if c.isNoteRelease && held[c.data1] == nil {
                    issues.append(.unmatchedRelease(event.id))
                } else {
                    var gate = held.removeValue(forKey: c.data1) ?? Gate()
                    let change = register(event, c, route: route, gate: &gate)
                    gate.maxHeld += change
                    if gate.maxHeld == 0 {
                        try finish(gate, at: tick, confirm: confirm)
                    } else {
                        held[c.data1] = gate
                    }
                }
            }
            for pitch in parallel.sorted() {
                var gate = held.removeValue(forKey: pitch) ?? Gate()
                try merge(simultaneous[pitch] ?? [], lastStops: lastStops, route: route, gate: &gate)
                if gate.maxHeld == 0 {
                    try finish(gate, at: tick, confirm: confirm)
                } else {
                    held[pitch] = gate
                }
            }
        }
        for pitch in held.keys.sorted() {
            if let gate = held[pitch] { try finish(gate, at: end) }
        }
    }

    private mutating func register(_ event: Event, _ c: MIDIFileDocument.ChannelMessage,
                                   route: Int, gate: inout Gate) -> Int {
        if c.isNoteRelease {
            gate.releases.append(event)
            return -1
        }
        gate.attacks.append(attacks.count)
        attacks.append(Attack(event: event, key: route * 128 + Int(c.data1),
                              velocity: Int(c.data2 ?? 0), unresolvedEnd: end))
        return 1
    }

    private mutating func merge(_ events: [Event], lastStops: [Int: Int], route: Int, gate: inout Gate) throws {
        // All prefixes through each track's last stop can run first. Only
        // the remaining events can survive the last stop in any legal interleaving.
        if !lastStops.isEmpty {
            gate.hasUnorderedStop = true
            gate.maxHeld = 0
        }
        var delta = 0
        var deficit = 0
        var local = 0
        var track: Int?
        // The stable sort by tick keeps each track's events together, in order.
        for event in events {
            try Task.checkCancellation()
            guard case let .channel(c) = event.message else { continue }
            let change = register(event, c, route: route, gate: &gate)
            if let last = lastStops[event.id.track], event.id.index < last { continue }
            if track != event.id.track {
                track = event.id.track
                local = 0
            }
            delta += change
            local += change
            if local < 0 {
                deficit += 1
                local = 0
            }
        }
        // A release cannot consume a future attack. Running each track's most
        // release-heavy prefix first attains the sum of its prefix deficits.
        // This bounds occupancy without choosing a pairing or a track order.
        gate.maxHeld = delta + max(gate.maxHeld, deficit)
    }

    private mutating func finish(_ gate: Gate, at tick: UInt64, stop: Event? = nil,
                                 confirm: Bool = false) throws {
        if gate.attacks.isEmpty {
            for release in gate.releases {
                try Task.checkCancellation()
                issues.append(.unmatchedRelease(release.id))
            }
            return
        }
        let closed = stop == nil && !gate.hasUnorderedStop && gate.maxHeld == 0
        if closed, gate.attacks.count == 1, gate.releases.count == 1,
           let i = gate.attacks.first, let off = gate.releases.first {
            attacks[i].release = off
            return
        }
        if closed, confirm, gate.attacks.count == gate.releases.count {
            var local: [Int: Int] = [:]
            for i in gate.attacks {
                try Task.checkCancellation()
                local[attacks[i].event.id.track] = i
            }
            if local.count == gate.attacks.count {
                var pairs: [(Int, Event)] = []
                for off in gate.releases {
                    try Task.checkCancellation()
                    guard let i = local.removeValue(forKey: off.id.track),
                          attacks[i].event.id.index < off.id.index else { break }
                    pairs.append((i, off))
                }
                if pairs.count == gate.attacks.count {
                    for (i, release) in pairs {
                        attacks[i].release = release
                        attacks[i].confirmed = true
                    }
                    return
                }
            }
        }
        var ids: [Event.ID] = []
        for i in gate.attacks {
            try Task.checkCancellation()
            attacks[i].unresolvedEnd = tick
            ids.append(attacks[i].event.id)
        }
        if gate.releases.isEmpty && !gate.hasUnorderedStop {
            if let stop {
                issues.append(.stopped(attacks: ids, controller: stop.id))
            } else {
                for id in ids {
                    try Task.checkCancellation()
                    issues.append(.missingRelease(id))
                }
            }
        } else {
            issues.append(.ambiguousPairs(attacks: ids, releases: gate.releases.map(\.id)))
        }
    }
}
