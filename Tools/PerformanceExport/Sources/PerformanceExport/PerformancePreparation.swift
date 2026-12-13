import Foundation
import MusicCore
import ScorePerformance
import CryptoKit
import MusicXML
import PianoPerformance
import Practice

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
    struct Result {
        let piece: ExportPiece
        let plan: ScorePerformancePlan
        let issues: [Issue]
        let sourceBytes: Data
        var valid: Bool { issues.isEmpty }
    }

    static func prepare(sourceURL: URL, inputBytes: Data,
                        keyboardBytes: Data,
                        preparedSource: PreparedPractice? = nil) async throws -> Result {
        let layout = try exportKeyboardLayout(from: keyboardBytes)
        let original = try JSONDecoder().decode(ExportPiece.self, from: inputBytes)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let inputObject = try JSONSerialization.jsonObject(with: inputBytes) as? NSDictionary
        let roundTrip = try JSONSerialization.jsonObject(with: encoder.encode(original)) as? NSDictionary
        guard let inputObject, let roundTrip, inputObject.isEqual(roundTrip) else {
            throw failure("Frozen performance has unsupported fields; refusing to silently discard facts")
        }
        let configuration = original.source.jointPlanning
        guard original.performanceSchemaVersion == 2,
              original.source.interpretationProfile == MusicXMLInterpretationProfile.r1PianoReference.id,
              configuration.keyboardSHA256 == hash(keyboardBytes),
              configuration.leadInSeconds == original.leadInSeconds else {
            throw failure("Canonical performance requires schema 2, current R1 profile and exact native planning inputs")
        }
        let planning = PianoPerformancePlanningRequest(configuration: configuration, keyboardLayout: layout)
        try Task.checkCancellation()
        let prepared: PreparedPractice
        if let preparedSource {
            prepared = preparedSource
        } else {
            prepared = try await prepareExportSource(at: sourceURL, pianoPerformancePlanning: planning)
        }
        guard let sourceBytes = prepared.scoreContext.sourceScore.source?.originalData else {
            throw failure("Prepared source does not retain its original MusicXML input identity")
        }
        let plan = prepared.performancePlan
        try validatePerformanceSchema(original, plan: plan)
        guard original.source.sha256 == prepared.identity.scoreRevision,
              original.source.nativePlanID == plan.id.rawValue,
              original.source.order == plan.order.applied.rawValue,
              original.leadInSeconds.isFinite, original.leadInSeconds >= 0,
              original.duration.isFinite, original.duration > 0,
              original.source.unplannedFingerings.isEmpty,
              original.source.releaseIssues.isEmpty,
              original.source.presentationIssues.isEmpty else {
            throw failure("Frozen performance does not match the native source plan or has unresolved presentation/release issues")
        }
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        try validateMechanicalSourceTiming(prepared, timeline: timeline)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
        let native = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        let sourceEvents = Dictionary(uniqueKeysWithValues: plan.noteEvents.map { ($0.id.description, $0) })
        let strokes = Dictionary(uniqueKeysWithValues: (plan.physicalKeyPlan?.strokes ?? []).map { ($0.id.description, $0) })
        let nativeContacts = Dictionary(uniqueKeysWithValues: native.contacts.map { ($0.occurrenceID, $0) })
        guard !original.notes.isEmpty, original.notes.count == nativeContacts.count,
              Set(original.notes.map(\.id)).count == original.notes.count,
              Set(original.notes.map(\.id)) == Set(nativeContacts.keys),
              zip(original.notes, original.notes.dropFirst()).allSatisfy({ a, b in
                  a.time < b.time || (a.time == b.time && a.id < b.id)
              }) else {
            throw failure("Frozen performance must contain every native occurrence exactly once")
        }
        let pedals = timeline.events.compactMap { event -> ExportPedal? in
            guard case let .controlChange(controller, value) = event.kind, controller == 64,
                  let time = schedule.timeSeconds(forEventID: event.id) else { return nil }
            return .init(time: time + original.leadInSeconds, value: Double(value) / 127, sourceID: event.sourceEventID)
        }
        let tempos = plan.tempoEvents.map { event in
            ExportTempo(time: schedule.timeSeconds(atTick: event.tick, tickToSeconds: tempo.timeSeconds(atTick:)) + original.leadInSeconds,
                bpm: event.quarterBPM, endTime: event.endTick.map { schedule.timeSeconds(atTick: $0, tickToSeconds: tempo.timeSeconds(atTick:)) + original.leadInSeconds },
                endBPM: event.endQuarterBPM)
        }
        guard original.pedals == pedals, original.tempos == tempos,
              original.measures.count == prepared.measureSpans.count else {
            throw failure("Frozen pedal, tempo or measure structure differs from the native source")
        }
        for (index, span) in prepared.measureSpans.enumerated() {
            let measure = original.measures[index]
            guard let meter = prepared.attributeTimeline?.timeSignature(atTick: span.startTick, partID: span.partID),
                  measure.beats == meter.beats, measure.beatType == meter.beatType,
                  measure.index == index, measure.occurrence == span.occurrenceIndex,
                  measure.number == (span.sourceMeasureNumberToken.flatMap(Int.init) ?? span.sourceMeasureIndex),
                  near(measure.time, schedule.timeSeconds(atTick: span.startTick, tickToSeconds: tempo.timeSeconds(atTick:)) + original.leadInSeconds),
                  near(measure.end, schedule.timeSeconds(atTick: span.endTick, tickToSeconds: tempo.timeSeconds(atTick:)) + original.leadInSeconds) else {
                throw failure("Frozen measure identity/time/meter differs from the native source")
            }
        }
        let controllerTimes = plan.controllerEvents.map {
            schedule.timeSeconds(atTick: $0.tick, tickToSeconds: tempo.timeSeconds(atTick:)) + original.leadInSeconds
        }
        let musicalEnds = original.measures.map(\.end) + controllerTimes
            + tempos.flatMap { [$0.time, $0.endTime ?? $0.time] }
        guard musicalEnds.allSatisfy({ $0.isFinite && $0 <= original.duration + epsilon }) else {
            throw failure("Frozen duration truncates the native measure, controller or tempo timeline")
        }
        let lastNativeRelease = native.contacts.compactMap(\.releaseSeconds).max() ?? 0
        for note in original.notes {
            guard let stroke = strokes[note.id], let event = sourceEvents[note.id], let contact = nativeContacts[note.id],
                  let onset = contact.onsetSeconds, let release = contact.releaseSeconds,
                  note.occurrenceID == note.id, note.sourceID == event.sourceNoteID.description,
                  note.midi == event.midiNote, note.staff == event.staff, note.voice == event.voice,
                  note.measure == (event.sourceNoteID.sourceMeasureNumberToken.flatMap(Int.init) ?? event.sourceNoteID.sourceMeasureIndex),
                  note.sourceHandAssignment == stroke.sourceHandAssignment,
                  note.tick == stroke.onTick, note.offTick == stroke.physicalReleaseTick,
                  near(note.velocity, Double(event.velocity) / 127),
                  near(note.nativeTime, onset), near(note.nativeRelease, release),
                  near(note.time, onset + original.leadInSeconds),
                  note.release.isFinite, note.release > note.time, note.validMechanicalGates,
                  note.releaseEnd <= original.duration,
                  near(note.physicalRelease, note.release), near(note.duration, note.release - note.time),
                  layout.key(forMIDINote: note.midi) != nil else {
                throw failure("Frozen note facts differ from the native source: \(note.id)")
            }
            let owners = stroke.owners.map { ExportPhysicalOwner(noteEventID: $0.noteEventID.description,
                startTick: $0.startTick, endTick: $0.endTick) }
            guard let performance = stroke.performance, note.attackEventID == stroke.id.description,
                  note.attackEventIDs == stroke.attackEventIDs.map(\.description), note.owners == owners,
                  note.handSourceEventID == stroke.handSourceEventID.description,
                  note.rearmForEventID == stroke.rearmForEventID?.description,
                  note.physicalProvenance == stroke.provenance,
                  note.sourceHandAssignment == stroke.sourceHandAssignment,
                  note.hand == contact.handAssignment.hand.rawValue,
                  note.attackStart == performance.mechanicalGate.attackStart,
                  note.releaseEnd == performance.mechanicalGate.releaseEnd,
                  note.finger == performance.finger,
                  note.fingeringSource == performance.fingeringSource.rawValue,
                  note.performanceHandAssignment == contact.handAssignment,
                  note.handAssignmentReason == "native-joint-hand-fingering",
                  note.releaseSource == "native-physical-key-plan",
                  near(note.release, release + original.leadInSeconds) else {
                throw failure("Frozen canonical physical stroke differs from the native ownership plan: \(note.id)")
            }
            let nativeRelease = release + original.leadInSeconds
            let soundOff = pedalSoundOff(release: nativeRelease, pedals: pedals,
                finalRelease: lastNativeRelease + original.leadInSeconds)
            guard near(note.soundOff, soundOff), note.soundOff >= note.release,
                  original.duration >= note.soundOff else {
                throw failure("Frozen sound-off differs from native pedal interpretation: \(note.id)")
            }
        }
        if let allocation = original.source.handAllocation {
            guard allocation.policy == nativePolicy, allocation.transferredOccurrenceIDs.isEmpty,
                  allocation.musicXMLSHA256 == hash(sourceBytes) else {
                throw failure("Input hand allocation has incompatible source/policy identity")
            }
        }
        let issues = audit(original.notes, layout: layout)
        var candidate = original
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
        return .init(piece: candidate, plan: plan, issues: issues, sourceBytes: sourceBytes)
    }

    static func pedalSoundOff(release: Double, pedals: [ExportPedal], finalRelease: Double) -> Double {
        // Native transport emits note-off before CC64 at an equal tick.
        let sustained = (pedals.last { $0.time < release }?.value ?? 0) >= 0.5
        return sustained ? pedals.first { $0.time >= release && $0.value < 0.5 }?.time ?? finalRelease : release
    }

    static func validatePerformanceSchema(_ piece: ExportPiece, plan: ScorePerformancePlan) throws {
        guard Set(plan.noteEvents.map { $0.id.description }).count == plan.noteEvents.count else {
            throw failure("Native note identities cannot be represented uniquely in the performance wire")
        }
        guard piece.performanceSchemaVersion == 2, let physical = plan.physicalKeyPlan,
              physical.schemaVersion == 3, piece.source.physicalKeyPlanSchemaVersion == physical.schemaVersion,
              physical.interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id,
              piece.source.interpretationProfile == physical.interpretationProfileID,
              physical.issues.isEmpty, plan.physicalKeyValidationIssues.isEmpty,
              physical.planning?.configuration == piece.source.jointPlanning,
              physical.planning != nil, physical.strokes.allSatisfy({ $0.performance != nil }),
              piece.logicalNotes == plan.noteEvents.map(ExportLogicalNote.init),
              piece.notes.allSatisfy(\.validMechanicalGates) else {
            throw failure("Performance schema 2 requires the complete canonical physical plan and unchanged logical notes")
        }
    }

    static func validateMechanicalSourceTiming(_ prepared: PreparedPractice,
                                               timeline: ScorePerformanceTimeline) throws {
        if MusicXMLRealisticPlaybackDefaults.performanceTimingEnabled,
           let conflict = prepared.scoreContext.preparedScore.notes.first(where: {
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
    private static func near(_ a: Double, _ b: Double) -> Bool { a.isFinite && b.isFinite && abs(a - b) <= epsilon }
    static func hash(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    static func failure(_ message: String) -> NSError {
        NSError(domain: "PerformancePreparation", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
