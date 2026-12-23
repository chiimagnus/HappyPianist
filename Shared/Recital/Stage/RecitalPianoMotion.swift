import MusicCore

struct RecitalKeyMotion: Sendable {
    struct Stroke: Sendable {
        let midi: Int
        let start: Double
        let strike: Double
        let leftHand: Bool
        let release: Double
        let end: Double
    }

    let strokes: [Stroke]

    init(notes: [RecitalPerformance.Note]) throws {
        strokes = try notes.map { note in
            let start = note.attackStart, end = note.releaseEnd, release = note.release
            let validStroke = note.finger == nil
                ? (start == note.time && end == release && release > note.time)
                : (start < note.time && release >= note.time && end > release)
            guard (21...108).contains(note.midi), [start, note.time, release, end].allSatisfy(\.isFinite),
                  start >= 0, validStroke else {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
            return Stroke(midi: note.midi, start: start, strike: note.time,
                          leftHand: note.hand == .left, release: release, end: end)
        }
        for perKey in Dictionary(grouping: strokes.filter { $0.start < $0.strike }, by: \.midi).values {
            let ordered = perKey.sorted { $0.strike < $1.strike }
            for pair in zip(ordered, ordered.dropFirst()) where pair.0.end > pair.1.start + 0.0000001 {
                throw RecitalArchiveError.inconsistentSpatialAssets
            }
        }
    }

    func keyDepths(at seconds: Double, pressedKey: (Stroke) -> Void = { _ in }) -> [Float] {
        var depths = [Float](repeating: 0, count: 88)
        guard seconds.isFinite else { return depths }
        for stroke in strokes where stroke.start <= seconds && seconds <= stroke.end {
            let depth: Double
            if seconds < stroke.strike {
                depth = Self.easedTravel((seconds - stroke.start) / (stroke.strike - stroke.start))
            } else if seconds < stroke.release {
                depth = 1
                pressedKey(stroke)
            } else if stroke.release == stroke.end {
                depth = 0
            } else {
                depth = 1 - Self.easedTravel((seconds - stroke.release) / (stroke.end - stroke.release))
            }
            depths[stroke.midi - 21] = max(depths[stroke.midi - 21], Float(depth))
        }
        return depths
    }

    static func easedTravel(_ value: Double) -> Double {
        let phase = min(1, max(0, value))
        return phase * phase * phase * (phase * (phase * 6 - 15) + 10)
    }
}

struct RecitalSustainMotion: Sendable {
    let events: [RecitalPerformance.Pedal]

    func depth(at seconds: Double) -> Float {
        guard seconds.isFinite else { return 0 }
        var before = 0.0
        for (index, event) in events.enumerated() {
            let start = max(event.time - 0.04, index > 0 ? (events[index - 1].time + event.time) / 2 : -.infinity)
            let end = min(event.time + 0.03, index + 1 < events.count ? (event.time + events[index + 1].time) / 2 : .infinity)
            if seconds < start { return Float(before) }
            if seconds < end {
                let phase = min(1, max(0, (seconds - start) / (end - start)))
                return Float(before + (event.value - before) * phase * phase * (3 - 2 * phase))
            }
            before = event.value
        }
        return Float(before)
    }
}

struct RecitalPianoMotion: Sendable {
    let keys: RecitalKeyMotion
    let sustain: RecitalSustainMotion

    init(performance: RecitalPerformance) throws {
        keys = try .init(notes: performance.notes)
        sustain = .init(events: performance.pedals)
    }

    func keyDepths(at seconds: Double, pressedKey: (RecitalKeyMotion.Stroke) -> Void = { _ in }) -> [Float] {
        keys.keyDepths(at: seconds, pressedKey: pressedKey)
    }

    func pedalDepth(at seconds: Double) -> Float { sustain.depth(at: seconds) }
}
