import Foundation
import MIDIFile

/// One inspection of one file. Stream IDs address this source only.
public struct MIDIPianoSelection: Sendable {
    public struct Stream: Identifiable, Sendable {
        public struct ID: Hashable, Sendable {
            public let track: Int
            public let channel: UInt8
            public let port: UInt8?
            public let device: Data?
        }

        public let id: ID
        public let trackNames: Set<String>
        public let instrumentNames: Set<String>
        public let programs: Set<UInt8>
        /// A user can confirm an unidentified stream but cannot override a changing instrument.
        public let exclusion: Problem?
        fileprivate let patch: Patch
    }

    public enum Problem: Error, Equatable, Sendable {
        case noNotes
        case chooseSequence
        case chooseInstrument
        case confirmInstrument
        case invalidSelection
        case instrumentChanged
        case routingChanged
        /// Selecting only some possible owners would lose or misattribute this release.
        case ambiguousRelease(MIDIFileDocument.Event.ID)
        case invalidMetadata(MIDIFileDocument.Event.ID)
        case conflictingMetadata(MIDIFileDocument.Event.ID, MIDIFileDocument.Event.ID)
    }

    public let source: MIDIFileDocument
    public let streams: [Stream]
    /// An empty suggestion requires an explicit selection, or there are no playable candidates.
    public let suggested: Set<Stream.ID>
    public let selectionIssue: Problem?

    private let channels: [[Stream.ID?]]
    private let sharedReleases: [MIDIFileDocument.Event.ID: Set<Stream.ID>]

    struct Route: Hashable {
        let sequence: Int
        let port: UInt8?
        let device: Data?
        let channel: UInt8

        init(_ id: Stream.ID, format: MIDIFileDocument.Format) {
            sequence = format == .independentSequences ? id.track : 0
            port = id.port
            device = id.device
            channel = id.channel
        }
    }

    // An absent declaration can inherit a prior value. A disagreement between
    // simultaneous writers can only be resolved by another write to that field.
    fileprivate enum Setting: Equatable, Sendable {
        case absent, value(UInt8), ambiguous

        var number: UInt8? {
            if case let .value(n) = self { return n }
            return nil
        }

        func replacing(_ prior: Self) -> Self { self == .absent ? prior : self }

        func allowing(_ alternative: Self) -> Self {
            alternative == .absent || self == alternative ? self : .ambiguous
        }

        func combined(with other: Self) -> Self {
            self == .absent ? other : allowing(other)
        }

        mutating func include(_ other: Self) throws {
            guard let n = other.number else { return }
            if let number, number != n { throw Problem.instrumentChanged }
            self = other
        }
    }

    fileprivate struct Patch: Equatable, Sendable {
        var program = Setting.absent
        var msb = Setting.absent
        var lsb = Setting.absent

        var supportsPiano: Bool {
            program != .ambiguous && (program.number ?? 0) <= 5
                && (msb == .absent || msb == .value(0)) && (lsb == .absent || lsb == .value(0))
        }

        mutating func include(_ other: Patch) throws {
            try program.include(other.program)
            try msb.include(other.msb)
            try lsb.include(other.lsb)
        }

        func combined(with other: Patch) -> Patch {
            Patch(program: program.combined(with: other.program),
                  msb: msb.combined(with: other.msb), lsb: lsb.combined(with: other.lsb))
        }

        func usingBank(_ bank: Patch) -> Patch {
            Patch(program: program, msb: msb.replacing(bank.msb), lsb: lsb.replacing(bank.lsb))
        }

        mutating func allowBank(_ other: Patch) {
            msb = msb.allowing(other.msb)
            lsb = lsb.allowing(other.lsb)
        }
    }

    private struct Setup {
        var active = Patch()
        var bank = Patch()
        var programTrack: Int?

        func applying(_ changes: Changes) -> Setup {
            var next = self
            if changes.activated.program != .absent {
                next.active = changes.activated.usingBank(bank)
                next.programTrack = changes.programTrack
                // Only writes on a different track can precede the last PC
                // after their own track's final PC.
                next.active.allowBank(changes.concurrentBank)
            }
            next.bank = changes.selected.usingBank(bank)
            return next
        }
    }

