import Foundation
import ScorePerformance
import CryptoKit
import MusicXML
import PianoPerformance
import ScorePreparation

struct ExportHandAllocation: Codable {
    let policy: String
    let inputPerformanceSHA256: String
    let musicXMLSHA256: String
    let keyboardSHA256: String
    let plannerSourceSHA256: String
    let transferredOccurrenceIDs: [String]
    let status: String
}

struct ExportMotionInvalidation: Codable {
    let reason: String
    let previousTransferSHA256: String?
    let requiresFreshWristAndClip: Bool
}
enum PerformancePreparation {
    static let nativePolicy = "native-source/v1"
    private static let epsilon = 1e-8

    struct Issue: Encodable {
        let time: Double
        let hand: String
        let reason: String
        let occurrenceIDs: [String]
    }
    static func record(_ projection: ExportPiece, encoder: JSONEncoder,
                       sourceBytes: Data, keyboardBytes: Data) throws -> ExportPiece {
        let inputBytes = try encoder.encode(projection)
        var candidate = projection
        let plannerRoot = exportRepositoryRoot.appendingPathComponent("Packages/PianoPerformance/Sources/PianoPerformance")
        var plannerSources = try Dictionary(uniqueKeysWithValues: [
            "PianoFingeringPlanner.swift", "PianoJointFingeringPlanner.swift", "PianoFingeringKeyboardLayout.swift",
            "PianoFingeringKeyboardLayout+Geometry.swift", "PianoMechanicalContactTimeline.swift",
            "PianoPerformancePlanPreparation.swift",
        ].map { name in (name, hash(try Data(contentsOf: plannerRoot.appendingPathComponent(name)))) })
        let valuesRoot = exportRepositoryRoot.appendingPathComponent("Packages/PianoPerformance/Sources/ScorePerformance")
        for name in ["PianoFingeringValues.swift", "PianoMechanicalValues.swift",
                     "PianoPerformancePlanningValues.swift", "ScorePhysicalKeyPlan.swift",
                     "PianoKeyContactTimeline.swift", "ScorePerformancePlan+Playback.swift"] {
            plannerSources["ScorePerformance/" + name] = hash(try Data(contentsOf: valuesRoot.appendingPathComponent(name)))
        }
        let sourceEncoder = JSONEncoder()
        sourceEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let plannerHash = hash(try sourceEncoder.encode(plannerSources))
        candidate.source.handAllocation = .init(policy: nativePolicy, inputPerformanceSHA256: hash(inputBytes),
            musicXMLSHA256: hash(sourceBytes), keyboardSHA256: hash(keyboardBytes), plannerSourceSHA256: plannerHash,
            transferredOccurrenceIDs: [], status: "discrete-validated-motion-unvalidated")
        candidate.source.motionEvidenceInvalidation = .init(
            reason: "Hand/fingering replanned; retained releases require fresh wrist and full clip validation.",
            previousTransferSHA256: nil, requiresFreshWristAndClip: true)
        return candidate
    }

    static func pedalSoundOff(release: Double, pedals: [ExportPedal], finalRelease: Double) -> Double {
        // Native transport emits note-off before CC64 at an equal tick.
        let sustained = (pedals.last { $0.time < release }?.value ?? 0) >= 0.5
        return sustained ? pedals.first { $0.time >= release && $0.value < 0.5 }?.time ?? finalRelease : release
    }

