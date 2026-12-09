import Foundation
import MusicCore
import MusicXML

/// Canonical physical key ownership for the opt-in R1 interpretation.
/// Logical notes keep their own written and performed releases.
public struct ScorePhysicalKeyPlan: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let interpretationProfileID: String
    public let strokes: [ScorePhysicalKeyStroke]
    public let issues: [ScorePerformanceApproximation]
    public let planning: PianoPerformancePlanningRecord?

    public init(schemaVersion: Int = 3, interpretationProfileID: String,
                strokes: [ScorePhysicalKeyStroke], issues: [ScorePerformanceApproximation] = [],
                planning: PianoPerformancePlanningRecord? = nil) {
        self.schemaVersion = schemaVersion
        self.interpretationProfileID = interpretationProfileID
        self.strokes = strokes
        self.issues = issues
        self.planning = planning
    }
}

public struct ScorePhysicalKeyOwner: Codable, Equatable, Hashable, Sendable {
    public let noteEventID: ScorePerformanceNoteEventID
    public let startTick: Int
    public let endTick: Int

    public init(noteEventID: ScorePerformanceNoteEventID, startTick: Int, endTick: Int) {
        self.noteEventID = noteEventID
        self.startTick = startTick
        self.endTick = endTick
    }
}

public struct ScorePhysicalKeyStroke: Codable, Equatable, Sendable {
    /// A source attack identifying this single physical strike.
    public let id: ScorePerformanceNoteEventID
    /// Every logical attack represented by this same-key, same-tick strike.
    public let attackEventIDs: [ScorePerformanceNoteEventID]
    public let midiNote: Int
    public let velocity: UInt8
    public let onTick: Int
    public let physicalReleaseTick: Int
    /// Half-open intersections of logical demand with this physical hold.
    public let owners: [ScorePhysicalKeyOwner]
    public let handAssignment: ScoreHandAssignment
    public let sourceHandAssignment: ScoreHandAssignment
    public let performance: ScorePhysicalKeyPerformance?
    public let handSourceEventID: ScorePerformanceNoteEventID
    public let fingerings: [ScoreFingering]
    /// The immediately following same-key attack requiring this physical release.
    public let rearmForEventID: ScorePerformanceNoteEventID?
    public let provenance: [ScorePerformanceProvenance]

    public init(id: ScorePerformanceNoteEventID, attackEventIDs: [ScorePerformanceNoteEventID]? = nil,
                midiNote: Int, velocity: UInt8,
                onTick: Int, physicalReleaseTick: Int, owners: [ScorePhysicalKeyOwner],
                handAssignment: ScoreHandAssignment, handSourceEventID: ScorePerformanceNoteEventID,
                fingerings: [ScoreFingering], rearmForEventID: ScorePerformanceNoteEventID?,
                provenance: [ScorePerformanceProvenance],
                sourceHandAssignment: ScoreHandAssignment? = nil,
                performance: ScorePhysicalKeyPerformance? = nil) {
        self.id = id
        self.attackEventIDs = attackEventIDs ?? [id]
        self.midiNote = midiNote
        self.velocity = velocity
        self.onTick = onTick
        self.physicalReleaseTick = physicalReleaseTick
        self.owners = owners
        self.handAssignment = handAssignment
        self.sourceHandAssignment = sourceHandAssignment ?? handAssignment
        self.performance = performance
        self.handSourceEventID = handSourceEventID
        self.fingerings = fingerings
        self.rearmForEventID = rearmForEventID
        self.provenance = provenance
    }
}

