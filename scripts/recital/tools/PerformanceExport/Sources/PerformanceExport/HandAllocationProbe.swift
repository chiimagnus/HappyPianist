import Foundation
import MusicCore
import CryptoKit
import MusicXML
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
    static let widePolicy = "wide-chord-highest-note/v1"
    private static let epsilon = 1e-8

    struct HandState: Encodable {
        let ids: [String]
        let midis: [Int]
        let fingers: [Int?]
        let heldIDs: [String]
        let newIDs: [String]
        let spanMeters: Double
    }
    struct Boundary: Encodable {
        let time: Double
        let left: HandState
        let right: HandState
        var maximumSpan: Double { max(left.spanMeters, right.spanMeters) }
    }
    struct SpanComparison: Encodable {
        let before: Boundary
        let after: Boundary
    }
    struct Attempt: Encodable {
        let occurrenceID: String
        let sourceID: String
        let measure: Int
        let midi: Int
        let accepted: Bool
        let reasons: [String]
        let boundaries: [SpanComparison]
    }
    struct Issue: Encodable {
        let time: Double
        let hand: String
        let reason: String
        let occurrenceIDs: [String]
    }
    struct Resolution: Encodable {
        let occurrenceID: String
        let hand: String?
        let finger: Int?
        let source: String?
        let unplannedReason: String?
    }
    struct Report: Encodable {
        let policy: String
        let inputPerformanceSHA256: String
        let musicXMLSHA256: String
        let keyboardSHA256: String
        let plannerSourceSHA256: String
        let candidateSHA256: String?
        let status: String
        let attempts: [Attempt]
        let resolutions: [Resolution]
        let issues: [Issue]
        let boundaries: [Boundary]
        let limitation: String
    }
    struct Result {
        var piece: ExportPiece
        let plan: ScorePerformancePlan
        let report: Report
        let nativeContacts: [String: PianoKeyContactTimeline.Contact]
        let layout: PianoFingeringKeyboardLayout
        let measuredNotes: [ExportNote]
        var valid: Bool { report.status != "blocked" }
    }

    static func prepare(sourceURL: URL, sourceBytes: Data, inputBytes: Data,
                        keyboardBytes: Data, policy: String,
                        initializeReleases: Bool = false,
                        initializeMechanicalGates: Bool = false) async throws -> Result {
        guard [nativePolicy, widePolicy].contains(policy) else { throw failure("Unsupported hand policy: \(policy)") }
        let layout = try exportKeyboardLayout(from: keyboardBytes)
        let original = try JSONDecoder().decode(ExportPiece.self, from: inputBytes)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let inputObject = try JSONSerialization.jsonObject(with: inputBytes) as? NSDictionary
        let roundTrip = try JSONSerialization.jsonObject(with: encoder.encode(original)) as? NSDictionary
        guard let inputObject, let roundTrip, inputObject.isEqual(roundTrip) else {
            throw failure("Frozen performance has unsupported fields; refusing to silently discard facts")
        }
        let planning: PianoPerformancePlanningRequest?
        if original.performanceSchemaVersion == 2 {
            guard let configuration = original.source.jointPlanning,
                  configuration.keyboardSHA256 == hash(keyboardBytes),
                  configuration.leadInSeconds == original.leadInSeconds else {
                throw failure("Canonical performance requires the exact Core planning inputs and keyboard")
            }
            planning = .init(configuration: configuration, keyboardLayout: layout)
        } else {
            guard original.source.jointPlanning == nil else {
                throw failure("Legacy performance cannot carry Core joint planning decisions")
            }
            planning = nil
        }
        let prepared = try await prepareExportSource(at: sourceURL, interpretationProfileID: original.source.interpretationProfile,
            requireMechanicalSourceSupport: original.performanceSchemaVersion == 2 || initializeMechanicalGates
                || original.notes.contains(where: \.hasExplicitMechanicalGates),
            pianoPerformancePlanning: planning)
        let plan = prepared.performancePlan
        try validatePerformanceSchema(original, plan: plan)
        let canonical = original.performanceSchemaVersion == 2
        guard !canonical || (policy == nativePolicy && !initializeReleases) else {
            throw failure("Canonical physical ownership requires native-source/v1; legacy hand allocation or release rewriting needs a new Core plan")
        }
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
        let tempo = MusicXMLTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: prepared.highlightGuides,
            stepProjection: prepared.steps, tempoMap: tempo, practiceHandMode: .both)
        if canonical || initializeMechanicalGates || original.notes.contains(where: \.hasExplicitMechanicalGates) {
            try validateMechanicalSourceTiming(prepared, timeline: timeline)
        }
        let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
        let native = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule,
            guideProjection: prepared.highlightGuides, stepProjection: prepared.steps)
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
            let stroke = strokes[note.id]
            guard let event = sourceEvents[note.id], let contact = nativeContacts[note.id],
                  let onset = contact.onsetSeconds, let release = contact.releaseSeconds,
                  note.occurrenceID == note.id, note.sourceID == event.sourceNoteID.description,
                  note.midi == event.midiNote, note.staff == event.staff, note.voice == event.voice,
                  note.measure == (event.sourceNoteID.sourceMeasureNumberToken.flatMap(Int.init) ?? event.sourceNoteID.sourceMeasureIndex),
                  note.sourceHandAssignment == nil || note.sourceHandAssignment == (stroke?.sourceHandAssignment ?? contact.handAssignment),
                  note.tick == (stroke?.onTick ?? event.performedOnTick),
                  note.offTick == (stroke?.physicalReleaseTick ?? event.performedOffTick),
                  canonical || (note.writtenOnTick == event.writtenOnTick && note.writtenOffTick == event.writtenOffTick
                    && note.writtenPitch == event.writtenPitch && note.timingProvenance == event.timingProvenance
                    && note.velocityResolution == event.velocityResolution),
                  near(note.velocity, Double(event.velocity) / 127),
                  near(note.nativeTime, onset), near(note.nativeRelease, release),
                  near(note.time, onset + original.leadInSeconds),
                  note.release.isFinite, note.release > note.time, note.validMechanicalGates,
                  note.releaseEnd.map({ $0 <= original.duration }) ?? true,
                  note.release <= release + original.leadInSeconds + epsilon,
                  near(note.physicalRelease, note.release), near(note.duration, note.release - note.time),
                  layout.key(forMIDINote: note.midi) != nil else {
                throw failure("Frozen note facts differ from the native source: \(note.id)")
            }
            if let stroke {
                let owners = stroke.owners.map { ExportPhysicalOwner(noteEventID: $0.noteEventID.description,
                    startTick: $0.startTick, endTick: $0.endTick) }
                guard note.attackEventID == stroke.id.description,
                      note.attackEventIDs == stroke.attackEventIDs.map(\.description), note.owners == owners,
                      note.handSourceEventID == stroke.handSourceEventID.description,
                      note.rearmForEventID == stroke.rearmForEventID?.description,
                      note.physicalProvenance == stroke.provenance,
                      note.sourceHandAssignment == stroke.sourceHandAssignment,
                      note.hand == contact.handAssignment.hand.rawValue,
                      note.attackStart == stroke.performance?.mechanicalGate.attackStart,
                      note.releaseEnd == stroke.performance?.mechanicalGate.releaseEnd,
                      note.finger == stroke.performance?.finger,
                      note.fingeringSource == stroke.performance?.fingeringSource.rawValue,
                      note.performanceHandAssignment == contact.handAssignment,
                      note.handAssignmentReason == "native-joint-hand-fingering",
                      note.releaseSource == "native-physical-key-plan",
                      near(note.release, release + original.leadInSeconds) else {
                    throw failure("Frozen canonical physical stroke differs from the native ownership plan: \(note.id)")
                }
            }
            if let assignment = note.performanceHandAssignment {
                guard assignment.hand.rawValue == note.hand else {
                    throw failure("Actual-hand metadata disagrees with the note: \(note.id)")
                }
            }
            if let assignment = note.performanceHandAssignment, isExplicit(assignment) {
                guard assignment.hand != .unknown,
                      !isExplicit(contact.handAssignment) || contact.handAssignment.hand == assignment.hand,
                      assignment.provenance != .score || contact.handAssignment == assignment || contact.fingerings.contains(where: {
                          ($0.hand == .left && assignment.hand == .left) || ($0.hand == .right && assignment.hand == .right)
                      }) else { throw failure("Explicit hand assignment conflicts with its source: \(note.id)") }
            }
            let nativeRelease = release + original.leadInSeconds
            let soundOff = pedalSoundOff(release: nativeRelease, pedals: pedals,
                finalRelease: lastNativeRelease + original.leadInSeconds)
            guard near(note.soundOff, soundOff), note.soundOff >= note.release,
                  original.duration >= note.soundOff else {
                throw failure("Frozen sound-off differs from native pedal interpretation: \(note.id)")
            }
            if note.release + epsilon < nativeRelease {
                guard (pedals.last { $0.time <= note.release }?.value ?? 0) >= 0.5,
                      !pedals.contains(where: { $0.time > note.release && $0.time < nativeRelease && $0.value < 0.5 }) else {
                    throw failure("Earlier physical release is not covered by continuous sustain: \(note.id)")
                }
            }
        }
        let priorTransfers = Set(original.source.handAllocation?.transferredOccurrenceIDs ?? [])
        if let allocation = original.source.handAllocation {
            guard [nativePolicy, widePolicy].contains(allocation.policy),
                  allocation.musicXMLSHA256 == hash(sourceBytes),
                  priorTransfers.count == allocation.transferredOccurrenceIDs.count,
                  priorTransfers.isSubset(of: Set(original.notes.map(\.id))),
                  allocation.policy == widePolicy || priorTransfers.isEmpty else {
                throw failure("Input hand allocation has incompatible source/policy identity")
            }
        }
        let baseline = try planFingers(original.notes, nativeContacts: nativeContacts, layout: layout,
                                       resolvedHands: false)
        var baselineNotes = original.notes
        for index in original.notes.indices {
            let note = original.notes[index]
            guard case let .planned(hand, finger, source) = baseline.result(forOccurrenceID: note.id)?.resolution else {
                throw failure("Input cannot be reconstructed as a complete native hand baseline: \(note.id)")
            }
            if priorTransfers.contains(note.id) {
                guard hand == .left, note.hand == "right",
                      note.performanceHandAssignment == .init(hand: .right, provenance: .heuristic),
                      note.handAssignmentReason == widePolicy else {
                    throw failure("Input hand differs from its declared allocation: \(note.id)")
                }
            } else {
                guard hand.rawValue == note.hand else {
                    throw failure("Input hand differs from its native/explicit assignment: \(note.id)")
                }
            }
            if canonical || source == .score || note.fingeringSource == "score" {
                guard (canonical || source == .score), note.finger == finger, note.fingeringSource == source.rawValue else {
                    throw failure("Input changed explicit source fingering: \(note.id)")
                }
            } else if let value = note.fingeringSource, value != "planned" {
                throw failure("Unsupported explicit fingering provenance: \(note.id)")
            }
            baselineNotes[index].hand = hand.rawValue
            baselineNotes[index].finger = finger
            baselineNotes[index].fingeringSource = source.rawValue
        }

        let times = Array(Set(original.notes.flatMap { [$0.attackStart ?? $0.time, $0.time, $0.release, $0.releaseEnd ?? $0.release] })).sorted()
        var candidate = original
        candidate.notes = baselineNotes
        var attempts: [Attempt] = []
        var moved = Set<String>()
        let groups = Dictionary(grouping: baselineNotes.filter { $0.hand == "left" }, by: \.time)
        for time in (policy == widePolicy ? groups.keys.sorted() : []) {
            let chord = groups[time]!.sorted { $0.midi < $1.midi }
            guard chord.count >= 3, let low = chord.first, let high = chord.last, high.midi - low.midi > 12 else { continue }
            var reasons: [String] = []
            if chord.contains(where: { note in
                let contact = nativeContacts[note.id]!
                return !contact.fingerings.isEmpty || isExplicit(contact.handAssignment)
                    || note.performanceHandAssignment.map(isExplicit) == true
            }) { reasons.append("explicit-hand-or-source-fingering") }
            if chord.filter({ $0.midi == high.midi }).count != 1 { reasons.append("highest-pitch-not-unique") }
            var trial = candidate.notes
            let noteIndex = trial.firstIndex { $0.id == high.id }!
            trial[noteIndex].hand = "right"
            let comparisons = times.filter { (high.attackStart ?? high.time) <= $0 && $0 < (high.releaseEnd ?? high.release) }.map { time in
                SpanComparison(before: boundary(candidate.notes, at: time, layout: layout),
                    after: boundary(trial, at: time, layout: layout))
            }
            if comparisons.contains(where: { $0.after.left.ids.count > 5 || $0.after.right.ids.count > 5 }) {
                reasons.append("more-than-five-active-contacts")
            }
            if comparisons.isEmpty || comparisons.contains(where: { $0.before.maximumSpan - $0.after.maximumSpan <= epsilon }) {
                reasons.append("maximum-span-not-strictly-lower-at-every-affected-boundary")
            }
            if reasons.isEmpty { candidate.notes = trial; moved.insert(high.id) }
            attempts.append(.init(occurrenceID: high.id, sourceID: high.sourceID, measure: high.measure,
                midi: high.midi, accepted: reasons.isEmpty, reasons: reasons, boundaries: comparisons))
        }
        for index in candidate.notes.indices {
            let id = candidate.notes[index].id
            let contact = nativeContacts[id]!
            let hand = candidate.notes[index].hand == "left" ? ScoreHand.left : .right
            candidate.notes[index].sourceHandAssignment = strokes[id]?.sourceHandAssignment ?? contact.handAssignment
            if canonical {
                candidate.notes[index].performanceHandAssignment = contact.handAssignment
                candidate.notes[index].handAssignmentReason = "native-joint-hand-fingering"
            } else if moved.contains(id) {
                candidate.notes[index].performanceHandAssignment = .init(hand: hand, provenance: .heuristic)
                candidate.notes[index].handAssignmentReason = widePolicy
            } else if let assignment = original.notes[index].performanceHandAssignment, isExplicit(assignment) {
                candidate.notes[index].performanceHandAssignment = assignment
                candidate.notes[index].handAssignmentReason = "retained-\(assignment.provenance.rawValue)-assignment"
            } else if contact.handAssignment.hand != .unknown {
                candidate.notes[index].performanceHandAssignment = contact.handAssignment
                candidate.notes[index].handAssignmentReason = "native-hand-assignment"
            } else {
                let explicitHand = contact.fingerings.contains {
                    ($0.hand == .left && hand == .left) || ($0.hand == .right && hand == .right)
                }
                candidate.notes[index].performanceHandAssignment = .init(hand: hand,
                    provenance: explicitHand ? .score : .heuristic)
                candidate.notes[index].handAssignmentReason = explicitHand ? "source-fingering-hand" : "native-staff-fallback"
            }
        }
        clearTransferMetadata(&candidate.notes)
        if initializeReleases {
            guard candidate.notes.allSatisfy({ !$0.hasExplicitMechanicalGates }) else {
                throw failure("Explicit per-note mechanical gates must not be overwritten by legacy release initialization")
            }
            try preparePhysicalReleases(&candidate, layout: layout, evidence: .keyboardInitialization)
            candidate.source.releaseInitialization = .init(
                kind: "keyboard-geometry-initialization/v1", inputPerformanceSHA256: hash(inputBytes),
                keyboardSHA256: hash(keyboardBytes), motionContract: .current,
                status: "provisional-requires-actual-wrist-endpoints",
                unmeasured: ["wrist-position", "wrist-rotation", "skin-and-continuous-motion"])
        }
        if initializeMechanicalGates { try SourceCandidate.initializeMechanicalGates(&candidate.notes) }
        let resolutions = try resolveFingers(&candidate.notes, nativeContacts: nativeContacts, layout: layout)
        let (boundaries, issues) = audit(candidate.notes, layout: layout)
        let plannerRoot = exportRecitalToolRoot.appendingPathComponent("../../Packages/HappyPianistCore/Sources/Practice")
        let plannerSources = try Dictionary(uniqueKeysWithValues: [
            "PianoFingeringPlanner.swift", "PianoJointFingeringPlanner.swift", "PianoFingeringKeyboardLayout.swift",
            "PianoFingeringKeyboardLayout+Geometry.swift", "PianoMechanicalContactTimeline.swift",
            "PianoPerformancePlanPreparation.swift", "PianoKeyContactTimeline.swift", "ScorePhysicalKeyPlan.swift",
        ].map { name in (name, hash(try Data(contentsOf: plannerRoot.appendingPathComponent(name)))) })
        let sourceEncoder = JSONEncoder()
        sourceEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let plannerHash = hash(try sourceEncoder.encode(plannerSources))
        let valid = issues.isEmpty && resolutions.allSatisfy { $0.unplannedReason == nil }
        candidate.source.handAllocation = .init(policy: policy, inputPerformanceSHA256: hash(inputBytes),
            musicXMLSHA256: hash(sourceBytes), keyboardSHA256: hash(keyboardBytes), plannerSourceSHA256: plannerHash,
            transferredOccurrenceIDs: moved.sorted(), status: "discrete-validated-motion-unvalidated")
        candidate.source.motionEvidenceInvalidation = .init(reason: initializeMechanicalGates
            ? "Independent attack/release gates initialized from retained physical timing; full mechanical occupancy was replanned. Fresh paired schema 4 events and a complete actual-surface clip are required."
            : initializeReleases
            ? "Physical releases initialized from actual key geometry after hand allocation; wrist position/rotation remain unknown and require fresh endpoints and full clip validation."
            : "Hand/fingering replanned; retained releases require fresh wrist and full clip validation.",
            previousTransferSHA256: original.source.transferGeometry?.sha256, requiresFreshWristAndClip: true)
        candidate.source.transferGeometry = nil
        let report = Report(policy: policy, inputPerformanceSHA256: hash(inputBytes), musicXMLSHA256: hash(sourceBytes),
            keyboardSHA256: hash(keyboardBytes), plannerSourceSHA256: plannerHash,
            candidateSHA256: valid ? hash(try encoder.encode(candidate)) : nil,
            status: valid ? "discrete-validated-motion-unvalidated" : "blocked",
            attempts: attempts, resolutions: resolutions, issues: issues, boundaries: boundaries,
            limitation: initializeReleases
                ? "Source onsets and pedal sound-off are unchanged. Physical releases use a provisional key-distance budget; wrist position/rotation and all actual-surface movement remain unmeasured. Fresh paired endpoints, measured re-export, fixed-point check and full motion review are required."
                : "No source note or sound timing changed. Previous wrist metadata is invalid. Scalar span and discrete occupancy do not validate skin, travel, attack/release movement or the full body.")
        return .init(piece: candidate, plan: plan, report: report, nativeContacts: nativeContacts, layout: layout,
                     measuredNotes: original.notes)
    }

    struct WristTransfer {
        let precedingIDs: Set<String>
        let fromTime: Double
        let toTime: Double
        let distance: Double
        let angle: Double
        let derivativeBound: Double
    }
    enum ReleaseEvidence {
        case keyboardInitialization
        case measuredWrists([String: WristTransfer], WristMotionContract)
    }

    private static func clearTransferMetadata(_ notes: inout [ExportNote]) {
        for index in notes.indices {
            notes[index].transferTargets = nil
            notes[index].transferKind = nil
            notes[index].transferPreparationSeconds = nil
            notes[index].transferDistanceMeters = nil
            notes[index].transferWristDistanceMeters = nil
            notes[index].transferWristAngleRadians = nil
            notes[index].transferDerivativeBoundMeters = nil
            notes[index].transferAirSeconds = nil
        }
    }

    static func preparePhysicalReleases(_ piece: inout ExportPiece,
                                        layout: PianoFingeringKeyboardLayout,
                                        evidence: ReleaseEvidence) throws {
        guard piece.performanceSchemaVersion == nil else {
            throw failure("Canonical physical strokes must not be rewritten by legacy release preparation")
        }
        guard piece.notes.allSatisfy({ $0.attackStart == nil && $0.releaseEnd == nil }) else {
            throw failure("Explicit per-note mechanical gates must not be rewritten by legacy release preparation")
        }
        let contract: WristMotionContract
        let wristTransfers: [String: WristTransfer]?
        switch evidence {
        case .keyboardInitialization:
            contract = .current
            wristTransfers = nil
        case let .measuredWrists(transfers, measuredContract):
            contract = measuredContract
            wristTransfers = transfers
        }
        let measuredNotes = piece.notes
        let measuredByID = Dictionary(uniqueKeysWithValues: measuredNotes.map { ($0.id, $0) })
        clearTransferMetadata(&piece.notes)
        for index in piece.notes.indices {
            piece.notes[index].release = piece.notes[index].nativeRelease + piece.leadInSeconds
            piece.notes[index].physicalRelease = piece.notes[index].release
            piece.notes[index].duration = piece.notes[index].release - piece.notes[index].time
            piece.notes[index].releaseSource = piece.notes[index].timingProvenance?.contains { $0.kind == .performanceOffset } == true
                ? "musicxml-performance-offset" : "native-transport"
            piece.notes[index].releaseIssue = nil
            piece.notes[index].presentationIssue = nil
        }
        for index in piece.notes.indices {
            let note = piece.notes[index], measuredNote = measuredNotes[index]
            guard let key = layout.key(forMIDINote: note.midi) else {
                throw failure("Missing physical key: \(note.id)")
            }
            let future = piece.notes.filter {
                $0.time > note.time + epsilon && ($0.hand == note.hand || $0.midi == note.midi)
            }
            guard let nextTime = future.first?.time else { continue }
            let targets = future.filter { abs($0.time - nextTime) < epsilon }
            let distinctFingersAndKeys = note.finger != nil && targets.allSatisfy {
                $0.midi != note.midi && $0.hand == note.hand && $0.finger != nil && $0.finger != note.finger
            }
            let keyDistance = targets.compactMap { layout.key(forMIDINote: $0.midi)?.localX }
                .map { abs($0 - key.localX) }.max() ?? 0
            let peakScale = contract.quinticPeakFactor * contract.maximumPlaybackRate
            if let wristTransfers, distinctFingersAndKeys {
                var seenTimes = Set<Double>()
                let relevant = future.filter { $0.hand == note.hand }.compactMap { wristTransfers[$0.id] }.filter {
                    $0.fromTime >= note.time - epsilon
                        && ($0.toTime - 0.035 <= measuredNote.release + 0.045 + epsilon || abs($0.toTime - nextTime) < epsilon)
                        && seenTimes.insert($0.toTime).inserted
                }
                let noResourceConflict = future.allSatisfy {
                    ($0.midi != note.midi && ($0.hand != note.hand || $0.finger != note.finger))
                        || measuredNote.release + 0.045 <= $0.time - 0.035 + epsilon
                }
                let canRetain = noResourceConflict && !relevant.isEmpty && relevant.allSatisfy { transfer in
                    let commonWrist = transfer.distance <= contract.commonWristPositionToleranceMeters
                        && transfer.angle <= contract.commonWristRotationToleranceRadians
                    let required = max(transfer.distance / 1.2,
                        peakScale * transfer.distance / contract.maximumLinearMetersPerSecond,
                        peakScale * transfer.angle / contract.maximumAngularRadiansPerSecond)
                    // v2 has already rejected foreign mechanical contacts at both phases.
                    // A tiny up-to-up move still cannot consume the preceding reverse-release window.
                    let previousRelease = transfer.precedingIDs.compactMap { measuredByID[$0]?.release }.max()!
                    let available = transfer.toTime - 0.035 - (previousRelease + 0.045)
                    return commonWrist && required <= available + epsilon
                }
                if canRetain {
                    // Preserve the measured release only; this is not support for a cross-group held stroke.
                    piece.notes[index].release = measuredNote.release
                    piece.notes[index].physicalRelease = measuredNote.release
                    piece.notes[index].duration = measuredNote.release - note.time
                    piece.notes[index].releaseSource = measuredNote.releaseSource
                    piece.notes[index].transferKind = "measured-contact-retention"
                    piece.notes[index].transferTargets = future.filter { seenTimes.contains($0.time) && $0.hand == note.hand }.map(\.id)
                    piece.notes[index].transferDistanceMeters = relevant.map(\.distance).max()
                    piece.notes[index].transferWristDistanceMeters = relevant.map(\.distance).max()
                    piece.notes[index].transferWristAngleRadians = relevant.map(\.angle).max()
                    piece.notes[index].transferDerivativeBoundMeters = relevant.map(\.distance).max()
                    piece.notes[index].transferAirSeconds = relevant.map {
                        max($0.distance / 1.2, peakScale * $0.distance / contract.maximumLinearMetersPerSecond,
                            peakScale * $0.angle / contract.maximumAngularRadiansPerSecond)
                    }.max()
                    continue
                }
            }
            let wristDistance: Double?, wristAngle: Double?, derivativeBound: Double
            if let wristTransfers, targets.contains(where: { $0.hand == note.hand }) {
                let ownTargets = targets.filter { $0.hand == note.hand }
                let measured = ownTargets.compactMap { target -> WristTransfer? in
                    guard let transfer = wristTransfers[target.id],
                          transfer.precedingIDs.contains(note.id) else { return nil }
                    return transfer
                }
                guard measured.count == ownTargets.count, !measured.isEmpty else {
                    throw failure("Missing actual wrist transition for the measured occurrence: \(note.id)")
                }
                wristDistance = measured.map(\.distance).max()
                wristAngle = measured.map(\.angle).max()
                derivativeBound = measured.map(\.derivativeBound).max()!
            } else {
                // Unknown wrists remain nil. A different-hand repeat only constrains this key's reset.
                wristDistance = nil
                wristAngle = nil
                let lift = min(0.028, 0.15 * keyDistance)
                derivativeBound = hypot(keyDistance, Double.pi * lift)
            }
            let distance = max(keyDistance, wristDistance ?? 0)
            var air = max(0.045 + distance / 1.2,
                peakScale * derivativeBound / contract.maximumLinearMetersPerSecond)
            if let wristAngle {
                air = max(air, peakScale * wristAngle / contract.maximumAngularRadiansPerSecond)
            }
            let preparation = 0.045 + 0.035 + air
            piece.notes[index].transferTargets = targets.map(\.id)
            piece.notes[index].transferPreparationSeconds = preparation
            piece.notes[index].transferDistanceMeters = distance
            piece.notes[index].transferWristDistanceMeters = wristDistance
            piece.notes[index].transferWristAngleRadians = wristAngle
            piece.notes[index].transferDerivativeBoundMeters = derivativeBound
            piece.notes[index].transferAirSeconds = air
            let proposed = nextTime - preparation
            guard proposed < note.release - epsilon else { continue }
            let sufficientContact = proposed >= note.time + 0.035
            let sustained = (piece.pedals.last { $0.time <= proposed }?.value ?? 0) >= 0.5
                && !piece.pedals.contains(where: {
                    $0.time > proposed && $0.time < note.nativeRelease + piece.leadInSeconds && $0.value < 0.5
                })
            if wristTransfers == nil, distinctFingersAndKeys, !sufficientContact || !sustained {
                // A key-to-key distance does not prove that different fingers require a whole-hand flight.
                // Keep the source contacts for native replanning and actual endpoint/continuous review.
                piece.notes[index].transferKind = "unmeasured-finger-transition"
                piece.notes[index].transferPreparationSeconds = nil
                piece.notes[index].transferDistanceMeters = nil
                piece.notes[index].transferDerivativeBoundMeters = nil
                piece.notes[index].transferAirSeconds = nil
                continue
            }
            guard sufficientContact else {
                throw failure("Insufficient physical contact window: \(note.id)")
            }
            guard sustained else {
                throw failure("Earlier physical release lacks continuous sustain: \(note.id)")
            }
            piece.notes[index].release = proposed
            piece.notes[index].physicalRelease = proposed
            piece.notes[index].duration = proposed - note.time
            piece.notes[index].releaseSource = "pedal-assisted-hand-transfer"
        }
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
        if piece.performanceSchemaVersion == nil {
            guard plan.physicalKeyPlan == nil, piece.logicalNotes == nil,
                  piece.source.physicalKeyPlanSchemaVersion == nil,
                  piece.source.interpretationProfile == nil || piece.source.interpretationProfile == MusicXMLInterpretationProfile.generic.id,
                  piece.notes.allSatisfy({ $0.attackEventID == nil && $0.attackEventIDs == nil && $0.owners == nil
                    && $0.handSourceEventID == nil && $0.rearmForEventID == nil && $0.physicalProvenance == nil
                    && $0.writtenOnTick != nil && $0.writtenOffTick != nil
                    && $0.timingProvenance != nil && $0.velocityResolution != nil }) else {
                throw failure("Legacy performance must retain its logical note facts and cannot consume a canonical physical plan")
            }
            return
        }
        guard piece.performanceSchemaVersion == 2, let physical = plan.physicalKeyPlan,
              physical.schemaVersion == 3, piece.source.physicalKeyPlanSchemaVersion == physical.schemaVersion,
              physical.interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id,
              piece.source.interpretationProfile == physical.interpretationProfileID,
              physical.issues.isEmpty, plan.physicalKeyValidationIssues.isEmpty,
              physical.planning?.configuration == piece.source.jointPlanning,
              physical.planning != nil, physical.strokes.allSatisfy({ $0.performance != nil }),
              piece.logicalNotes == plan.noteEvents.map(ExportLogicalNote.init),
              piece.notes.allSatisfy({ $0.hasExplicitMechanicalGates && $0.validMechanicalGates
                && $0.writtenOnTick == nil && $0.writtenOffTick == nil && $0.writtenPitch == nil
                && $0.timingProvenance == nil && $0.velocityResolution == nil }) else {
            throw failure("Performance schema 2 requires the complete canonical physical plan and unchanged logical notes")
        }
    }

    static func validateMechanicalSourceTiming(_ prepared: PreparedPractice,
                                               timeline: AutoplayPerformanceTimeline) throws {
        if MusicXMLRealisticPlaybackDefaults.performanceTimingEnabled,
           let conflict = prepared.scoreContext.preparedScore.notes.first(where: {
               $0.startsTie && $0.releaseTicks != nil
           }) {
            throw failure("R1 mechanical candidate has conflicting source timing: explicit release on a tie-start \(conflict.performedID?.description ?? "unknown occurrence"); resolve the intended performance before export")
        }
        let plan = prepared.performancePlan
        if let physical = plan.physicalKeyPlan {
            guard physical.schemaVersion == 3,
                  physical.interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id,
                  physical.issues.isEmpty, plan.physicalKeyValidationIssues.isEmpty else {
                throw failure("Native physical ownership plan has unresolved validation issues")
            }
        }
        let expected = plan.physicalKeyPlan?.strokes.map {
            (id: $0.id.description, midi: $0.midiNote, velocity: $0.velocity, on: $0.onTick, off: $0.physicalReleaseTick)
        } ?? plan.noteEvents.map {
            (id: $0.id.description, midi: $0.midiNote, velocity: $0.velocity, on: $0.performedOnTick, off: $0.performedOffTick)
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

    static func planFingers(_ notes: [ExportNote],
                                    nativeContacts: [String: PianoKeyContactTimeline.Contact],
                                    layout: PianoFingeringKeyboardLayout,
                                    resolvedHands: Bool) throws -> PianoFingeringPlanner.Plan {
        if nativeContacts.values.contains(where: { $0.performance != nil }) {
            return .init(results: try notes.map { note in
                guard let contact = nativeContacts[note.id], let performance = contact.performance,
                      note.hand == contact.hand.rawValue,
                      note.attackStart == performance.mechanicalGate.attackStart,
                      note.releaseEnd == performance.mechanicalGate.releaseEnd else {
                    throw failure("Selected Core hand/finger/gate cannot be reinterpreted in the exporter: " + note.id)
                }
                return .init(occurrenceID: note.id, resolution: .planned(hand: contact.hand,
                    finger: performance.finger, source: performance.fingeringSource))
            })
        }
        let contacts = PianoKeyContactTimeline(contacts: notes.map { note in
            let source = nativeContacts[note.id]!
            let assignment = note.performanceHandAssignment.flatMap {
                resolvedHands || isExplicit($0) ? $0 : nil
            } ?? source.handAssignment
            return .init(occurrenceID: note.id, midiNote: note.midi, staff: note.staff,
                handAssignment: assignment, fingerings: source.fingerings, velocity: source.velocity,
                guideID: source.guideID, stepIndex: source.stepIndex, carriedIn: source.carriedIn,
                timing: .scheduled(onsetSeconds: note.attackStart ?? note.time,
                    releaseSeconds: note.releaseEnd ?? note.release))
        })
        return try PianoFingeringPlanner().plan(contacts: contacts, keyboardLayout: layout)
    }

    static func resolveFingers(_ notes: inout [ExportNote],
                               nativeContacts: [String: PianoKeyContactTimeline.Contact],
                               layout: PianoFingeringKeyboardLayout) throws -> [Resolution] {
        let fingers = try planFingers(notes, nativeContacts: nativeContacts, layout: layout, resolvedHands: true)
        var resolutions: [Resolution] = []
        for index in notes.indices {
            let id = notes[index].id
            switch fingers.result(forOccurrenceID: id)?.resolution {
            case let .planned(hand, finger, source):
                guard notes[index].performanceHandAssignment?.hand == hand else {
                    throw failure("Planner changed the selected actual hand: \(id)")
                }
                notes[index].hand = hand.rawValue
                notes[index].finger = finger
                notes[index].fingeringSource = source.rawValue
                notes[index].unplannedReason = nil
                resolutions.append(.init(occurrenceID: id, hand: hand.rawValue, finger: finger,
                    source: source.rawValue, unplannedReason: nil))
            case let .unplanned(reason):
                notes[index].finger = nil
                notes[index].fingeringSource = nil
                notes[index].unplannedReason = reason.rawValue
                resolutions.append(.init(occurrenceID: id, hand: nil, finger: nil, source: nil,
                    unplannedReason: reason.rawValue))
            case nil:
                throw failure("Missing native planner resolution: \(id)")
            }
        }
        return resolutions
    }

    static func audit(_ notes: [ExportNote], layout: PianoFingeringKeyboardLayout) -> ([Boundary], [Issue]) {
        let times = Array(Set(notes.flatMap { [$0.attackStart ?? $0.time, $0.time, $0.release, $0.releaseEnd ?? $0.release] })).sorted()
        let boundaries = times.dropLast().map { boundary(notes, at: $0, layout: layout) }
        var issues: [Issue] = []
        for state in boundaries {
            for (hand, value) in [("left", state.left), ("right", state.right)] {
                func issue(_ reason: String) {
                    issues.append(.init(time: state.time, hand: hand, reason: reason, occurrenceIDs: value.ids))
                }
                let assigned = value.fingers.compactMap { $0 }
                if assigned.count != value.ids.count { issue("unplanned-active-contact") }
                if assigned.contains(where: { !(1...5).contains($0) }) { issue("invalid-finger") }
                if Set(assigned).count != assigned.count { issue("active-finger-conflict") }
                if value.ids.count > 5 { issue("too-many-active-contacts") }
                if Set(value.midis).count != value.midis.count { issue("overlapping-key-occurrences") }
                if value.spanMeters > 0.2 + epsilon { issue("active-span-exceeded") }
                let attacks = notes.filter { $0.hand == hand && $0.time == state.time }.sorted { $0.midi < $1.midi }
                let attackFingers = attacks.compactMap(\.finger)
                if zip(attackFingers, attackFingers.dropFirst()).contains(where: { a, b in hand == "left" ? a <= b : a >= b }) {
                    issue("crossed-simultaneous-new-fingers")
                }
            }
        }
        for (index, next) in notes.enumerated() {
            for previous in notes.prefix(index) where next.mechanicalStart < previous.mechanicalEnd
                - (next.hasExplicitMechanicalGates && previous.hasExplicitMechanicalGates ? 0 : epsilon) {
                if previous.midi == next.midi {
                    issues.append(.init(time: next.mechanicalStart, hand: next.hand,
                        reason: "mechanical-key-turnover-overlap", occurrenceIDs: [previous.id, next.id]))
                }
                if previous.hand == next.hand, let finger = previous.finger, finger == next.finger {
                    issues.append(.init(time: next.mechanicalStart, hand: next.hand,
                        reason: "mechanical-finger-turnover-overlap", occurrenceIDs: [previous.id, next.id]))
                }
            }
            if next.hasExplicitMechanicalGates {
                for previous in notes.prefix(index) where previous.hand == next.hand
                    && previous.finger == next.finger && previous.midi != next.midi
                    && abs(next.mechanicalStart - previous.mechanicalEnd) <= epsilon {
                    issues.append(.init(time: next.mechanicalStart, hand: next.hand,
                        reason: "zero-time-finger-key-relocation", occurrenceIDs: [previous.id, next.id]))
                }
            }
        }
        return (boundaries, issues)
    }

    private static func boundary(_ notes: [ExportNote], at time: Double,
                                 layout: PianoFingeringKeyboardLayout) -> Boundary {
        func hand(_ side: String) -> HandState {
            let active = notes.filter { $0.hand == side && ($0.attackStart ?? $0.time) <= time && time < ($0.releaseEnd ?? $0.release) }
                .sorted { $0.midi != $1.midi ? $0.midi < $1.midi : $0.id < $1.id }
            let keys = active.map { layout.key(forMIDINote: $0.midi)! }
            return .init(ids: active.map(\.id), midis: active.map(\.midi), fingers: active.map(\.finger),
                heldIDs: active.filter { $0.time < time }.map(\.id),
                newIDs: active.filter { $0.time == time }.map(\.id),
                spanMeters: PianoFingeringKeyboardLayout.minimumContactSpan(of: keys)!)
        }
        return .init(time: time, left: hand("left"), right: hand("right"))
    }
    static func sameFile(_ a: URL, _ b: URL) -> Bool {
        if a.resolvingSymlinksInPath().standardizedFileURL == b.resolvingSymlinksInPath().standardizedFileURL { return true }
        guard let aID = try? a.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject,
              let bID = try? b.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject else { return false }
        return aID.isEqual(bID)
    }
    private static func isExplicit(_ assignment: ScoreHandAssignment) -> Bool {
        [.score, .user, .teacher].contains(assignment.provenance)
    }
    private static func near(_ a: Double, _ b: Double) -> Bool { a.isFinite && b.isFinite && abs(a - b) <= epsilon }
    static func hash(_ bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    static func failure(_ message: String) -> NSError {
        NSError(domain: "PerformancePreparation", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

enum HandAllocationProbe {
    static func run(_ arguments: [String]) async throws {
        let usage = "Usage: PerformanceExport --hand-allocation-probe source.musicxml frozen.json piano-geometry.json candidate.json report.json [--hand-policy native-source/v1|wide-chord-highest-note/v1] [--initialize-release] [--initialize-mechanical-gates]"
        guard arguments.count >= 5 else { throw PerformancePreparation.failure(usage) }
        var policy = PerformancePreparation.widePolicy
        var hasPolicy = false, initializeReleases = false, initializeMechanicalGates = false
        var index = 5
        while index < arguments.count {
            switch arguments[index] {
            case "--hand-policy":
                guard !hasPolicy, index + 1 < arguments.count else { throw PerformancePreparation.failure(usage) }
                hasPolicy = true
                policy = arguments[index + 1]
                index += 2
            case "--initialize-release":
                guard !initializeReleases else { throw PerformancePreparation.failure(usage) }
                initializeReleases = true
                index += 1
            case "--initialize-mechanical-gates":
                guard !initializeMechanicalGates else { throw PerformancePreparation.failure(usage) }
                initializeMechanicalGates = true
                index += 1
            default: throw PerformancePreparation.failure(usage)
            }
        }
        let urls = arguments.prefix(5).map { URL(fileURLWithPath: $0).standardizedFileURL }
        let sourceURL = urls[0], inputURL = urls[1], keyboardURL = urls[2], outputURL = urls[3], reportURL = urls[4]
        let canonical = exportRecitalToolRoot.appendingPathComponent("src/data/satie-gymnopedie-1.json")
        let protected = Array(urls.prefix(3)) + [canonical]
        for output in [outputURL, reportURL] {
            guard protected.allSatisfy({ !PerformancePreparation.sameFile(output, $0) }) else {
                throw PerformancePreparation.failure("Candidate/report output must not replace source inputs or production performance")
            }
        }
        guard !PerformancePreparation.sameFile(outputURL, reportURL) else {
            throw PerformancePreparation.failure("Candidate and report paths must be distinct")
        }
        guard [outputURL, reportURL].allSatisfy({ !FileManager.default.fileExists(atPath: $0.path) }) else {
            throw PerformancePreparation.failure("Use new candidate/report paths; existing experiment evidence is not overwritten")
        }
        try validateMusicXMLImportCandidate(at: sourceURL)
        let snapshots = try Dictionary(uniqueKeysWithValues: urls.prefix(3).map { ($0, try Data(contentsOf: $0)) })
        let prepared = try await PerformancePreparation.prepare(sourceURL: sourceURL,
            sourceBytes: snapshots[sourceURL]!, inputBytes: snapshots[inputURL]!,
            keyboardBytes: snapshots[keyboardURL]!, policy: policy, initializeReleases: initializeReleases,
            initializeMechanicalGates: initializeMechanicalGates)
        guard try snapshots.allSatisfy({ try Data(contentsOf: $0.key) == $0.value }) else {
            throw PerformancePreparation.failure("An input changed during preparation; no candidate was written")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(prepared.report).write(to: reportURL, options: .atomic)
        guard prepared.valid else {
            throw PerformancePreparation.failure("Candidate failed discrete validation; inspect \(reportURL.path)")
        }
        try encoder.encode(prepared.piece).write(to: outputURL, options: .atomic)
        print("Wrote validated discrete candidate: \(prepared.piece.notes.count) notes, \(prepared.report.attempts.filter(\.accepted).count) hand transfers, \(prepared.report.boundaries.count) boundary states; fresh wrist/clip validation required.")
        print("Candidate: \(outputURL.path); report: \(reportURL.path)")
    }
}