    // A track contributes its last writes to the end of the tick. An attack
    // on another track may instead hear any prefix of those same writes.
    private struct Changes {
        var selected = Patch()
        var activated = Patch()
        var trailing = Patch()
        var concurrentBank = Patch()
        var programTrack: Int?
        var possible = Patch()
        // Consensus across PCs, including intermediate values a parallel note could hear.
        var heard: Patch?

        mutating func record(_ patch: Patch) {
            guard var prior = heard else {
                heard = patch
                return
            }
            if prior.program != patch.program { prior.program = .ambiguous }
            if prior.msb != patch.msb { prior.msb = .ambiguous }
            if prior.lsb != patch.lsb { prior.lsb = .ambiguous }
            heard = prior
        }

        mutating func apply(_ c: MIDIFileDocument.ChannelMessage, track: Int, bank: Patch) {
            if c.kind == .programChange {
                activated = selected
                activated.program = .value(c.data1)
                programTrack = track
                trailing = Patch()
                record(activated.usingBank(bank))
            } else if let value = c.data2 {
                let write = c.data1 == 0 ? Patch(msb: .value(value)) : Patch(lsb: .value(value))
                selected = write.usingBank(selected)
                trailing = trailing.combined(with: write)
                possible = possible.combined(with: write)
            }
        }

        mutating func merge(_ other: Changes) {
            if other.activated.program != .absent {
                if let patch = other.heard { record(patch) }
                concurrentBank = concurrentBank.combined(with: trailing)
                programTrack = activated.program == .absent ? other.programTrack : nil
            }
            if activated.program != .absent {
                concurrentBank = concurrentBank.combined(with: other.trailing)
            }
            concurrentBank = concurrentBank.combined(with: other.concurrentBank)
            trailing = trailing.combined(with: other.trailing)
            activated = activated.combined(with: other.activated)
            selected = selected.combined(with: other.selected)
            possible = possible.combined(with: other.possible)
        }

        func atAttack(from current: Setup, alongside others: Changes) -> Setup {
            var result = current.applying(self)
            if let heard = others.heard {
                // If the local prefix contains no PC, a foreign PC could also
                // have activated the previous pending bank.
                if activated.program == .absent {
                    if result.active.msb != heard.msb { result.active.msb = .ambiguous }
                    if result.active.lsb != heard.lsb { result.active.lsb = .ambiguous }
                    if others.programTrack == nil { result.active.allowBank(others.possible) }
                }
                result.active.program = result.active.program.allowing(heard.program)
                result.active.allowBank(trailing)
                result.programTrack = nil
            }
            if activated.program != .absent { result.active.allowBank(others.possible) }
            return result
        }
    }

    private struct Evidence {
        var known = Patch()
        var programs: Set<UInt8> = []
        var programTracks: Set<Int> = []
        var changed = false
        var representative: Patch?
        var needsConfirmation = false

        mutating func attack(_ setup: Setup, hint: Bool = false) {
            let patch = setup.active
            if !patch.supportsPiano || (patch.program == .absent && setup.bank != Patch()) {
                needsConfirmation = true
            }
            if let representative, representative != patch { needsConfirmation = true }
            representative = patch
            // A compatible tick-zero setup can corroborate a label without
            // claiming that it preceded a simultaneous note on another track.
            guard !hint else { return }
            if let track = setup.programTrack { programTracks.insert(track) }
            if let program = patch.program.number { programs.insert(program) }
            do { try known.include(patch) } catch { changed = true }
        }
    }

    private struct Key: Hashable {
        let track: Int
        let channel: UInt8
        let pitch: UInt8
    }

    private struct Held {
        var count = 0
        var owners: Set<Stream.ID> = []
        var tick: UInt64
    }

    private struct KeyEvent {
        let id: MIDIFileDocument.Event.ID
        let stream: Stream.ID
        let release: Bool
        let lastStop: Int?
    }

