import MusicCore
import ScorePerformance

public struct PianoHandRouter {
    private let minimumRegisterSpan = 12
    private let minimumSplitGap = 5
    private let uncertaintyRadius = 1

    public init() {}

    /// Routes the caller-selected sounding note stream without applying product eligibility filters.
    public func assignments(for input: ScoreHandRoutingInput) -> [ScoreSourceNoteID: ScoreHandAssignment] {
        let pitchedNotes = input.notes
        guard pitchedNotes.isEmpty == false else { return [:] }

        var assignments: [ScoreSourceNoteID: ScoreHandAssignment] = [:]
        assignments.reserveCapacity(pitchedNotes.count)
        for note in pitchedNotes {
            let explicit = note.explicitHands.filter { $0 == .left || $0 == .right }
            guard let sourceID = note.sourceID, let hand = explicit.first, explicit.count == 1 else { continue }
            assignments[sourceID] = ScoreHandAssignment(hand: hand, provenance: .score)
        }

        let hasMultipleStaves = pitchedNotes.contains { ($0.staff ?? 1) > 1 }
        guard hasMultipleStaves == false else { return assignments }

        let handsByPartID = input.defaultHandsByPartID
        for note in pitchedNotes {
            guard let sourceID = note.sourceID,
                  let hand = handsByPartID[note.partID],
                  hasExplicitFingeringHand(note) == false
            else { continue }
            assignments[sourceID] = ScoreHandAssignment(hand: hand, provenance: .heuristic)
        }

        let remainingNotes = pitchedNotes.filter { handsByPartID[$0.partID] == nil }
        let uniquePitches = Array(Set(remainingNotes.map(\.midiNote))).sorted()
        guard let lowest = uniquePitches.first,
              let highest = uniquePitches.last,
              highest - lowest >= minimumRegisterSpan,
              let split = clearestSplit(in: uniquePitches),
              let uncertaintyBoundary = centralBoundary(in: uniquePitches)
        else { return assignments }

        for note in remainingNotes {
            guard let sourceID = note.sourceID, hasExplicitFingeringHand(note) == false else { continue }
            let midiNote = note.midiNote
            // ponytail: 中央音域保留未知手别，取得显式指法证据后才解除这一限制。
            let uncertaintyDistance = abs(Double(midiNote) - uncertaintyBoundary)
            guard uncertaintyDistance > Double(uncertaintyRadius) else {
                assignments[sourceID] = .unknown
                continue
            }
            let hand: ScoreHand = Double(midiNote) < split.boundary ? .left : .right
            let distance = abs(Double(midiNote) - split.boundary)
            let confidence = min(0.98, 0.55 + distance / 24)
            assignments[sourceID] = ScoreHandAssignment(
                hand: hand,
                provenance: .heuristic,
                confidence: confidence
            )
        }

        return assignments
    }

    private func hasExplicitFingeringHand(_ note: ScoreHandRoutingInput.Note) -> Bool {
        note.explicitHands.contains(.left) || note.explicitHands.contains(.right)
    }

    private func clearestSplit(in pitches: [Int]) -> (boundary: Double, gap: Int)? {
        guard pitches.count >= 2 else { return nil }
        let candidates = zip(pitches, pitches.dropFirst()).map { lower, upper in
            (lower: lower, upper: upper, gap: upper - lower)
        }
        guard let best = candidates.max(by: { lhs, rhs in
            if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
            return lhs.lower < rhs.lower
        }), best.gap >= minimumSplitGap
        else { return nil }
        return (boundary: Double(best.lower + best.upper) / 2, gap: best.gap)
    }

    private func centralBoundary(in pitches: [Int]) -> Double? {
        guard pitches.isEmpty == false else { return nil }
        let middle = pitches.count / 2
        guard pitches.count.isMultiple(of: 2) else { return Double(pitches[middle]) }
        return Double(pitches[middle - 1] + pitches[middle]) / 2
    }
}