public extension ScorePerformancePlan {
    /// Any issue is fatal for physical playback; callers must not use logical-note fallback.
    var physicalKeyValidationIssues: [ScorePerformanceApproximation] {
        let profileID = MusicXMLInterpretationProfile.r1PhysicalOwnershipID
        guard let physicalKeyPlan else {
            return id.rawValue.hasSuffix("|" + profileID)
                ? [.init(scope: .plan, eventIdentity: nil, reason: "physical-key-plan-missing")] : []
        }
        var issues = physicalKeyPlan.issues
        func issue(_ reason: String, _ eventID: ScorePerformanceNoteEventID? = nil) {
            issues.append(.init(scope: eventID == nil ? .plan : .note,
                eventIdentity: eventID?.description, reason: reason))
        }
        if physicalKeyPlan.schemaVersion != 3 { issue("physical-key-schema-unsupported") }
        if physicalKeyPlan.interpretationProfileID != profileID || !id.rawValue.hasSuffix("|" + profileID) {
            issue("physical-key-profile-mismatch")
        }
        guard Set(noteEvents.map(\.id)).count == noteEvents.count else {
            issue("physical-key-logical-identity-duplicate")
            return issues
        }
        let strokes = physicalKeyPlan.strokes
        if let planning = physicalKeyPlan.planning {
            if !planning.configuration.isValid || planning.examinedTransitions < 0 || planning.prunedStates < 0
                || planning.availableCandidates <= planning.configuration.candidateIndex
                || planning.availableCandidates > planning.configuration.search.maximumCandidates {
                issue("physical-key-planning-input-invalid")
            }
        }
        guard Set(strokes.map(\.id)).count == strokes.count else {
            issue("physical-key-stroke-identity-duplicate")
            return issues
        }
        let attacks = strokes.flatMap(\.attackEventIDs)
        if attacks.count != noteEvents.count || Set(attacks) != Set(noteEvents.map(\.id)) {
            issue("physical-key-attack-set-mismatch")
        }
        let notesByID = Dictionary(uniqueKeysWithValues: noteEvents.map { ($0.id, $0) })
        let notesByMIDI = Dictionary(grouping: noteEvents, by: \.midiNote)
        var covered: [ScorePerformanceNoteEventID: [ScorePhysicalKeyOwner]] = [:]

        for note in noteEvents where note.performedOffTick <= note.performedOnTick {
            issue("physical-key-logical-duration-invalid", note.id)
        }
        for stroke in strokes {
            guard let attack = notesByID[stroke.id] else {
                issue("physical-key-attack-unknown", stroke.id)
                continue
            }
            let attackNotes = noteEvents.filter {
                $0.midiNote == stroke.midiNote && $0.performedOnTick == stroke.onTick
            }
            if stroke.attackEventIDs.isEmpty || Set(stroke.attackEventIDs).count != stroke.attackEventIDs.count
                || Set(stroke.attackEventIDs) != Set(attackNotes.map(\.id))
                || !stroke.attackEventIDs.contains(stroke.id) {
                issue("physical-key-attack-group-mismatch", stroke.id)
            }
            if stroke.onTick != attack.performedOnTick || stroke.midiNote != attack.midiNote
                || stroke.velocity != attack.velocity || stroke.velocity != attackNotes.map(\.velocity).max() {
                issue("physical-key-attack-facts-mismatch", stroke.id)
            }
            if attackNotes.count > 1 && !stroke.provenance.contains(where: {
                $0.kind == .interpretationProfile && $0.sourceIdentity == stroke.id.description
                    && $0.detail == "shared-unison-attack:\(profileID);velocity=maximum-source"
            }) {
                issue("physical-key-unison-provenance-missing", stroke.id)
            }
            if stroke.physicalReleaseTick <= stroke.onTick || !(21...108).contains(stroke.midiNote)
                || !(1...127).contains(Int(stroke.velocity)) {
                issue("physical-key-stroke-invalid", stroke.id)
            }
            let expectedOwners = (notesByMIDI[stroke.midiNote] ?? []).compactMap { note -> ScorePhysicalKeyOwner? in
                let start = max(note.performedOnTick, stroke.onTick)
                let end = min(note.performedOffTick, stroke.physicalReleaseTick)
                return start < end ? .init(noteEventID: note.id, startTick: start, endTick: end) : nil
            }
            if Set(stroke.owners) != Set(expectedOwners)
                || Set(stroke.owners.map(\.noteEventID)).count != stroke.owners.count
                || stroke.owners.map(\.endTick).max() != stroke.physicalReleaseTick {
                issue("physical-key-owner-interval-mismatch", stroke.id)
            }
            let ownerNotes = expectedOwners.compactMap { notesByID[$0.noteEventID] }
            if let source = notesByID[stroke.handSourceEventID],
               expectedOwners.contains(where: { $0.noteEventID == source.id && $0.startTick == stroke.onTick }),
               let resolved = ScorePhysicalKeyPlan.resolvedHandAssignment(for: source),
               resolved == stroke.sourceHandAssignment {
                if ownerNotes.contains(where: { note in
                    note.handAssignment.hand != .unknown
                        && [ScoreHandAssignmentProvenance.score, .user, .teacher].contains(note.handAssignment.provenance)
                        && note.handAssignment.hand != stroke.handAssignment.hand
                }) {
                    issue("physical-key-explicit-hand-conflict", stroke.id)
                }
            } else {
                issue("physical-key-hand-source-invalid", stroke.id)
            }
            if physicalKeyPlan.planning == nil {
                if stroke.handAssignment != stroke.sourceHandAssignment || stroke.performance != nil {
                    issue("physical-key-unplanned-decision-invalid", stroke.id)
                }
            } else if let performance = stroke.performance {
                let gate = performance.mechanicalGate
                let sourceFingers = Set(stroke.fingerings.compactMap { Int($0.text) })
                if !(1...5).contains(performance.finger)
                    || performance.fingeringSource != (sourceFingers.isEmpty ? .planned : .score)
                    || (!sourceFingers.isEmpty && sourceFingers != Set([performance.finger]))
                    || ![ScoreHand.left, .right].contains(stroke.handAssignment.hand)
                    || ([ScoreHandAssignmentProvenance.score, .user, .teacher].contains(stroke.sourceHandAssignment.provenance)
                        && stroke.handAssignment.hand != stroke.sourceHandAssignment.hand) {
                    issue("physical-key-selected-fingering-invalid", stroke.id)
                }
                if gate.occurrenceID != stroke.id.description
                    || ![gate.attackStart, gate.noteOn, gate.noteOff, gate.releaseEnd].allSatisfy(\.isFinite)
                    || gate.attackStart < 0 || gate.attackStart >= gate.noteOn
                    || gate.noteOn >= gate.noteOff || gate.noteOff >= gate.releaseEnd {
                    issue("physical-key-mechanical-gate-invalid", stroke.id)
                }
                if !stroke.provenance.contains(where: {
                    $0.kind == .interpretationProfile && $0.sourceIdentity == stroke.id.description
                        && $0.detail == "joint-hand-fingering:" + PianoPerformancePlanningConfiguration.currentAlgorithmID
                }) {
                    issue("physical-key-planning-provenance-missing", stroke.id)
                }
            } else {
                issue("physical-key-selected-fingering-missing", stroke.id)
            }
            let requiredFingerings = Set(ownerNotes.flatMap(\.fingerings))
            if Set(stroke.fingerings) != requiredFingerings
                || !ScorePhysicalKeyPlan.fingeringsAreCompatible(stroke.fingerings, with: stroke.handAssignment.hand) {
                issue("physical-key-fingering-conflict", stroke.id)
            }
            let validDetails = ["physical-key-stroke:" + profileID, "retained-key-owner:" + profileID]
            if !stroke.provenance.contains(where: {
                $0.kind == .interpretationProfile && $0.sourceIdentity == stroke.handSourceEventID.description
                    && $0.detail.map(validDetails.contains) == true
            }) {
                issue("physical-key-hand-provenance-missing", stroke.id)
            }
            for owner in stroke.owners { covered[owner.noteEventID, default: []].append(owner) }
        }

        for sameKey in Dictionary(grouping: strokes, by: \.midiNote).values {
            let ordered = sameKey.sorted {
                $0.onTick == $1.onTick ? $0.id.description < $1.id.description : $0.onTick < $1.onTick
            }
            for (index, stroke) in ordered.enumerated() {
                let next = ordered.indices.contains(index + 1) ? ordered[index + 1] : nil
                if let next, stroke.physicalReleaseTick >= next.onTick {
                    issue("physical-key-rearm-gap-missing", stroke.id)
                }
                guard let rearmID = stroke.rearmForEventID else { continue }
                guard let next, next.id == rearmID, stroke.physicalReleaseTick < next.onTick else {
                    issue("physical-key-rearm-target-invalid", stroke.id)
                    continue
                }
                let continuing = stroke.owners.compactMap { owner -> ScorePerformanceNoteEvent? in
                    guard let note = notesByID[owner.noteEventID],
                          note.performedOffTick > stroke.physicalReleaseTick else { return nil }
                    return note
                }
                guard !continuing.isEmpty,
                      ScorePhysicalKeyPlan.pedalCoversRearm(from: stroke.physicalReleaseTick, to: next.onTick,
                          events: controllerEvents) else {
                    issue("physical-key-rearm-sustain-uncovered", stroke.id)
                    continue
                }
                for note in continuing {
                    covered[note.id, default: []].append(.init(noteEventID: note.id,
                        startTick: stroke.physicalReleaseTick, endTick: min(next.onTick, note.performedOffTick)))
                }
            }
        }
        for note in noteEvents {
            var cursor = note.performedOnTick
            let intervals = (covered[note.id] ?? []).sorted {
                $0.startTick == $1.startTick ? $0.endTick < $1.endTick : $0.startTick < $1.startTick
            }
            for interval in intervals {
                guard interval.startTick == cursor, interval.endTick > interval.startTick else {
                    issue("physical-key-logical-coverage-invalid", note.id)
                    break
                }
                cursor = interval.endTick
            }
            if cursor != note.performedOffTick { issue("physical-key-logical-coverage-incomplete", note.id) }
        }
        return issues.sorted {
            ($0.scope.rawValue, $0.eventIdentity ?? "", $0.reason)
                < ($1.scope.rawValue, $1.eventIdentity ?? "", $1.reason)
        }
    }
}

