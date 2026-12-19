import Darwin
import RecitalAssets
import Foundation
import MusicCore
import ScorePerformance
import MusicXML
import PianoPerformance
import ScorePreparation

/// A private candidate from the same native plan, before any wrist or rendered-motion acceptance.
enum SourceCandidate {
    /// Resolve existing ancestors even when the destination has not been created.
    private static func canonicalPath(_ url: URL) throws -> String {
        var ancestor = url.standardizedFileURL
        var missing: [String] = []
        while true {
            if let canonical = ancestor.path.withCString({ realpath($0, nil) }) {
                defer { free(canonical) }
                return missing.reversed().reduce(String(cString: canonical)) { base, component in
                    (base == "/" ? base : base + "/") + component
                }
            }
            let error = errno
            let parent = ancestor.deletingLastPathComponent()
            guard error == ENOENT, parent.path != ancestor.path,
                  (try? FileManager.default.destinationOfSymbolicLink(atPath: ancestor.path)) == nil else {
                throw PerformancePreparation.failure("Cannot resolve private output path: \(url.path)")
            }
            missing.append(ancestor.lastPathComponent)
            ancestor = parent
        }
    }

    private static func isPrivateOutput(_ destination: String, repository: String) -> Bool {
        let inside = destination == repository || destination.hasPrefix(repository + "/")
        return !inside || destination.hasPrefix(repository + "/.build/")
    }

    enum Output {
        case projection, plan, performance
    }

