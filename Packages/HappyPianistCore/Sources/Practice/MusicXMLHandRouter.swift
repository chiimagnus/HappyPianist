import MusicXML
import Foundation
import MusicCore

public struct MusicXMLHandRoutingResult: Equatable {
    public let assignmentsBySourceNoteID: [ScoreSourceNoteID: ScoreHandAssignment]

    public func assignment(for note: MusicXMLNoteEvent) -> ScoreHandAssignment {
        guard let sourceID = note.sourceID else { return .unknown }
        return assignmentsBySourceNoteID[sourceID] ?? .unknown
    }
}

public struct MusicXMLHandRouter {
    private let minimumRegisterSpan = 12
    private let minimumSplitGap = 5
    private let uncertaintyRadius = 1

    public init() {}

    public func assignments(for score: MusicXMLScore, instruments: [MusicXMLLogicalInstrument] = []) -> MusicXMLHandRoutingResult {
        let pitchedNotes = score.notes.filter { note in
            note.isSoundingNote && note.midiNote != nil
        }
        guard pitchedNotes.isEmpty == false else {
            return MusicXMLHandRoutingResult(assignmentsBySourceNoteID: [:])
        }

        var assignments: [ScoreSourceNoteID: ScoreHandAssignment] = [:]
        assignments.reserveCapacity(pitchedNotes.count)
        for note in pitchedNotes {
            let explicit = note.soundingFingerings.filter { $0.hand == .left || $0.hand == .right }
            guard let sourceID = note.sourceID, let first = explicit.first,
                  Set(explicit.map(\.hand)).count == 1
            else { continue }
            let provenance: ScoreHandAssignmentProvenance = switch first.provenance {
            case .score: .score
            case .teacher: .teacher
            case .user: .user
            }
            assignments[sourceID] = ScoreHandAssignment(
                hand: first.hand == .left ? .left : .right, provenance: provenance
            )
        }

        let hasMultipleStaves = pitchedNotes.contains { ($0.staff ?? 1) > 1 }
        guard hasMultipleStaves == false else {
            return MusicXMLHandRoutingResult(assignmentsBySourceNoteID: assignments)
        }

        // ponytail: 上下 part 只提供默认手别；保留原始 staff，不覆盖明确或互相冲突的指法手别。
        let handsByPartID = splitPianoHands(in: instruments)
        for note in pitchedNotes {
            guard let sourceID = note.sourceID,
                  let hand = handsByPartID[note.partID],
                  hasExplicitFingeringHand(note) == false
            else { continue }
            assignments[sourceID] = ScoreHandAssignment(hand: hand, provenance: .heuristic)
        }

        let remainingNotes = pitchedNotes.filter { handsByPartID[$0.partID] == nil }
        let uniquePitches = Array(Set(remainingNotes.compactMap(\.midiNote))).sorted()
        guard let lowest = uniquePitches.first,
              let highest = uniquePitches.last,
              highest - lowest >= minimumRegisterSpan,
              let split = clearestSplit(in: uniquePitches),
              let uncertaintyBoundary = centralBoundary(in: uniquePitches)
        else {
            return MusicXMLHandRoutingResult(assignmentsBySourceNoteID: assignments)
        }

        for note in remainingNotes {
            guard let sourceID = note.sourceID, let midiNote = note.midiNote,
                  hasExplicitFingeringHand(note) == false
            else { continue }
            // ponytail: keep the score's central pitches unknown until explicit fingering evidence exists.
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

        return MusicXMLHandRoutingResult(assignmentsBySourceNoteID: assignments)
    }

    private func hasExplicitFingeringHand(_ note: MusicXMLNoteEvent) -> Bool {
        note.soundingFingerings.contains { $0.hand == .left || $0.hand == .right }
    }

    private func splitPianoHands(in instruments: [MusicXMLLogicalInstrument]) -> [String: ScoreHand] {
        var rolesByPartID: [String: Set<MusicXMLGrandStaffPartRole>] = [:]
        for instrument in instruments where instrument.classification == .piano {
            let roles = instrument.grandStaffPartAssignments
            guard instrument.memberPartIDs.count == 2,
                  roles.count == 2,
                  Set(roles.map(\.partID)) == Set(instrument.memberPartIDs),
                  Set(roles.map(\.role)) == [.upper, .lower]
            else { continue }
            for assignment in roles {
                rolesByPartID[assignment.partID, default: []].insert(assignment.role)
            }
        }
        return rolesByPartID.compactMapValues { roles in
            guard roles.count == 1, let role = roles.first else { return nil }
            return role == .upper ? .right : .left
        }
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