extension ScorePerformancePlan {
    /// One adapter shared by sound, physical contact and range reconstruction.
    var playbackKeyStrokes: [ScorePhysicalKeyStroke] {
        guard physicalKeyValidationIssues.isEmpty else { return [] }
        if let physicalKeyPlan { return physicalKeyPlan.strokes }
        return noteEvents.map { note in
            ScorePhysicalKeyStroke(id: note.id, midiNote: note.midiNote, velocity: note.velocity,
                onTick: note.performedOnTick, physicalReleaseTick: note.performedOffTick,
                owners: [.init(noteEventID: note.id, startTick: note.performedOnTick, endTick: note.performedOffTick)],
                handAssignment: note.handAssignment, handSourceEventID: note.id, fingerings: note.fingerings,
                rearmForEventID: nil, provenance: note.timingProvenance)
        }
    }
}

extension ScorePhysicalKeyPlan {
    static func resolvedHandAssignment(for note: ScorePerformanceNoteEvent) -> ScoreHandAssignment? {
        let manual = note.fingerings.filter { !$0.text.isEmpty }
        let hand: ScoreHand
        let assignment: ScoreHandAssignment
        if note.handAssignment.hand != .unknown {
            hand = note.handAssignment.hand
            assignment = note.handAssignment
        } else if let fingering = manual.first(where: { $0.hand == .left || $0.hand == .right }) {
            hand = fingering.hand == .left ? .left : .right
            let provenance: ScoreHandAssignmentProvenance = switch fingering.provenance {
            case .score: .score
            case .user: .user
            case .teacher: .teacher
            }
            assignment = .init(hand: hand, provenance: provenance)
        } else {
            guard note.staff == 1 || note.staff == 2 else { return nil }
            hand = note.staff == 1 ? .right : .left
            assignment = .init(hand: hand, provenance: .heuristic)
        }
        return fingeringsAreCompatible(note.fingerings, with: hand) ? assignment : nil
    }