    static func run(_ arguments: [String], mode: Output = .projection) async throws {
        let sharedOptions: Set<String> = ["--fingering-candidate", "--planning-configuration",
            "--stage-configuration", "--stage-asset-root"]
        let allowed: Set<String>
        let usage: String
        switch mode {
        case .projection:
            allowed = sharedOptions.union(["--interpretation-profile", "--keyboard-geometry"])
            usage = "--source-candidate source.musicxml private-projection.json --interpretation-profile profile"
        case .plan:
            allowed = sharedOptions.union(["--research-projection"])
            usage = "--recital-plan source.musicxml private-plan.json"
        case .performance:
            allowed = sharedOptions.union(["--research-projection", "--title", "--motion", "--damper-interpretation"])
            usage = "--recital-performance source.musicxml title.hpperformance [--title title] [--motion verified-v2.json | --damper-interpretation joint-fingering-pedal-v1]"
        }
        guard arguments.count >= (mode == .projection ? 4 : 2), arguments.count.isMultiple(of: 2) else {
            throw PerformancePreparation.failure("Usage: PerformanceExport " + usage)
        }
        let pairs = stride(from: 2, to: arguments.count, by: 2).map { (arguments[$0], arguments[$0 + 1]) }
        let keys = Set(pairs.map(\.0))
        guard keys.count == pairs.count, keys.isSubset(of: allowed) else {
            throw PerformancePreparation.failure("Invalid or duplicate recital planning option")
        }
        let options = Dictionary(uniqueKeysWithValues: pairs)
        let damperInterpretation: PianoDamperInterpretation?
        if let requested = options["--damper-interpretation"] {
            guard let mode = PianoDamperInterpretation(rawValue: requested),
                  options["--motion"] == nil, options["--research-projection"] == nil else {
                throw PerformancePreparation.failure("Choose joint-fingering-pedal-v1 without a motion or research-projection override")
            }
            damperInterpretation = mode
        } else {
            damperInterpretation = nil
        }
        let profile = MusicXMLInterpretationProfile.r1PianoReference.id
        guard mode != .projection || options["--interpretation-profile"] == profile else {
            throw PerformancePreparation.failure("Unsupported interpretation profile for a native recital candidate")
        }
        guard let candidateIndex = Int(options["--fingering-candidate"] ?? "0"),
              (0..<8).contains(candidateIndex),
              !(options["--fingering-candidate"] != nil && options["--planning-configuration"] != nil),
              !(options["--keyboard-geometry"] != nil && options["--stage-configuration"] != nil),
              options["--stage-asset-root"] == nil || options["--stage-configuration"] != nil else {
            throw PerformancePreparation.failure("Invalid recital planning option combination")
        }
        let stage = try mode != .projection ? StageSelection.archive(options: options) : StageSelection.load(options: options)
        let keyboardURL = stage?.keyboardURL ?? options["--keyboard-geometry"].map {
            URL(fileURLWithPath: $0).standardizedFileURL
        } ?? exportKeyboardGeometryURL
        let input = URL(fileURLWithPath: arguments[0]).standardizedFileURL
        let output = URL(fileURLWithPath: arguments[1]).standardizedFileURL
        let isPerformancePath = output.pathExtension.lowercased() == "hpperformance"
        guard (mode == .performance) == isPerformancePath else {
            throw PerformancePreparation.failure(".hpperformance is reserved for the recital performance file")
        }
        let title = options["--title"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let title, title.isEmpty {
            throw PerformancePreparation.failure("Recital performance title must not be empty")
        }
        let researchURL = options["--research-projection"].map { URL(fileURLWithPath: $0).standardizedFileURL }
        if researchURL?.pathExtension.lowercased() == "hpperformance" {
            throw PerformancePreparation.failure(".hpperformance is reserved for the recital performance file")
        }
        let outputs = [output] + [researchURL].compactMap { $0 }
        let destinations = try outputs.map(canonicalPath)
        let repository = try canonicalPath(exportRepositoryRoot)
        guard destinations.allSatisfy({ isPrivateOutput($0, repository: repository) }),
              destinations.count == 1 || (destinations[0] != destinations[1]
            && !destinations[0].hasPrefix(destinations[1] + "/")
            && !destinations[1].hasPrefix(destinations[0] + "/")),
              outputs.allSatisfy({ !FileManager.default.fileExists(atPath: $0.path)
                  && !PerformancePreparation.sameFile(input, $0) }) else {
            throw PerformancePreparation.failure("Use new, distinct private output paths outside the repository or within its .build directory; no source or production file may be replaced")
        }
        let keyboardBytes = try Data(contentsOf: keyboardURL)
        let configurationURL = options["--planning-configuration"].map {
            URL(fileURLWithPath: $0).standardizedFileURL
        }
        let configurationBytes = try configurationURL.map { try Data(contentsOf: $0) }
        let baseConfiguration = try configurationBytes.map {
            try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self, from: $0)
        } ?? PianoPerformancePlanningConfiguration(keyboardSHA256: PerformancePreparation.hash(keyboardBytes),
            candidateIndex: candidateIndex)
        let configuration = damperInterpretation == nil ? baseConfiguration : baseConfiguration.couplingFingeringAndDamper()
        guard configuration.isValid, configuration.keyboardSHA256 == PerformancePreparation.hash(keyboardBytes),
              configuration.couplesFingeringAndDamper == (damperInterpretation != nil) else {
            throw PerformancePreparation.failure("Planning configuration does not identify the supplied keyboard and current mechanical constraints")
        }
        let planning = try PianoPerformancePlanningRequest(configuration: configuration, keyboardGeometryBytes: keyboardBytes)
        let (prepared, bridges) = try await prepareExportSource(at: input, pianoPerformancePlanning: planning)
        let plan = prepared.performancePlan
        guard let physical = plan.physicalKeyPlan, physical.planning != nil, !physical.strokes.isEmpty else {
            throw PerformancePreparation.failure("R1 candidate is missing the native physical ownership and joint performance decisions")
        }
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        try PerformancePreparation.validateMechanicalSourceTiming(prepared, timeline: timeline)
        var predictedDamperEventCount: Int?
        if damperInterpretation == .jointFingeringV1 {
            predictedDamperEventCount = prepared.coupledDamperEvents(bridges: bridges, leadInSeconds: configuration.leadInSeconds).count
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let sourceBytes = prepared.scoreContext.sourceScore.source?.originalData else {
            throw PerformancePreparation.failure("Prepared source does not retain its original MusicXML input identity")
        }
        let planBytes = try encoder.encode(plan)
        let planHash = PerformancePreparation.hash(planBytes)
        let researchBytes = mode == .projection || researchURL != nil
            ? try researchProjection(prepared: prepared, input: input, timeline: timeline, tempo: tempo,
                layout: planning.keyboardLayout, keyboardBytes: keyboardBytes, sourceBytes: sourceBytes,
                planHash: planHash, encoder: encoder)
            : nil
        let performanceBytes: Data?
        if mode == .performance {
            guard let stage else { throw PerformancePreparation.failure("A recital performance requires the selected stage") }
            let score = prepared.scoreContext.sourceScore
            let sourceTitle = [score.movementTitle, score.workTitle]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            let motion = try options["--motion"].map {
                try RecitalPerformanceFile.readMotion(at: URL(fileURLWithPath: $0),
                    score: prepared.identity.scoreRevision, plan: planHash,
                    physicalConfiguration: stage.configuration.physicalIdentity)
            }
            performanceBytes = try RecitalPerformanceFile.encode(
                title: title ?? sourceTitle ?? input.deletingPathExtension().lastPathComponent,
                plan: planBytes, motion: motion, damperInterpretation: damperInterpretation, using: encoder)
        } else {
            performanceBytes = nil
        }
        guard try Data(contentsOf: input) == sourceBytes,
              try Data(contentsOf: keyboardURL) == keyboardBytes,
              try configurationURL.map({ try Data(contentsOf: $0) }) == configurationBytes else {
            throw PerformancePreparation.failure("Source or geometry changed during preparation; no candidate written")
        }
        try stage?.verifyUnchanged()
        if mode != .projection {
            if let researchURL, let researchBytes {
                try write(researchBytes, to: researchURL)
            }
            try write(performanceBytes ?? planBytes, to: output)
            stage?.printReceipt()
            let kind = mode == .performance ? "recital performance file" : "native plan"
            print("Wrote the \(kind): \(plan.noteEvents.count) logical notes; not motion or performance acceptance.")
            print("Source SHA256: \(PerformancePreparation.hash(sourceBytes)); plan SHA256: \(planHash)")
            if let predictedDamperEventCount {
                print("Damper prediction: \(predictedDamperEventCount / 2) release-bounded intervals; original score and key timing unchanged.")
            }
        } else if let researchBytes {
            try write(researchBytes, to: output)
            stage?.printReceipt()
            print("Wrote private native candidate: \(plan.noteEvents.count) logical notes, \(physical.strokes.count) physical attacks, \(prepared.measureSpans.count) measures; fresh motion evidence required.")
        }
    }

    private static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .withoutOverwriting)
    }

    private static func researchProjection(prepared: PreparedScorePerformance, input: URL,
                                           timeline: ScorePerformanceTimeline, tempo: ScoreTempoMap,
                                           layout: PianoFingeringKeyboardLayout, keyboardBytes: Data,
                                           sourceBytes: Data, planHash: String, encoder: JSONEncoder) throws -> Data {
        let plan = prepared.performancePlan
        guard let physical = plan.physicalKeyPlan, let selected = physical.planning else {
            throw PerformancePreparation.failure("R1 candidate is missing the native physical ownership and joint performance decisions")
        }
        let leadIn = selected.configuration.leadInSeconds
        let profile = physical.interpretationProfileID
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
        let native = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        let nativeContacts = Dictionary(uniqueKeysWithValues: native.contacts.map { ($0.occurrenceID, $0) })
        let logicalByID = Dictionary(uniqueKeysWithValues: plan.noteEvents.map { ($0.id, $0) })
        guard !physical.strokes.isEmpty, nativeContacts.count == physical.strokes.count else {
            throw PerformancePreparation.failure("The source does not have one complete native contact per physical attack")
        }
        let pedals = timeline.events.compactMap { event -> ExportPedal? in
            guard case let .controlChange(controller, value) = event.kind, controller == 64,
                  let time = schedule.timeSeconds(forEventID: event.id) else { return nil }
            return .init(time: time + leadIn, value: Double(value) / 127, sourceID: event.sourceEventID)
        }
        let lastNativeRelease = native.contacts.compactMap(\.releaseSeconds).max() ?? 0
        let notes = try physical.strokes.map { stroke -> ExportNote in
            guard let event = logicalByID[stroke.id], let performance = stroke.performance,
                  let contact = nativeContacts[stroke.id.description], let onset = contact.onsetSeconds,
                  let release = contact.releaseSeconds, release > onset else {
                throw PerformancePreparation.failure("Missing native source, selected performance or positive timing for \(stroke.id.description)")
            }
            let physicalRelease = release + leadIn
            let soundOff = PerformancePreparation.pedalSoundOff(release: physicalRelease, pedals: pedals,
                finalRelease: lastNativeRelease + leadIn)
            return ExportNote(id: event.id.description, occurrenceID: event.id.description,
                sourceID: event.sourceNoteID.description, midi: event.midiNote, time: onset + leadIn,
                nativeTime: onset, duration: release - onset, nativeRelease: release, release: physicalRelease,
                physicalRelease: physicalRelease, releaseSource: "native-physical-key-plan", soundOff: soundOff,
                velocity: Double(event.velocity) / 127, hand: contact.handAssignment.hand.rawValue,
                measure: event.sourceNoteID.sourceMeasureNumberToken.flatMap(Int.init) ?? event.sourceNoteID.sourceMeasureIndex,
                staff: event.staff, voice: event.voice, tick: stroke.onTick, offTick: stroke.physicalReleaseTick,
                finger: performance.finger, fingeringSource: performance.fingeringSource.rawValue,
                sourceHandAssignment: stroke.sourceHandAssignment, performanceHandAssignment: contact.handAssignment,
                handAssignmentReason: "native-joint-hand-fingering", attackStart: performance.mechanicalGate.attackStart,
                releaseEnd: performance.mechanicalGate.releaseEnd, attackEventID: stroke.id.description,
                attackEventIDs: stroke.attackEventIDs.map(\.description),
                owners: stroke.owners.map { .init(noteEventID: $0.noteEventID.description, startTick: $0.startTick, endTick: $0.endTick) },
                handSourceEventID: stroke.handSourceEventID.description, rearmForEventID: stroke.rearmForEventID?.description,
                physicalProvenance: stroke.provenance)
        }.sorted { $0.time != $1.time ? $0.time < $1.time : $0.id < $1.id }
        let tempos = plan.tempoEvents.map { event in
            ExportTempo(time: schedule.timeSeconds(atTick: event.tick, tickToSeconds: tempo.timeSeconds(atTick:)) + leadIn,
                bpm: event.quarterBPM,
                endTime: event.endTick.map { schedule.timeSeconds(atTick: $0, tickToSeconds: tempo.timeSeconds(atTick:)) + leadIn },
                endBPM: event.endQuarterBPM)
        }
        let measures = try prepared.measureSpans.enumerated().map { index, span -> ExportMeasure in
            guard let meter = prepared.attributeTimeline?.timeSignature(atTick: span.startTick, partID: span.partID),
                  meter.beats > 0, meter.beatType > 0 else {
                throw PerformancePreparation.failure("Source candidate needs an explicit supported meter for every measure")
            }
            return .init(number: span.sourceMeasureNumberToken.flatMap(Int.init) ?? span.sourceMeasureIndex,
                index: index, occurrence: span.occurrenceIndex,
                time: schedule.timeSeconds(atTick: span.startTick, tickToSeconds: tempo.timeSeconds(atTick:)) + leadIn,
                end: schedule.timeSeconds(atTick: span.endTick, tickToSeconds: tempo.timeSeconds(atTick:)) + leadIn,
                beats: meter.beats, beatType: meter.beatType)
        }
        let controllerTimes = plan.controllerEvents.map {
            schedule.timeSeconds(atTick: $0.tick, tickToSeconds: tempo.timeSeconds(atTick:)) + leadIn
        }
        let musicalEnds = measures.map(\.end) + controllerTimes
            + tempos.flatMap { [$0.time, $0.endTime ?? $0.time] }
        let lastTime = (notes.flatMap { [$0.soundOff, $0.releaseEnd] } + musicalEnds).max() ?? leadIn
        let sourceScore = prepared.scoreContext.sourceScore
        let title = sourceScore.movementTitle ?? sourceScore.workTitle ?? input.deletingPathExtension().lastPathComponent
        let piece = ExportPiece(id: "local-" + String(prepared.identity.scoreRevision.prefix(16)), title: title,
            subtitle: "Local R1 candidate · performance acceptance pending", composer: sourceScore.composers.joined(separator: ", "),
            bpm: plan.tempoEvents.first?.quarterBPM ?? 120, key: "", leadInSeconds: leadIn,
            duration: lastTime + 1, notes: notes, pedals: pedals, tempos: tempos, measures: measures,
            source: .init(url: input.absoluteString, scoreURL: input.absoluteString,
                license: "Local score; redistribution permission not recorded", edition: "Local source",
                changes: "Native profile \(profile); written facts retained. Mechanical preferences 35 ms attack / 45 ms release share a positive same-key rearm window when needed; actual motion remains unvalidated.",
                sha256: prepared.identity.scoreRevision, nativePlanID: plan.id.rawValue, planSHA256: planHash,
                order: plan.order.applied.rawValue,
                approximations: plan.approximations.map(\.reason), unplannedFingerings: [:],
                presentationIssues: [:], releaseIssues: [:], interpretationProfile: profile,
                physicalKeyPlanSchemaVersion: physical.schemaVersion,
                jointPlanning: selected.configuration),
            performanceSchemaVersion: 2, logicalNotes: plan.noteEvents.map(ExportLogicalNote.init))
        let issues = PerformancePreparation.audit(piece.notes, layout: layout)
        guard issues.isEmpty else {
            throw PerformancePreparation.failure("Mechanical candidate failed discrete validation: \(issues.map(\.reason).joined(separator: ", "))")
        }
        return try encoder.encode(PerformancePreparation.record(
            piece, encoder: encoder, sourceBytes: sourceBytes, keyboardBytes: keyboardBytes))
    }

    static func validateSourceTimingSupport(in score: MusicXMLScore) throws {
        try Task.checkCancellation()
        guard !score.notes.contains(where: { note in note.ties.contains(where: \.hasTimeOnly) }) else {
            throw PerformancePreparation.failure("R1 mechanical candidate cannot represent MusicXML tie time-only; resolve this unsupported source condition before export")
        }
    }


}