    private struct Inspection {
        var channels: [[Stream.ID?]] = []
        var sharedReleases: [MIDIFileDocument.Event.ID: Set<Stream.ID>] = [:]
        var evidence: [Stream.ID: Evidence] = [:]
        var open: [Key: [(Stream.ID, UInt64)]] = [:]
        var extraReleases: [Key: [(Stream.ID, UInt64)]] = [:]

        mutating func release(_ event: KeyEvent, pitch: UInt8, tick: UInt64, owners: Set<Stream.ID>) {
            if owners.count > 1 {
                sharedReleases[event.id] = owners
            } else if let owner = owners.first {
                channels[event.id.track][event.id.index] = owner
            } else {
                let key = Key(track: event.id.track, channel: event.stream.channel, pitch: pitch)
                extraReleases[key, default: []].append((event.stream, tick))
            }
        }

        mutating func resolveKey(_ events: [KeyEvent], pitch: UInt8, tick: UInt64,
                                 previous: Held?, stops: [Int: Int]) throws -> Held? {
            var held = previous ?? Held(tick: tick)
            // A single track's note and stop messages are ordered even at one tick.
            if let first = events.first, events.last?.id.track == first.id.track,
               stops.keys.allSatisfy({ $0 == first.id.track }) {
                var stop: Int?
                for event in events {
                    try Task.checkCancellation()
                    if stop != event.lastStop {
                        held = Held(tick: tick)
                        stop = event.lastStop
                    }
                    if event.release {
                        release(event, pitch: pitch, tick: tick, owners: held.owners)
                        if held.count > 0 { held.count -= 1 }
                        if held.count == 0 { held = Held(tick: tick) }
                    } else {
                        held.count += 1
                        held.owners.insert(event.stream)
                    }
                }
                if stop != stops[first.id.track] { return nil }
                return held.count > 0 ? held : nil
            }

            // Every parallel track can run before this one. Within a track,
            // only earlier attacks since its most recent stop can own a release.
            var attacks: Set<Stream.ID> = []
            for event in events where !event.release {
                try Task.checkCancellation()
                held.count += 1
                attacks.insert(event.stream)
            }
            held.owners.formUnion(attacks)
            var latestAttack: [Stream.ID: Int] = [:]
            var remaining: [Stream.ID: Int] = [:]
            for event in events {
                try Task.checkCancellation()
                let id = event.stream
                if event.release {
                    var owners = event.lastStop == nil ? held.owners : attacks
                    let prior = event.lastStop == nil && previous?.owners.contains(id) == true
                    if !prior && (latestAttack[id] ?? -1) <= (event.lastStop ?? -1) {
                        owners.remove(id)
                    }
                    release(event, pitch: pitch, tick: tick, owners: owners)
                    if !owners.isEmpty { held.count -= 1 }
                } else {
                    latestAttack[id] = event.id.index
                }
                guard event.lastStop == stops[id.track] else { continue }
                if !event.release {
                    remaining[id, default: 0] += 1
                } else if let count = remaining[id], count > 0 {
                    remaining[id] = count - 1
                }
            }
            // Every track's leading releases can precede the others' attacks.
            // Preserve that possible suffix even if the net count is zero.
            if !stops.isEmpty { held = Held(owners: Set(remaining.keys), tick: tick) }
            held.count = max(held.count, remaining.values.reduce(0, +))
            return held.count > 0 ? held : nil
        }

