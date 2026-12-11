import Darwin
import Foundation
import MusicCore
import MusicXML
import Practice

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
              profile == MusicXMLInterpretationProfile.r1PianoReference.id
                || !pairs.contains(where: { ["--fingering-candidate", "--planning-configuration"].contains($0.0) }),
              !(pairs.contains(where: { $0.0 == "--fingering-candidate" })
                  && pairs.contains(where: { $0.0 == "--planning-configuration" })),
              !(pairs.contains(where: { $0.0 == "--keyboard-geometry" })
                  && pairs.contains(where: { $0.0 == "--stage-configuration" })),
              !pairs.contains(where: { $0.0 == "--stage-asset-root" })
                  || pairs.contains(where: { $0.0 == "--stage-configuration" }) else {
            throw PerformancePreparation.failure("Invalid or duplicate source-candidate planning option")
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
        try validateMusicXMLImportCandidate(at: input)
        let sourceBytes = try Data(contentsOf: input)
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
        let planning = profile == MusicXMLInterpretationProfile.r1PianoReference.id
            ? PianoPerformancePlanningRequest(configuration: configuration, keyboardLayout: layout) : nil
        let prepared = try await prepareExportSource(at: input, interpretationProfileID: profile,
            requireMechanicalSourceSupport: true, pianoPerformancePlanning: planning)
        let plan = prepared.performancePlan
        let tempo = MusicXMLTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = AutoplayPerformanceTimeline.build(plan: plan, guideProjection: prepared.highlightGuides,
            stepProjection: prepared.steps, tempoMap: tempo, practiceHandMode: .both)
        try PerformancePreparation.validateMechanicalSourceTiming(prepared, timeline: timeline)
        let schedule = AutoplayTimelineTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0)
        let native = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule,
            guideProjection: prepared.highlightGuides, stepProjection: prepared.steps)
        let nativeContacts = Dictionary(uniqueKeysWithValues: native.contacts.map { ($0.occurrenceID, $0) })
        let strokes = Dictionary(uniqueKeysWithValues: (plan.physicalKeyPlan?.strokes ?? []).map { ($0.id.description, $0) })
        let canonical = plan.physicalKeyPlan != nil
        let logicalByID = Dictionary(uniqueKeysWithValues: plan.noteEvents.map { ($0.id, $0) })
        let attacks = try plan.physicalKeyPlan?.strokes.map { stroke in
            guard let event = logicalByID[stroke.id] else {
                throw PerformancePreparation.failure("Physical attack has no logical source")
            }
            return event
        } ?? plan.noteEvents
        guard !attacks.isEmpty, nativeContacts.count == attacks.count else {
            throw PerformancePreparation.failure("The source does not have one complete native contact per physical attack")
        }
        let pedals = timeline.events.compactMap { event -> ExportPedal? in
            guard case let .controlChange(controller, value) = event.kind, controller == 64,
                  let time = schedule.timeSeconds(forEventID: event.id) else { return nil }
            return .init(time: time + leadIn, value: Double(value) / 127, sourceID: event.sourceEventID)
        }
        let lastNativeRelease = native.contacts.compactMap(\.releaseSeconds).max() ?? 0
        var notes = try attacks.map { event -> ExportNote in
            guard let contact = nativeContacts[event.id.description], let onset = contact.onsetSeconds,
                  let release = contact.releaseSeconds, release > onset else {
                throw PerformancePreparation.failure("Missing positive native timing for \(event.id.description)")
            }
            let stroke = strokes[event.id.description]
            let physicalRelease = release + leadIn
            let soundOff = PerformancePreparation.pedalSoundOff(release: physicalRelease, pedals: pedals,
                finalRelease: lastNativeRelease + leadIn)
            return ExportNote(id: event.id.description, occurrenceID: event.id.description,
                sourceID: event.sourceNoteID.description, midi: event.midiNote, time: onset + leadIn,
                nativeTime: onset, duration: release - onset, nativeRelease: release, release: physicalRelease,
                physicalRelease: physicalRelease,
                releaseSource: canonical ? "native-physical-key-plan" : "native-transport", soundOff: soundOff,
                velocity: Double(event.velocity) / 127, hand: contact.handAssignment.hand.rawValue,
                measure: event.sourceNoteID.sourceMeasureNumberToken.flatMap(Int.init) ?? event.sourceNoteID.sourceMeasureIndex,
                staff: event.staff, voice: event.voice, tick: stroke?.onTick ?? event.performedOnTick,
                offTick: stroke?.physicalReleaseTick ?? event.performedOffTick,
                writtenOnTick: canonical ? nil : event.writtenOnTick,
                writtenOffTick: canonical ? nil : event.writtenOffTick,
                writtenPitch: canonical ? nil : event.writtenPitch,
                timingProvenance: canonical ? nil : event.timingProvenance,
                velocityResolution: canonical ? nil : event.velocityResolution,
                sourceHandAssignment: stroke?.sourceHandAssignment ?? contact.handAssignment,
                performanceHandAssignment: canonical ? contact.handAssignment : nil,
                handAssignmentReason: canonical ? "native-joint-hand-fingering" : nil,
                attackEventID: stroke?.id.description,
                attackEventIDs: stroke?.attackEventIDs.map(\.description),
                owners: stroke?.owners.map { .init(noteEventID: $0.noteEventID.description, startTick: $0.startTick, endTick: $0.endTick) },
                handSourceEventID: stroke?.handSourceEventID.description,
                rearmForEventID: stroke?.rearmForEventID?.description,
                physicalProvenance: stroke?.provenance)
        }.sorted { $0.time != $1.time ? $0.time < $1.time : $0.id < $1.id }
        if canonical {
            guard plan.physicalKeyPlan?.planning != nil else {
                throw PerformancePreparation.failure("R1 candidate is missing the Core joint performance decisions")
            }
            for index in notes.indices {
                guard let performance = strokes[notes[index].id]?.performance else {
                    throw PerformancePreparation.failure("R1 physical stroke is missing its selected finger and mechanical gate")
                }
                notes[index].attackStart = performance.mechanicalGate.attackStart
                notes[index].releaseEnd = performance.mechanicalGate.releaseEnd
            }
        } else {
            try initializeMechanicalGates(&notes)
        }
        let fingers = try PerformancePreparation.planFingers(notes, nativeContacts: nativeContacts,
            layout: layout, resolvedHands: false)
        for index in notes.indices {
            let id = notes[index].id
            let resolution = fingers.result(forOccurrenceID: id)?.resolution
            guard case let .planned(hand, finger, source) = resolution else {
                let reason: String
                if case let .unplanned(value) = resolution { reason = value.rawValue }
                else { reason = "missing-result" }
                throw PerformancePreparation.failure("Native planner cannot satisfy the complete mechanical occupancy: \(id) (\(reason))")
            }
            notes[index].hand = hand.rawValue
            notes[index].finger = finger
            notes[index].fingeringSource = source.rawValue
        }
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
        let lastTime = (notes.flatMap { [$0.soundOff, $0.releaseEnd!] } + musicalEnds).max() ?? leadIn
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
                physicalKeyPlanSchemaVersion: plan.physicalKeyPlan?.schemaVersion,
                jointPlanning: plan.physicalKeyPlan?.planning?.configuration),
            performanceSchemaVersion: canonical ? 2 : nil,
            logicalNotes: canonical ? plan.noteEvents.map(ExportLogicalNote.init) : nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let checked = try await PerformancePreparation.prepare(sourceURL: input, sourceBytes: sourceBytes,
            inputBytes: encoder.encode(piece), keyboardBytes: keyboardBytes, policy: PerformancePreparation.nativePolicy)
        guard checked.valid else {
            throw PerformancePreparation.failure("Mechanical candidate failed discrete validation: \(checked.report.issues.map(\.reason).joined(separator: ", "))")
        }
        guard try Data(contentsOf: input) == sourceBytes,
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
        try validateMusicXMLImportCandidate(at: inputs[0])
        let snapshots = try inputs.map { try Data(contentsOf: $0) }
        if let stage, PerformancePreparation.hash(snapshots[2]) != stage.configuration.piano.geometry.sha256 {
            throw PerformancePreparation.failure("Recital keyboard differs from the selected stage configuration")
        }
        let original = try JSONDecoder().decode(ExportPiece.self, from: snapshots[1])
        guard original.performanceSchemaVersion == 2,
              original.source.interpretationProfile == MusicXMLInterpretationProfile.r1PianoReference.id else {
            throw PerformancePreparation.failure("A native recital archive requires the canonical R1 source and physical ownership plan")
        }
        if let keyboardIdentity = original.source.handAllocation?.keyboardSHA256,
           keyboardIdentity != PerformancePreparation.hash(snapshots[2]) {
            throw PerformancePreparation.failure("Frozen keyboard identity differs from the supplied geometry; use the exact keyboard recorded by handAllocation.keyboardSHA256; no archive plan written")
        }
        let checked = try await PerformancePreparation.prepare(sourceURL: inputs[0], sourceBytes: snapshots[0],
            inputBytes: snapshots[1], keyboardBytes: snapshots[2], policy: PerformancePreparation.nativePolicy)
        guard checked.valid else {
            let reasons = checked.report.issues.map(\.reason)
                + checked.report.resolutions.compactMap(\.unplannedReason)
            throw PerformancePreparation.failure("Native discrete validation failed: \(reasons.joined(separator: ", ")); no archive plan written")
        }
        for (frozen, rebuilt) in zip(original.notes, checked.piece.notes) {
            let difference: String?
            if frozen.id != rebuilt.id { difference = "note identity" }
            else if frozen.hand != rebuilt.hand { difference = "hand" }
            else if frozen.finger != rebuilt.finger {
                let before = frozen.finger.map { String($0) } ?? "unplanned"
                let after = rebuilt.finger.map { String($0) } ?? "unplanned"
                difference = "finger (\(before) → \(after))"
            }
            else if frozen.fingeringSource != rebuilt.fingeringSource { difference = "fingering source" }
            else if frozen.attackStart != rebuilt.attackStart { difference = "attackStart" }
            else if frozen.releaseEnd != rebuilt.releaseEnd { difference = "releaseEnd" }
            else { difference = nil }
            if let difference {
                throw PerformancePreparation.failure("Frozen \(difference) differs from the native plan for \(frozen.id); check the exact source, keyboard and planner; no archive plan written")
            }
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

    static func validateSourceTimingSupport(at input: URL) throws {
        try validateMusicXMLImportCandidate(at: input)
        let data: Data
        if input.pathExtension.lowercased() == "mxl" {
            data = try MXLReader().readScoreXMLData(from: input)
        } else {
            data = try Data(contentsOf: input)
        }
        let delegate = UnsupportedTieGuard()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        let parsed = parser.parse()
        try Task.checkCancellation()
        guard !delegate.hasTimeOnly else {
            throw PerformancePreparation.failure("R1 mechanical candidate cannot represent MusicXML tie time-only; resolve this unsupported source condition before export")
        }
        guard parsed else {
            throw PerformancePreparation.failure("Cannot verify original MusicXML tie attributes; no mechanical candidate written")
        }
    }

    private final class UnsupportedTieGuard: NSObject, XMLParserDelegate {
        var hasTimeOnly = false
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String]) {
            let cancelled = withUnsafeCurrentTask { $0?.isCancelled == true }
            if cancelled {
                parser.abortParsing()
                return
            }
            if ["tie", "tied"].contains(elementName), attributeDict["time-only"] != nil {
                hasTimeOnly = true
                parser.abortParsing()
            }
        }
    }

    static func initializeMechanicalGates(_ notes: inout [ExportNote]) throws {
        let timeline = PianoKeyContactTimeline(contacts: try notes.map { note in
            guard note.velocity.isFinite, note.velocity > 0, note.velocity <= 1,
                  let declaredHand = ScoreHand(rawValue: note.hand) else {
                throw PerformancePreparation.failure("Mechanical contact facts are incomplete")
            }
            return .init(occurrenceID: note.id, midiNote: note.midi, staff: note.staff,
                handAssignment: note.sourceHandAssignment ?? (declaredHand == .unknown
                    ? .unknown : .init(hand: declaredHand, provenance: .heuristic)),
                fingerings: [], velocity: UInt8((note.velocity * 127).rounded()),
                guideID: nil, stepIndex: nil, carriedIn: false,
                timing: .scheduled(onsetSeconds: note.time, releaseSeconds: note.release))
        })
        let mechanical: PianoMechanicalContactTimeline
        do {
            mechanical = try .init(nativeContacts: timeline, leadInSeconds: 0)
        } catch PianoMechanicalContactTimeline.InvalidInput.missingRearm(let id) {
            throw PerformancePreparation.failure("Same-key reattack has no positive native rearm window: " + id)
        }
        let gates = Dictionary(uniqueKeysWithValues: mechanical.gates.map { ($0.occurrenceID, $0) })
        for index in notes.indices {
            guard let gate = gates[notes[index].id] else {
                throw PerformancePreparation.failure("Mechanical gates must retain every physical stroke")
            }
            notes[index].attackStart = gate.attackStart
            notes[index].releaseEnd = gate.releaseEnd
        }
    }
}