    static func validateMechanicalSourceTiming(_ prepared: PreparedScorePerformance,
                                               timeline: ScorePerformanceTimeline) throws {
        if let conflict = prepared.scoreContext.preparedScore.notes.first(where: {
               $0.startsTie && $0.releaseTicks != nil
           }) {
            throw failure("R1 mechanical candidate has conflicting source timing: explicit release on a tie-start \(conflict.performedID?.description ?? "unknown occurrence"); resolve the intended performance before export")
        }
        let plan = prepared.performancePlan
        guard let physical = plan.physicalKeyPlan, physical.schemaVersion == 3,
              physical.interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id,
              physical.issues.isEmpty, plan.physicalKeyValidationIssues.isEmpty else {
            throw failure("Native physical ownership plan has unresolved validation issues")
        }
        let expected = physical.strokes.map {
            (id: $0.id.description, midi: $0.midiNote, velocity: $0.velocity, on: $0.onTick, off: $0.physicalReleaseTick)
        }
        let commands = Dictionary(grouping: timeline.events.filter { event in
            switch event.kind {
            case .noteOn, .noteOff: return true
            default: return false
            }
        }, by: { $0.sourceEventID ?? "" })
        guard commands.count == expected.count else {
            throw failure("Native transport changed the ScorePerformancePlan occurrence set; resolve source interpretation before mechanical motion")
        }
        for note in expected {
            let own = commands[note.id] ?? []
            guard own.count == 2,
                  own.contains(where: { $0.tick == note.on
                      && $0.kind == .noteOn(midi: note.midi, velocity: note.velocity) }),
                  own.contains(where: { $0.tick == note.off
                      && $0.kind == .noteOff(midi: note.midi) }) else {
                throw failure("Native transport changed ScorePerformancePlan onset/release: \(note.id); resolve source interpretation before mechanical motion")
            }
        }
    }

    static func audit(_ notes: [ExportNote], layout: PianoFingeringKeyboardLayout) -> [Issue] {
        let times = Set(notes.flatMap { [$0.attackStart, $0.time, $0.release, $0.releaseEnd] }).sorted()
        var issues: [Issue] = []
        for time in times.dropLast() {
            for hand in ["left", "right"] {
                let active = notes.filter { $0.hand == hand && $0.attackStart <= time && time < $0.releaseEnd }
                    .sorted { $0.midi != $1.midi ? $0.midi < $1.midi : $0.id < $1.id }
                func issue(_ reason: String) {
                    issues.append(.init(time: time, hand: hand, reason: reason, occurrenceIDs: active.map(\.id)))
                }
                let assigned = active.map(\.finger)
                if assigned.contains(where: { !(1...5).contains($0) }) { issue("invalid-finger") }
                if Set(assigned).count != assigned.count { issue("active-finger-conflict") }
                if active.count > 5 { issue("too-many-active-contacts") }
                if Set(active.map(\.midi)).count != active.count { issue("overlapping-key-occurrences") }
                let keys = active.map { layout.key(forMIDINote: $0.midi)! }
                if PianoFingeringKeyboardLayout.minimumContactSpan(of: keys)! > 0.2 + epsilon { issue("active-span-exceeded") }
                let attackFingers = notes.filter { $0.hand == hand && $0.time == time }.sorted { $0.midi < $1.midi }.map(\.finger)
                if zip(attackFingers, attackFingers.dropFirst()).contains(where: { a, b in hand == "left" ? a <= b : a >= b }) {
                    issue("crossed-simultaneous-new-fingers")
                }
            }
        }
        for (index, next) in notes.enumerated() {
            for previous in notes.prefix(index) where next.attackStart < previous.releaseEnd {
                if previous.midi == next.midi {
                    issues.append(.init(time: next.attackStart, hand: next.hand,
                        reason: "mechanical-key-turnover-overlap", occurrenceIDs: [previous.id, next.id]))
                }
                if previous.hand == next.hand, previous.finger == next.finger {
                    issues.append(.init(time: next.attackStart, hand: next.hand,
                        reason: "mechanical-finger-turnover-overlap", occurrenceIDs: [previous.id, next.id]))
                }
            }
            for previous in notes.prefix(index) where previous.hand == next.hand
                && previous.finger == next.finger && previous.midi != next.midi
                && abs(next.attackStart - previous.releaseEnd) <= epsilon {
                issues.append(.init(time: next.attackStart, hand: next.hand,
                    reason: "zero-time-finger-key-relocation", occurrenceIDs: [previous.id, next.id]))
            }
        }
        return issues
    }

    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        if a.resolvingSymlinksInPath().standardizedFileURL == b.resolvingSymlinksInPath().standardizedFileURL { return true }
        guard let aID = try? a.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject,
              let bID = try? b.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject else { return false }
        return aID.isEqual(bID)
    }
    static func hash(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    static func failure(_ message: String) -> NSError {
        NSError(domain: "PerformancePreparation", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
