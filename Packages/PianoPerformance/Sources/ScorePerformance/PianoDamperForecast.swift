import Foundation

/// An explicitly selected performance interpretation, not a source-score controller.
public enum PianoDamperInterpretation: String, Codable, Sendable {
    case jointFingeringV2 = "joint-fingering-pedal-v2"

    public var planningAlgorithmID: String {
        switch self {
        case .jointFingeringV2: "r1-fingering-damper-v2"
        }
    }
}

/// Conservative harmonic permission, not a performance decision. A permitted window
/// becomes a pedal stroke only if the finger planner selects its linked gesture.
public enum PianoDamperForecast {
    public struct Note: Sendable {
        public let midi: Int
        public let onset: Double
        public let release: Double
        public let quarterSeconds: Double
        public let isDetached: Bool

        public init(midi: Int, onset: Double, release: Double, quarterSeconds: Double, isDetached: Bool = false) {
            self.midi = midi
            self.onset = onset
            self.release = release
            self.quarterSeconds = quarterSeconds
            self.isDetached = isDetached
        }
    }

    private struct Attack {
        let time: Double
        var notes: [Note]
        var hasBass: Bool { notes.contains { $0.midi <= 55 } }
    }

    /// The input clock has already expanded repeats, tempo ramps and written holds.
    /// Phrase boundaries are damped, not extended. Source authority is resolved before this step.
    public static func windows(notes: [Note], phraseBoundaries: [Double]) -> [ClosedRange<Double>] {
        guard notes.count >= 3,
              notes.allSatisfy({ (21...108).contains($0.midi) && $0.onset.isFinite && $0.onset >= 0
                  && $0.release.isFinite && $0.release > $0.onset
                  && $0.quarterSeconds.isFinite && $0.quarterSeconds > 0 }),
              phraseBoundaries.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return [] }
        let ordered = notes.sorted { ($0.onset, $0.midi, $0.release) < ($1.onset, $1.midi, $1.release) }
        var attacks: [Attack] = []
        for note in ordered {
            if let last = attacks.last, note.onset - last.time <= 0.022 {
                attacks[attacks.count - 1].notes.append(note)
            } else {
                attacks.append(Attack(time: note.onset, notes: [note]))
            }
        }
        let boundaries = phraseBoundaries.sorted()
        var boundaryIndex = 0
        var previousReleases = [Double](repeating: -.infinity, count: 109)
        var detachedRelease = -Double.infinity
        var windows: [ClosedRange<Double>] = []
        for (index, attack) in attacks.enumerated() {
            while boundaryIndex < boundaries.count, boundaries[boundaryIndex] <= attack.time {
                boundaryIndex += 1
            }
            let nextBoundary = boundaryIndex < boundaries.count ? boundaries[boundaryIndex] : .infinity
            if attack.hasBass, let interval = forecast(start: index, attacks: attacks,
                                                       previousReleases: previousReleases, detachedRelease: detachedRelease,
                                                       nextBoundary: nextBoundary) {
                windows.append(interval)
            }
            for note in attack.notes {
                previousReleases[note.midi] = max(previousReleases[note.midi], note.release)
                if note.isDetached { detachedRelease = max(detachedRelease, note.release) }
            }
        }
        return windows
    }

    /// Keep one bounded pedal per bass-led figure. An uncertain harmony, repeated pitch,
    /// detached note or exposed rest closes the figure rather than inventing continuity.
    private static func forecast(start: Int, attacks: [Attack], previousReleases: [Double],
                                 detachedRelease: Double, nextBoundary: Double) -> ClosedRange<Double>? {
        let first = attacks[start]
        guard let bass = first.notes.min(by: { $0.midi < $1.midi }), !bass.isDetached else { return nil }
        let beat = min(1.5, max(0.2, bass.quarterSeconds))
        let down = bass.onset + min(0.055, 0.10 * beat)
        let maxGap = min(0.12, 0.21 * beat)
        let clearBeforeNext = min(0.065, 0.11 * beat)
        let shortDecay = min(0.095, 0.14 * beat)
        let horizon = min(first.time + 1.7 * beat, nextBoundary - clearBeforeNext)
        // 踩下会接管当时仍按住的每一根弦，不能只检查这组和弦新弹的音。
        guard bass.release > down + 0.010, horizon > down, detachedRelease < down - 0.001 else { return nil }

        var pitches = Set<Int>()
        var pcs = Set<Int>()
        var firstCatchableRelease = Double.infinity
        var latestEnd = first.time
        var latestStart = first.time
        var stop = horizon
        for index in start..<attacks.count {
            let group = attacks[index]
            let captured = group.notes.filter { $0.release > down + 0.001 }
            let repeatedKey = captured.contains { pitches.contains($0.midi) }
            let nextPitchClasses = pcs.union(captured.map { $0.midi % 12 })
            if (index != start && group.hasBass) || group.time >= horizon
                || (index != start && group.time - latestEnd > maxGap)
                || repeatedKey || group.notes.contains(where: \.isDetached)
                || nextPitchClasses.count > 3
                || (nextPitchClasses.count == 3 && !isTriad(nextPitchClasses)) {
                stop = min(stop, group.time - clearBeforeNext)
                break
            }
            pcs = nextPitchClasses
            // A note already damped when the pedal falls cannot fill out the harmony.
            for note in captured {
                pitches.insert(note.midi)
                firstCatchableRelease = min(firstCatchableRelease, note.release)
                latestEnd = max(latestEnd, note.release)
                latestStart = max(latestStart, note.onset)
            }
        }

        // Do not sustain a block chord or one already fully overlapping. The
        // resonance must actually bridge an otherwise audible gap in the figure.
        let up = min(stop, latestEnd + shortDecay)
        guard pcs.count == 3, let high = pitches.max(), high - bass.midi >= 12,
              latestStart >= first.time + min(0.095, 0.16 * beat),
              firstCatchableRelease + 0.025 < latestStart, latestStart < up,
              up - down >= min(0.18, 0.34 * beat),
              !previousReleases.indices.contains(where: {
                  previousReleases[$0] >= down - 0.001 && (!pcs.contains($0 % 12) || pitches.contains($0))
              })
        else { return nil }
        return down...up
    }

    /// When the observed pitch classes do not spell a complete major or minor
    /// triad, v1 abstains. This is not a general-purpose harmony analyser.
    private static func isTriad(_ pitchClasses: Set<Int>) -> Bool {
        pitchClasses.contains { root in
            pitchClasses.contains((root + 7) % 12)
                && (pitchClasses.contains((root + 3) % 12) || pitchClasses.contains((root + 4) % 12))
        }
    }
}