        // One chronological pass per physical route. Track numbers break no
        // ties: setup on another track at this tick may precede or follow a note.
        mutating func resolve(_ events: inout [MIDIFileDocument.Event]) throws {
            try events.sort {
                try Task.checkCancellation()
                return $0.tick < $1.tick
            }
            var current = Setup()
            var held: [UInt8: Held] = [:]
            var i = 0
            while i < events.count {
                let tick = events[i].tick
                let start = i
                var updates: [Int: Changes] = [:]
                var notes: [UInt8: [KeyEvent]] = [:]
                var stops: [Int: Int] = [:]
                while i < events.count, events[i].tick == tick {
                    try Task.checkCancellation()
                    let event = events[i]
                    i += 1
                    guard case let .channel(c) = event.message,
                          let id = channels[event.id.track][event.id.index] else { continue }
                    if c.kind == .noteOn || c.kind == .noteOff {
                        let key = KeyEvent(id: event.id, stream: id, release: c.isNoteRelease, lastStop: stops[id.track])
                        notes[c.data1, default: []].append(key)
                    } else if c.kind == .controlChange, c.data1 >= 120 {
                        stops[id.track] = event.id.index
                    } else {
                        updates[id.track, default: Changes()].apply(c, track: id.track, bank: current.bank)
                    }
                }
                if !stops.isEmpty {
                    // Channel-mode stops do not manufacture physical key-ups.
                    held = held.filter { notes[$0.key] != nil }
                }
                for (pitch, actions) in notes {
                    held[pitch] = try resolveKey(actions, pitch: pitch, tick: tick,
                                                 previous: held[pitch], stops: stops)
                }

                // Prefix and suffix reductions give each writer the other
                // tracks' possible changes without rescanning them per attack.
                let writers = Array(updates)
                var all = Changes()
                var others: [Int: Changes] = [:]
                for (track, changes) in writers {
                    try Task.checkCancellation()
                    others[track] = all
                    all.merge(changes)
                }
                var tail = Changes()
                for (track, changes) in writers.reversed() {
                    try Task.checkCancellation()
                    others[track]?.merge(tail)
                    tail.merge(changes)
                }
                let next = current.applying(all)
                var local = Changes()
                var track: Int?
                for event in events[start..<i] {
                    try Task.checkCancellation()
                    guard case let .channel(c) = event.message,
                          let id = channels[event.id.track][event.id.index] else { continue }
                    if track != id.track {
                        local = Changes()
                        track = id.track
                    }
                    if c.kind == .programChange || (c.kind == .controlChange && c.data1 < 120) {
                        local.apply(c, track: id.track, bank: current.bank)
                    } else if c.kind == .noteOn && !c.isNoteRelease {
                        let parallel = others[id.track] ?? all
                        if parallel.heard == nil && parallel.possible == Patch() {
                            evidence[id, default: Evidence()].attack(current.applying(local))
                        } else if tick == 0, writers.count == 1, all.heard == next.active,
                                  next.active.supportsPiano {
                            evidence[id, default: Evidence()].attack(next, hint: true)
                        } else {
                            let setup = local.atAttack(from: current, alongside: parallel)
                            if parallel.heard != nil || setup.active.program == .absent {
                                evidence[id, default: Evidence()].needsConfirmation = true
                            }
                            evidence[id, default: Evidence()].attack(setup)
                        }
                    }
                }
                current = next
            }
            for (pitch, gate) in held {
                if gate.owners.count == 1, let owner = gate.owners.first {
                    let key = Key(track: owner.track, channel: owner.channel, pitch: pitch)
                    open[key, default: []].append((owner, gate.tick))
                }
            }
        }

        func misrouted() throws -> Set<Stream.ID> {
            var result: Set<Stream.ID> = []
            for (key, releases) in extraReleases {
                try Task.checkCancellation()
                guard let owners = open[key] else { continue }
                let starts = owners.sorted { $0.1 < $1.1 }
                var last: [Stream.ID: UInt64] = [:]
                for (id, tick) in releases {
                    try Task.checkCancellation()
                    last[id] = max(tick, last[id] ?? 0)
                    if let first = starts.first(where: { $0.0 != id }), first.1 <= tick { result.insert(id) }
                }
                let ends = last.sorted { $0.value > $1.value }
                for (owner, start) in owners {
                    if let end = ends.first(where: { $0.key != owner }), end.value >= start { result.insert(owner) }
                }
            }
            return result
        }
    }

    private struct Labels {
        var track: Set<String> = []
        var instrument: Set<String> = []

        var identifiesPiano: Bool {
            let names = instrument.isEmpty ? track : instrument
            return !names.isEmpty && names.allSatisfy {
                ["piano", "grand piano", "acoustic grand piano", "acoustic piano"].contains($0)
            }
        }

