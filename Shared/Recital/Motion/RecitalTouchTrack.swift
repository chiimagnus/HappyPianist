#if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
import Foundation
import RecitalAssets
import simd

/// Discrete offline measurements of a specific motion. A sampled empty frame means
/// no pad within the measurement tolerance; a missing frame says nothing.
struct RecitalTouchTrack: Codable, Sendable {
    enum Evidence: String, Codable, Sendable {
        case contact, penetration, uncertain
    }

    struct Point: Codable, Sendable {
        let midi: Int
        let hand: RecitalSkinSurface.Hand
        let finger: Int
        /// Unscaled key-local metres; the key supplies its current rotation.
        let position: SIMD3<Float>
        let evidence: Evidence
    }

    struct Frame: Codable, Sendable {
        let time: Double
        let points: [Point]

        /// Key sets, not finger counts. A questionable measurement is not an absent touch.
        func comparison(planned: Set<Int>) -> Comparison {
            let contacts = Set(points.filter { $0.evidence == .contact }.map(\.midi))
            return Comparison(
                matching: contacts.intersection(planned), extra: contacts.subtracting(planned),
                penetrating: Set(points.filter { $0.evidence == .penetration }.map(\.midi)),
                uncertain: Set(points.filter { $0.evidence == .uncertain }.map(\.midi)),
                absent: planned.subtracting(points.map(\.midi))
            )
        }
    }

    struct Comparison {
        let matching, extra, penetrating, uncertain, absent: Set<Int>
    }

    let version: Int
    let motionSHA256: String
    let identities: RecitalStageConfiguration.ResearchMotion.Identities
    let windows: [[Frame]]

    func validate(candidate: RecitalStageConfiguration.ResearchMotion,
                  clip: RecitalResearchMotion, keys: [PianoGeometry.Key]) throws {
        guard version == 1, motionSHA256 == candidate.motion.sha256,
              identities == candidate.identities, !windows.isEmpty else {
            throw RecitalCompleteMotionError.identity
        }
        var previous = -Double.infinity
        for window in windows {
            guard !window.isEmpty else { throw RecitalCompleteMotionError.coverage }
            for (index, frame) in window.enumerated() {
                try Task.checkCancellation()
                guard clip.window.contains(frame.time), frame.time > previous,
                      index == 0 || frame.time - previous <= clip.document.maximumFrameInterval else {
                    throw RecitalCompleteMotionError.coverage
                }
                previous = frame.time
                for point in frame.points {
                    guard (21...108).contains(point.midi), (1...5).contains(point.finger) else {
                        throw RecitalCompleteMotionError.shape
                    }
                    let key = keys[point.midi - 21]
                    let position = point.position + SIMD3<Float>(key.pivot)
                    guard abs(position.x - key.x) <= key.width / 2 + 0.0001,
                          abs(position.y - key.top) <= 0.0001,
                          position.z >= key.back - 0.0001, position.z <= key.front + 0.0001 else {
                        throw RecitalCompleteMotionError.shape
                    }
                }
            }
        }
    }

    /// Hold only to the next sample in the same measured window. Never blend
    /// between fingers, across keys, or past a gap after seeking.
    func frame(at time: Double) -> Frame? {
        guard time.isFinite else { return nil }
        for window in windows {
            guard let first = window.first, let last = window.last,
                  first.time <= time, time <= last.time else { continue }
            var low = 0, high = window.count
            while low < high {
                let mid = (low + high) / 2
                if window[mid].time <= time { low = mid + 1 } else { high = mid }
            }
            return window[low - 1]
        }
        return nil
    }
}
#endif