    static func fingeringsAreCompatible(_ fingerings: [ScoreFingering], with hand: ScoreHand) -> Bool {
        var fingers = Set<Int>()
        for fingering in fingerings where !fingering.text.isEmpty {
            guard let finger = Int(fingering.text), (1...5).contains(finger),
                  fingering.substitution == .unspecified || fingering.substitution == .disabled,
                  fingering.alternate == .unspecified || fingering.alternate == .disabled else { return false }
            switch fingering.hand {
            case .unspecified: break
            case .left: if hand != .left { return false }
            case .right: if hand != .right { return false }
            case .unsupported: return false
            }
            fingers.insert(finger)
        }
        return fingers.count <= 1
    }

    static func pedalCoversRearm(from start: Int, to end: Int,
                                events: [ScorePerformanceControllerEvent]) -> Bool {
        guard start < end else { return false }
        let ordered = events.enumerated().filter { $0.element.controllerNumber == 64 }.sorted {
            $0.element.tick == $1.element.tick ? $0.offset < $1.offset : $0.element.tick < $1.element.tick
        }
        // Note-off precedes CC64 at the same tick, so sustain must already be down.
        guard (ordered.last(where: { $0.element.tick < start })?.element.value ?? 0) >= 64 else { return false }
        return !ordered.contains { $0.element.tick >= start && $0.element.tick < end && $0.element.value < 64 }
    }
}