        mutating func add(_ data: Data, isInstrument: Bool) {
            guard let name = String(data: data, encoding: .utf8) else { return }
            let value = name.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).lowercased()
            guard !value.isEmpty else { return }
            if isInstrument { instrument.insert(value) } else { track.insert(value) }
        }
    }

    public static func inspect(_ source: MIDIFileDocument) throws -> Self {
        try Task.checkCancellation()
        var inspection = Inspection()
        var eventsByRoute: [Route: [MIDIFileDocument.Event]] = [:]
        var sounding: [Stream.ID] = []
        var seen: Set<Stream.ID> = []
        var labels: [[UInt8?: Labels]] = []

        for (track, events) in source.tracks.enumerated() {
            var port: UInt8?
            var device: Data?
            var prefix: UInt8?
            var names: [UInt8?: Labels] = [:]
            var byEvent: [Stream.ID?] = []
            // Some exporters put initial program/CC immediately before a tick-zero
            // port 0 declaration. Associate only this setup with the explicit first port.
            for event in events {
                try Task.checkCancellation()
                guard event.tick == 0 else { break }
                if case let .meta(type: 0x21, data: data) = event.message {
                    if data.first == 0 { port = 0 }
                    break
                }
                if case let .channel(message) = event.message, message.kind == .noteOn { break }
            }
            for event in events {
                try Task.checkCancellation()
                var id: Stream.ID?
                switch event.message {
                case let .trackName(bytes): names[prefix, default: Labels()].add(bytes, isInstrument: false)
                case let .instrumentName(bytes): names[prefix, default: Labels()].add(bytes, isInstrument: true)
                case let .meta(type: 0x20, data: bytes):
                    guard let next = bytes.first, next < 16 else { throw Problem.invalidMetadata(event.id) }
                    prefix = next
                case let .meta(type: 0x21, data: bytes):
                    guard let next = bytes.first, next < 128 else { throw Problem.invalidMetadata(event.id) }
                    port = next
                case let .meta(type: 0x09, data: bytes): device = bytes
                case let .channel(message):
                    prefix = nil
                    let stream = Stream.ID(track: track, channel: message.channel, port: port, device: device)
                    id = stream
                    switch message.kind {
                    case .noteOn, .noteOff, .programChange: break
                    case .controlChange where [0, 32, 120, 123, 124, 125, 126, 127].contains(message.data1): break
                    default:
                        byEvent.append(id)
                        continue
                    }
                    if message.kind == .noteOn && !message.isNoteRelease && seen.insert(stream).inserted {
                        sounding.append(stream)
                    }
                    eventsByRoute[Route(stream, format: source.format), default: []].append(event)
                default: break
                }
                byEvent.append(id)
            }
            labels.append(names)
            inspection.channels.append(byEvent)
        }

        for route in Array(eventsByRoute.keys) {
            try Task.checkCancellation()
            if var events = eventsByRoute.removeValue(forKey: route) { try inspection.resolve(&events) }
        }
        let unresolved = try inspection.misrouted()
        var candidates: [Stream] = []
        var routes: [Route: [Stream.ID]] = [:]
        var uncertain: Set<Route> = []
        var programTracks: [Route: Set<Int>] = [:]
        var representative: [Route: Patch] = [:]
        for id in sounding {
            try Task.checkCancellation()
            let evidence = inspection.evidence[id] ?? Evidence()
            let route = Route(id, format: source.format)
            let common = labels[id.track][nil] ?? Labels()
            var names = labels[id.track][id.channel] ?? Labels()
            if names.track.isEmpty { names.track = common.track }
            if names.instrument.isEmpty { names.instrument = common.instrument }
            let exclusion: Problem? = unresolved.contains(id) ? .routingChanged
                : (evidence.changed ? .instrumentChanged : nil)
            candidates.append(Stream(id: id, trackNames: names.track, instrumentNames: names.instrument,
                                     programs: evidence.programs, exclusion: exclusion, patch: evidence.known))
            guard exclusion == nil else { continue }
            routes[route, default: []].append(id)
            programTracks[route, default: []].formUnion(evidence.programTracks)
            if route.channel == 9 || evidence.needsConfirmation || !names.identifiesPiano { uncertain.insert(route) }
            if let previous = representative[route], previous != evidence.representative { uncertain.insert(route) }
            representative[route] = evidence.representative
        }
        let pianos = try routes.filter { route, streams in
            try Task.checkCancellation()
            return !uncertain.contains(route) && (streams.count == 1 || programTracks[route]?.count == 1)
        }
        var suggested: Set<Stream.ID> = []
        let issue: Problem?
        if source.format == .independentSequences, source.tracks.count > 1 {
            issue = .chooseSequence
        } else if routes.isEmpty {
            issue = candidates.first?.exclusion ?? .noNotes
        } else if pianos.count == 1, let piano = pianos.values.first {
            suggested = Set(piano)
            issue = nil
        } else {
            issue = routes.count > 1 ? .chooseInstrument : .confirmInstrument
        }
        return Self(source: source, streams: candidates, suggested: suggested,
                    selectionIssue: issue, channels: inspection.channels,
                    sharedReleases: inspection.sharedReleases)
    }

    /// Confirm one logical piano. Different channels or tracks may be selected explicitly.
    public func select(_ requested: Set<Stream.ID>? = nil) throws -> MIDIPianoTimeline {
        try Task.checkCancellation()
        if requested == nil, let selectionIssue { throw selectionIssue }
        let ids = requested ?? suggested
        var selectedChannels: [Int: Set<UInt8>] = [:]
        var routes: [Route: Patch] = [:]
        var sounding: Set<Stream.ID> = []
        var soundingTracks: Set<Int> = []
        var trackNames: [Stream.ID: Set<String>] = [:]
        for stream in streams {
            try Task.checkCancellation()
            let id = stream.id
            sounding.insert(id)
            soundingTracks.insert(id.track)
            guard ids.contains(id) else { continue }
            if let issue = stream.exclusion { throw issue }
            if !stream.trackNames.isEmpty { trackNames[id] = stream.trackNames }
            selectedChannels[id.track, default: []].insert(id.channel)
            try routes[Route(id, format: source.format), default: Patch()].include(stream.patch)
        }
        guard !ids.isEmpty, ids.isSubset(of: sounding) else { throw Problem.invalidSelection }
        guard source.format != .independentSequences || selectedChannels.count == 1 else { throw Problem.chooseSequence }

        var tracks: [MIDIPianoTimeline.Track] = []
        var ambiguous: MIDIFileDocument.Event?
        var metadataTracks = Set(selectedChannels.keys)
        for (track, events) in source.tracks.enumerated() {
            if source.format == .independentSequences, selectedChannels[track] == nil { continue }
            var selected: [MIDIFileDocument.Event] = []
            var hasChannel = false
            for event in events {
                try Task.checkCancellation()
                guard let id = channels[track][event.id.index], case let .channel(message) = event.message else { continue }
                hasChannel = true
                guard routes[Route(id, format: source.format)] != nil else { continue }
                // These messages control the physical channel even on a track
                // whose attacks the caller did not select.
                switch message.kind {
                case .controlChange, .programChange, .channelPressure, .pitchBend: selected.append(event)
                case .noteOn, .noteOff, .polyphonicPressure:
                    if let owners = sharedReleases[event.id] {
                        if ids.isDisjoint(with: owners) { continue }
                        if owners.isSubset(of: ids) {
                            selected.append(event)
                        } else if ambiguous.map({ event.tick < $0.tick }) ?? true {
                            ambiguous = event
                        }
                    } else if ids.contains(id) || !sounding.contains(id) {
                        selected.append(event)
                    }
                }
            }
            if !selected.isEmpty {
                tracks.append(.init(index: track, events: selected))
                if !soundingTracks.contains(track) { metadataTracks.insert(track) }
            }
            if source.format == .simultaneousTracks && !hasChannel { metadataTracks.insert(track) }
        }
        if let ambiguous { throw Problem.ambiguousRelease(ambiguous.id) }
        return try MIDIPianoTimeline(source: source, tracks: tracks, channels: channels, metadataTracks: metadataTracks,
                                     selectedChannels: selectedChannels, trackNames: trackNames)
    }
}
