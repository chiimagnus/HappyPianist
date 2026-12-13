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

    private static func isPrivateOutput(_ output: URL) throws -> Bool {
        let destination = try canonicalPath(output)
        let repository = try canonicalPath(exportRepositoryRoot)
        let inside = destination == repository || destination.hasPrefix(repository + "/")
        return !inside || destination.hasPrefix(repository + "/.build/")
    }

    static func run(_ arguments: [String]) async throws {
        guard arguments.count >= 4, arguments.count <= 14, arguments.count.isMultiple(of: 2) else {
            throw PerformancePreparation.failure("Usage: PerformanceExport --source-candidate source.musicxml private-candidate.json --interpretation-profile profile [--keyboard-geometry keyboard.json | --stage-configuration stage.json [--stage-asset-root root]] [--fingering-candidate 0...7 | --planning-configuration configuration.json]")
        }
        let pairs = stride(from: 2, to: arguments.count, by: 2).map { (arguments[$0], arguments[$0 + 1]) }
        guard Set(pairs.map(\.0)).count == pairs.count,
              Set(pairs.map(\.0)).isSubset(of: Set(["--interpretation-profile", "--keyboard-geometry", "--fingering-candidate", "--planning-configuration", "--stage-configuration", "--stage-asset-root"])),
              let profile = pairs.first(where: { $0.0 == "--interpretation-profile" })?.1,
              let candidateIndex = Int(pairs.first(where: { $0.0 == "--fingering-candidate" })?.1 ?? "0"),
              candidateIndex >= 0, candidateIndex < 8,
              !(pairs.contains(where: { $0.0 == "--fingering-candidate" })
                  && pairs.contains(where: { $0.0 == "--planning-configuration" })),
              !(pairs.contains(where: { $0.0 == "--keyboard-geometry" })
                  && pairs.contains(where: { $0.0 == "--stage-configuration" })),
              !pairs.contains(where: { $0.0 == "--stage-asset-root" })
                  || pairs.contains(where: { $0.0 == "--stage-configuration" }) else {
            throw PerformancePreparation.failure("Invalid or duplicate source-candidate planning option")
        }
        guard profile == MusicXMLInterpretationProfile.r1PianoReference.id else {
            throw PerformancePreparation.failure("Unsupported interpretation profile for a native recital candidate")
        }
        let stage = try StageSelection.load(options: Dictionary(uniqueKeysWithValues: pairs))
        let keyboardURL = stage?.keyboardURL ?? pairs.first(where: { $0.0 == "--keyboard-geometry" }).map {
            URL(fileURLWithPath: $0.1).standardizedFileURL
        } ?? exportKeyboardGeometryURL
        let input = URL(fileURLWithPath: arguments[0]).standardizedFileURL
        let output = URL(fileURLWithPath: arguments[1]).standardizedFileURL
        guard !PerformancePreparation.sameFile(input, output),
              !FileManager.default.fileExists(atPath: output.path),
              try isPrivateOutput(output) else {
            throw PerformancePreparation.failure("Use a new private candidate path outside the repository or within its .build directory; no source or production file may be replaced")
        }
        let keyboardBytes = try Data(contentsOf: keyboardURL)
        let layout = try exportKeyboardLayout(from: keyboardBytes)
        let configurationURL = pairs.first(where: { $0.0 == "--planning-configuration" }).map {
            URL(fileURLWithPath: $0.1).standardizedFileURL
        }
        let configurationBytes = try configurationURL.map { try Data(contentsOf: $0) }
        let configuration = try configurationBytes.map {
            try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self, from: $0)
        } ?? PianoPerformancePlanningConfiguration(keyboardSHA256: PerformancePreparation.hash(keyboardBytes),
            candidateIndex: candidateIndex)
        guard configuration.isValid, configuration.keyboardSHA256 == PerformancePreparation.hash(keyboardBytes) else {
            throw PerformancePreparation.failure("Planning configuration does not identify the supplied keyboard and current mechanical constraints")
        }
        let leadIn = configuration.leadInSeconds
        let planning = PianoPerformancePlanningRequest(configuration: configuration, keyboardLayout: layout)
        let prepared = try await prepareExportSource(at: input, pianoPerformancePlanning: planning)
        let plan = prepared.performancePlan
        guard let physical = plan.physicalKeyPlan, let selected = physical.planning else {
            throw PerformancePreparation.failure("R1 candidate is missing the native physical ownership and joint performance decisions")
        }
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        try PerformancePreparation.validateMechanicalSourceTiming(prepared, timeline: timeline)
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
                sha256: prepared.identity.scoreRevision, nativePlanID: plan.id.rawValue, order: plan.order.applied.rawValue,
                approximations: plan.approximations.map(\.reason), unplannedFingerings: [:],
                presentationIssues: [:], releaseIssues: [:], interpretationProfile: profile,
                physicalKeyPlanSchemaVersion: physical.schemaVersion,
                jointPlanning: selected.configuration),
            performanceSchemaVersion: 2, logicalNotes: plan.noteEvents.map(ExportLogicalNote.init))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let checked = try await PerformancePreparation.prepare(sourceURL: input,
            inputBytes: encoder.encode(piece), keyboardBytes: keyboardBytes,
            preparedSource: prepared)
        guard checked.valid else {
            throw PerformancePreparation.failure("Mechanical candidate failed discrete validation: \(checked.issues.map(\.reason).joined(separator: ", "))")
        }
        guard try Data(contentsOf: input) == checked.sourceBytes,
              try Data(contentsOf: keyboardURL) == keyboardBytes,
              try configurationURL.map({ try Data(contentsOf: $0) }) == configurationBytes else {
            throw PerformancePreparation.failure("Source or geometry changed during preparation; no candidate written")
        }
        try stage?.verifyUnchanged()
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(checked.piece).write(to: output, options: .withoutOverwriting)
        stage?.printReceipt()
        print("Wrote private native candidate: \(plan.noteEvents.count) logical notes, \(notes.count) physical attacks, \(measures.count) measures; fresh paired mechanical events and full motion acceptance required.")
    }

    /// Serializes the existing native plan for an archive; does not accept or replace its motion.
    static func exportRecitalPlan(_ arguments: [String]) async throws {
        guard [4, 6, 8].contains(arguments.count) else {
            throw PerformancePreparation.failure("Usage: PerformanceExport --recital-plan source.musicxml performance.json keyboard.json private-plan.json [--stage-configuration stage.json [--stage-asset-root root]]")
        }
        let pairs = stride(from: 4, to: arguments.count, by: 2).map { (arguments[$0], arguments[$0 + 1]) }
        guard Set(pairs.map(\.0)).count == pairs.count,
              Set(pairs.map(\.0)).isSubset(of: Set(["--stage-configuration", "--stage-asset-root"])),
              pairs.isEmpty || pairs.contains(where: { $0.0 == "--stage-configuration" }) else {
            throw PerformancePreparation.failure("Invalid or duplicate recital stage option")
        }
        let stage = try StageSelection.load(options: Dictionary(uniqueKeysWithValues: pairs))
        let urls = arguments.prefix(4).map { URL(fileURLWithPath: $0).standardizedFileURL }
        let inputs = Array(urls.prefix(3)), output = urls[3]
        guard inputs.allSatisfy({ !PerformancePreparation.sameFile($0, output) }),
              !FileManager.default.fileExists(atPath: output.path),
              try isPrivateOutput(output) else {
            throw PerformancePreparation.failure("Use a new private plan path outside the repository or within its .build directory; no input or product source may be replaced")
        }
        let performanceBytes = try Data(contentsOf: inputs[1])
        let keyboardBytes = try Data(contentsOf: inputs[2])
        if let stage, PerformancePreparation.hash(keyboardBytes) != stage.configuration.piano.geometry.sha256 {
            throw PerformancePreparation.failure("Recital keyboard differs from the selected stage configuration")
        }
        let original = try JSONDecoder().decode(ExportPiece.self, from: performanceBytes)
        guard original.performanceSchemaVersion == 2,
              original.source.interpretationProfile == MusicXMLInterpretationProfile.r1PianoReference.id else {
            throw PerformancePreparation.failure("A native recital archive requires the canonical R1 source and physical ownership plan")
        }
        if let keyboardIdentity = original.source.handAllocation?.keyboardSHA256,
           keyboardIdentity != PerformancePreparation.hash(keyboardBytes) {
            throw PerformancePreparation.failure("Frozen keyboard identity differs from the supplied geometry; use the exact keyboard recorded by handAllocation.keyboardSHA256; no archive plan written")
        }
        let checked = try await PerformancePreparation.prepare(sourceURL: inputs[0],
            inputBytes: performanceBytes, keyboardBytes: keyboardBytes)
        let snapshots = [checked.sourceBytes, performanceBytes, keyboardBytes]
        guard checked.valid else {
            let reasons = checked.issues.map(\.reason)
            throw PerformancePreparation.failure("Native discrete validation failed: \(reasons.joined(separator: ", ")); no archive plan written")
        }
        guard try zip(inputs, snapshots).allSatisfy({ try Data(contentsOf: $0.0) == $0.1 }) else {
            throw PerformancePreparation.failure("An input changed during preparation; no archive plan written")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(checked.plan)
        try stage?.verifyUnchanged()
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: output, options: .withoutOverwriting)
        stage?.printReceipt()
        print("Wrote the unchanged native plan: \(checked.plan.noteEvents.count) logical notes; not motion or performance acceptance.")
        print("Source SHA256: \(PerformancePreparation.hash(snapshots[0])); performance SHA256: \(PerformancePreparation.hash(snapshots[1])); keyboard SHA256: \(PerformancePreparation.hash(snapshots[2])); plan SHA256: \(PerformancePreparation.hash(bytes))")
    }

    static func validateSourceTimingSupport(in score: MusicXMLScore) throws {
        try Task.checkCancellation()
        guard !score.notes.contains(where: { note in note.ties.contains(where: \.hasTimeOnly) }) else {
            throw PerformancePreparation.failure("R1 mechanical candidate cannot represent MusicXML tie time-only; resolve this unsupported source condition before export")
        }
    }


}
