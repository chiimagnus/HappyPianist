import MIDIFile
import MusicCore

/// Original channel events of a selected piano on the file's common tick axis.
/// Arrays preserve per-track order. Tracks at the same tick have no implicit priority.
public struct MIDIPianoTimeline: Sendable {
    public struct Track: Sendable {
        public let index: Int
        public let events: [MIDIFileDocument.Event]
    }

    public struct Change: Sendable {
        public enum Value: Equatable, Sendable {
            case tempo(microsecondsPerQuarter: UInt32)
            case meter(ScoreMeter, clocksPerClick: UInt8, thirtySecondsPerQuarter: UInt8)
            case key(ScoreKeySignature)
        }

        public let tick: UInt64
        public let value: Value
        public fileprivate(set) var sources: [MIDIFileDocument.Event.ID]
    }

    public let source: MIDIFileDocument
    public let tracks: [Track]
    // Share inspection routing by source ordinal. Port and device can change mid-track.
    let channels: [[MIDIPianoSelection.Stream.ID?]]
    let trackNames: [MIDIPianoSelection.Stream.ID: Set<String>]
    /// Only explicit source declarations. No meter, key or tempo is inferred.
    public let changes: [Change]

    /// PPQN playback uses 120 BPM until the first explicit tempo. SMPTE has its own clock.
    public var usesInitialDefaultTempo: Bool {
        guard case .ticksPerQuarter = source.division else { return false }
        return !changes.prefix(while: { $0.tick == 0 }).contains {
            if case .tempo = $0.value { true } else { false }
        }
    }

    private struct Key: Hashable {
        enum Kind: Int { case tempo, meter, key }
        let tick: UInt64
        let kind: Kind
    }

    private struct Declaration {
        let index: Int
        let source: MIDIFileDocument.Event.ID
    }

    init(source: MIDIFileDocument, tracks: [Track], channels: [[MIDIPianoSelection.Stream.ID?]],
         metadataTracks: Set<Int>, selectedChannels: [Int: Set<UInt8>],
         trackNames: [MIDIPianoSelection.Stream.ID: Set<String>]) throws {
        self.trackNames = trackNames
        self.channels = channels
        self.source = source
        self.tracks = tracks
        let channels = Set(selectedChannels.values.joined())
        var result: [Change] = []
        var effective: [Key: Declaration] = [:]
        var updates: [Key: [UInt8: Declaration]] = [:]
        for index in source.tracks.indices {
            let included = metadataTracks.contains(index)
            if !included && source.format != .simultaneousTracks { continue }
            let applicableChannels = selectedChannels[index] ?? channels
            var prefix: UInt8?
            var latest: [Key: Declaration] = [:]
            var channelsByKey: [Key: [UInt8: Declaration]] = [:]
            for event in source.tracks[index] {
                try Task.checkCancellation()
                let type: Key.Kind
                let value: Change.Value
                let applies = prefix.map { applicableChannels.contains($0) } ?? true
                switch event.message {
                case let .meta(type: 0x20, data: bytes):
                    prefix = bytes.first // validated by inspect
                    continue
                case .channel:
                    prefix = nil
                    continue
                case let .tempo(microseconds):
                    // All format-1 tracks share one clock, including unselected tracks.
                    guard microseconds > 0 else { throw MIDIPianoSelection.Problem.invalidMetadata(event.id) }
                    type = .tempo
                    value = .tempo(microsecondsPerQuarter: microseconds)
                case let .timeSignature(n, d, c, b) where applies && (included || index == 0):
                    guard n > 0, d < Int.bitWidth - 1, b > 0 else {
                        throw MIDIPianoSelection.Problem.invalidMetadata(event.id)
                    }
                    type = .meter
                    value = .meter(ScoreMeter(beats: Int(n), beatType: 1 << Int(d)),
                                   clocksPerClick: c, thirtySecondsPerQuarter: b)
                case let .keySignature(fifths, minor) where applies && included:
                    type = .key
                    value = .key(ScoreKeySignature(fifths: Int(fifths), modeToken: minor ? "minor" : "major"))
                default: continue
                }
                let key = Key(tick: event.tick, kind: type)
                // The declaration is stored once, even when every selected channel sees it.
                let position: Int
                if let last = latest[key]?.index, last == result.count - 1, result[last].value == value {
                    result[last].sources.append(event.id)
                    position = last
                } else {
                    position = result.count
                    result.append(Change(tick: event.tick, value: value, sources: [event.id]))
                }
                let declaration = Declaration(index: position, source: event.id)
                latest[key] = declaration
                if type == .tempo || channels.count == 1 { continue }
                if let prefix {
                    channelsByKey[key, default: [:]][prefix] = declaration
                } else {
                    for channel in applicableChannels {
                        channelsByKey[key, default: [:]][channel] = declaration
                    }
                }
            }
            // Compare only each channel's last visible declaration. Earlier
            // revisions stay in source order, even if two channels finish alike.
            let finals = try latest.sorted {
                try Task.checkCancellation()
                return $0.value.index < $1.value.index
            }
            for (key, last) in finals {
                try Task.checkCancellation()
                let i = last.index
                if let local = channelsByKey[key] {
                    if let conflict = local.values.filter({ result[$0.index].value != result[i].value })
                        .min(by: { $0.source.index < $1.source.index }) {
                        throw MIDIPianoSelection.Problem.conflictingMetadata(conflict.source, last.source)
                    }
                    updates[key, default: [:]].merge(local) { _, newer in newer }
                }
                if let prior = effective[key] {
                    guard result[prior.index].value == result[i].value else {
                        throw MIDIPianoSelection.Problem.conflictingMetadata(prior.source, last.source)
                    }
                    // Place a shared final value after all of its local revisions.
                    result[prior.index].sources.append(contentsOf: result[i].sources)
                    result.swapAt(prior.index, i)
                    result[prior.index].sources.removeAll()
                }
                effective[key] = last
            }
        }
        // A prefix updates only that channel. Apply all parallel declarations
        // together before comparing with channels still using an earlier value.
        var active: [Key.Kind: [UInt8: Declaration]] = [:]
        for (key, declarations) in try updates.sorted(by: {
            try Task.checkCancellation()
            return ($0.key.tick, $0.key.kind.rawValue) < ($1.key.tick, $1.key.kind.rawValue)
        }) {
            try Task.checkCancellation()
            active[key.kind, default: [:]].merge(declarations) { _, newer in newer }
            guard let current = effective[key], let channels = active[key.kind] else { continue }
            for channel in channels.keys.sorted() {
                if let prior = channels[channel], result[prior.index].value != result[current.index].value {
                    throw MIDIPianoSelection.Problem.conflictingMetadata(prior.source, current.source)
                }
            }
        }
        result.removeAll { $0.sources.isEmpty }
        try result.sort {
            try Task.checkCancellation()
            return $0.tick < $1.tick
        }
        changes = result
    }
}
