import CryptoKit
import RecitalAssets
import MusicCore
import Library
import ScorePerformance
import Foundation
import Library
import MusicXML
import PianoNotation
import PianoPerformance
import ScorePreparation

struct RecitalCatalog: Codable, Sendable {
    struct Entry: Codable, Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let composer: String
        let manifest: String // Explicit developer catalogs only.
        struct Source: Codable, Equatable, Sendable {
            let songID: UUID
            let scoreURL: URL
            let scoreHash: String
            let performanceFile: URL?
            var folderURL: URL? = nil
            var motionPhysicalIdentity: String? = nil
        }
        var source: Source? = nil

        func isAvailable(forModel physicalIdentity: String?) -> Bool {
            guard let motionIdentity = source?.motionPhysicalIdentity else { return true }
            return motionIdentity == physicalIdentity
        }
    }
    let version: Int
    let pieces: [Entry]
}

struct RecitalManifest: Codable, Sendable {
    struct File: Codable, Sendable { let file: String; let sha256: String }
    static let currentVersion = 4
    let version: Int
    let id: String
    let score: File
    let plan: File
    var spatial: File? = nil
}

/// A read-only projection of the verified native plan onto the playback clock.
struct RecitalPerformance: Sendable {
    struct Note: Encodable, Sendable {
        let id: String
        let attackEventIDs: [String]
        let midi: Int
        let time: Double
        let release: Double
        let velocity: UInt8
        let hand: ScoreHand
        let finger: Int?
        let attackStart: Double
        let releaseEnd: Double
    }
    struct Pedal: Encodable, Sendable { let time: Double; let value: Double }
    struct Measure: Encodable, Sendable {
        let number: Int
        let index: Int
        let occurrence: Int
        let time: Double
        let end: Double
        let beats: Int
        let beatType: Int
    }
    let duration: Double
    let notes: [Note]
    let pedals: [Pedal]
    let measures: [Measure]
}

extension RecitalPerformance {
    /// Format 4 clock: keep the written ending (including trailing rests and pauses),
    /// every scheduled event and the mechanical release envelopes, then retain one second of room.
    init(prepared: PreparedScorePerformance, physical: ScorePhysicalKeyPlan?, playbackStrokes: [ScorePhysicalKeyStroke],
         schedule: ScorePerformanceTimeSchedule, contacts: PianoKeyContactTimeline,
         channelEvents: [ScorePerformanceChannelEvent], tickTime: (Int) -> Double) throws {
        let strokes = Dictionary(uniqueKeysWithValues: playbackStrokes.map { ($0.id.description, $0) })
        if let physical {
            guard !physical.strokes.isEmpty, physical.strokes.count == contacts.contacts.count else {
                throw RecitalArchiveError.inconsistentPerformance
            }
            notes = try contacts.contacts.map { contact in
                guard let stroke = strokes[contact.occurrenceID], let decision = stroke.performance,
                      let time = contact.onsetSeconds, let release = contact.releaseSeconds,
                      time.isFinite, release.isFinite, time >= 0, time < release, contact.hand != .unknown,
                      abs(time - decision.mechanicalGate.noteOn) < 1e-7,
                      abs(release - decision.mechanicalGate.noteOff) < 1e-7 else {
                    throw RecitalArchiveError.inconsistentPerformance
                }
                return Note(id: contact.occurrenceID, attackEventIDs: stroke.attackEventIDs.map(\.description),
                    midi: contact.midiNote, time: time, release: release, velocity: contact.velocity,
                    hand: contact.hand, finger: decision.finger, attackStart: decision.mechanicalGate.attackStart,
                    releaseEnd: decision.mechanicalGate.releaseEnd)
            }
        } else {
            // Listening needs the actual note gates, not a hypothetical hand or fingering.
            notes = contacts.contacts.compactMap { contact in
                guard (21...108).contains(contact.midiNote), let time = contact.onsetSeconds,
                      let release = contact.releaseSeconds, time.isFinite, release.isFinite,
                      time >= 0, time < release, let stroke = strokes[contact.occurrenceID] else { return nil }
                return Note(id: contact.occurrenceID, attackEventIDs: stroke.attackEventIDs.map(\.description),
                    midi: contact.midiNote, time: time, release: release, velocity: contact.velocity,
                    hand: contact.hand, finger: nil, attackStart: time, releaseEnd: release)
            }
            guard !notes.isEmpty else { throw RecitalArchiveError.inconsistentPerformance }
        }
        pedals = channelEvents.compactMap { item in
            guard case let .controlChange(controller, value) = item.kind, controller == 64 else { return nil }
            return Pedal(time: item.timeSeconds, value: Double(value) / 127)
        }
        measures = try prepared.measureSpans.enumerated().map { index, span in
            guard let meter = prepared.attributeTimeline?.timeSignature(atTick: span.startTick, partID: span.partID) else {
                throw RecitalArchiveError.inconsistentPerformance
            }
            return Measure(number: span.sourceMeasureNumberToken.flatMap(Int.init) ?? span.sourceMeasureIndex,
                index: index, occurrence: span.occurrenceIndex, time: tickTime(span.startTick),
                end: tickTime(span.endTick), beats: meter.beats, beatType: meter.beatType)
        }
        let lastTick = prepared.performancePlan.tempoEvents.compactMap(\.endTick).max() ?? 0
        duration = max(notes.map(\.releaseEnd).max() ?? 0, measures.map(\.end).max() ?? 0,
            schedule.orderedScheduledEvents.last?.timeSeconds ?? 0, tickTime(lastTick)) + 1
        guard duration.isFinite, duration > 0 else { throw RecitalArchiveError.inconsistentPerformance }
    }
}

struct RecitalNotationInterval: Sendable {
    let eventID: ScorePerformanceNoteEventID
    let start: Double
    let end: Double
}

struct LoadedRecital: Sendable {
    let entry: RecitalCatalog.Entry
    let scoreHash: String
    let planHash: String?
    let leadInSeconds: Double
    let performance: RecitalPerformance
    let planningConfiguration: PianoPerformancePlanningConfiguration?
    let prepared: PreparedScorePerformance
    let preparationOptions: ScorePreparationOptions
    let audioSequence: RecitalMIDISequence
    let timeline: ScorePerformanceTimeline
    let schedule: ScorePerformanceTimeSchedule
    let contactTimeline: PianoKeyContactTimeline
    let notationIntervals: [RecitalNotationInterval]
    var spatial: LoadedRecitalSpatial? = nil
    var scorePaper: RecitalScorePaperContent? = nil
    var stage: LoadedRecitalStage? = nil
    var researchMotion: RecitalResearchMotion? = nil
    var unboundResearchMotion: RecitalResearchMotion.Document? = nil

    var duration: Double { performance.duration }

    /// The physical key interval, not a sustained audio tail, determines the hint.
    func activeKeys(at seconds: Double) -> Set<Int> {
        Set(performance.notes.lazy.filter { $0.time <= seconds && seconds < $0.release }.map(\.midi))
    }

    func notationOverlay(at seconds: Double) -> ScoreNotationProjection.Overlay {
        ScoreNotationProjection.Overlay(
            activeEventIDs: Set(notationIntervals.lazy.filter { $0.start <= seconds && seconds < $0.end }.map(\.eventID)),
            activeTickRange: nil
        )
    }

    func notationTick(at seconds: Double) -> Int {
        let points = schedule.notationAnchors
        // Follow actual scheduled anchors; interpolation invents movement
        // through fermatas and non-linear tempo ramps.
        return points.last(where: { $0.timeSeconds <= seconds })?.tick ?? points.first?.tick ?? 0
    }

    func notationContext(at seconds: Double) -> GrandStaffNotationContext? {
        guard let attributes = prepared.attributeTimeline else { return nil }
        return GrandStaffNotationContext(attributeTimeline: attributes, atTick: notationTick(at: seconds))
    }

    func measure(at seconds: Double) -> RecitalPerformance.Measure? {
        performance.measures.last { $0.time <= seconds } ?? performance.measures.first
    }
}

enum RecitalArchiveError: LocalizedError, Equatable {
    case invalidCatalog
    case unsafePath
    case fileTooLarge
    case hashMismatch(String)
    case inconsistentPerformance
    case inconsistentSpatialAssets

    var errorDescription: String? {
        switch self {
        case .invalidCatalog: "演出曲目清单无效。"
        case .unsafePath: "演出资源路径无效。"
        case .fileTooLarge: "演出资源大小超出支持范围。"
        case let .hashMismatch(file): "演出资源已改变：\(file)。请刷新曲库后重试。"
        case .inconsistentPerformance: "演奏文件与这份曲谱不匹配，或文件已变更。请刷新曲库后重试。"
        case .inconsistentSpatialAssets: "人物、钢琴或动作资源不完整，或与本次演出版本不符。"
        }
    }
}

actor RecitalArchiveLoader {
    typealias ReusablePreparation = (prepared: PreparedScorePerformance, options: ScorePreparationOptions)

    private let rootURL: URL?
    private let preparation: any ScorePreparationServiceProtocol
    private struct VerifiedPlanIdentity: Equatable {
        let score: String
        let plan: String
        let stage: String
    }
    // A process-local shortcut for plans this loader has already checked.
    // Never owns open files, animation objects or a proof from another launch.
    private var verifiedPlans: [(id: VerifiedPlanIdentity, score: PreparedScorePerformance,
                                 damperBridges: [String: PianoFingerDamperBridge])] = []
    let stageConfigurationURL: URL?
    var loadedStage: LoadedRecitalStage?

    init(rootURL: URL?, preparation: any ScorePreparationServiceProtocol,
         stageConfigurationURL: URL? = RecitalStageResources.bundledConfigurationURL) {
        self.rootURL = rootURL?.resolvingSymlinksInPath()
        self.preparation = preparation
        self.stageConfigurationURL = stageConfigurationURL
    }

    #if DEBUG
    func catalog() throws -> [RecitalCatalog.Entry] {
        try rootURL.map(entries(in:)) ?? []
    }

    private func entries(in rootURL: URL) throws -> [RecitalCatalog.Entry] {
        let url = try Self.containedURL("catalog.json", relativeTo: rootURL, root: rootURL)
        let catalog = try JSONDecoder().decode(RecitalCatalog.self, from: limitedData(url, limit: 1_048_576))
        guard catalog.version == 1, Set(catalog.pieces.map(\.id)).count == catalog.pieces.count,
              catalog.pieces.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty }) else {
            throw RecitalArchiveError.invalidCatalog
        }
        for entry in catalog.pieces {
            _ = try Self.containedURL(entry.manifest, relativeTo: rootURL, root: rootURL)
        }
        return catalog.pieces
    }

    func archiveRoot(for entry: RecitalCatalog.Entry) throws -> URL {
        guard entry.source == nil, let rootURL else { throw RecitalArchiveError.invalidCatalog }
        return rootURL
    }
    #endif

    func load(_ entry: RecitalCatalog.Entry,
              reusing previous: ReusablePreparation? = nil) async throws -> LoadedRecital {
        if let source = entry.source {
            let access = try LinkedFolderAccess(source.folderURL)
            defer { withExtendedLifetime(access) {} }
            if let performanceFile = source.performanceFile {
                let bytes = try Self.readLinkedFile(performanceFile, under: source.folderURL) {
                    try limitedData($0, limit: RecitalPerformanceFile.maximumBytes)
                }
                guard RecitalStageResources.digest(bytes) == entry.id else {
                    throw RecitalArchiveError.hashMismatch(performanceFile.lastPathComponent)
                }
                let envelope = try JSONDecoder().decode(RecitalPerformanceFile.self, from: bytes)
                guard try RecitalPerformanceFile.checkedTitle(envelope.title, version: envelope.version,
                    damperInterpretation: envelope.damperInterpretation) == entry.title else {
                    throw RecitalArchiveError.inconsistentPerformance
                }
                return try await loadPerformance(envelope, for: entry, source: source)
            }
            return try await loadScore(for: entry, source: source)
        }
        #if DEBUG
        let rootURL = try archiveRoot(for: entry)
        let manifestURL = try Self.containedURL(entry.manifest, relativeTo: rootURL, root: rootURL)
        let manifest = try JSONDecoder().decode(RecitalManifest.self, from: limitedData(manifestURL, limit: 1_048_576))
        guard manifest.version == RecitalManifest.currentVersion, manifest.id == entry.id else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let directory = manifestURL.deletingLastPathComponent()
        let scoreURL = try validated(manifest.score, relativeTo: directory, root: rootURL)
        let planURL = try Self.containedURL(manifest.plan.file, relativeTo: directory, root: rootURL)
        let planBytes = try limitedData(planURL, limit: 64 * 1_048_576)
        guard RecitalStageResources.digest(planBytes) == manifest.plan.sha256 else {
            throw RecitalArchiveError.hashMismatch(planURL.lastPathComponent)
        }
        var program = try await loadPlanned(entry, scoreURL: scoreURL, scoreHash: manifest.score.sha256,
            planBytes: planBytes, reusing: previous, rebuild: true)
        if let spatial = manifest.spatial, let stage = program.stage {
            program.spatial = try loadSpatial(spatial, relativeTo: directory, root: rootURL,
                performance: program.performance, planHash: manifest.plan.sha256,
                keyboardHash: stage.configuration.piano.geometry.sha256, stage: stage)
        }
        return program
        #else
        throw RecitalArchiveError.invalidCatalog
        #endif
    }

    private func loadPerformance(_ envelope: RecitalPerformanceFile, for entry: RecitalCatalog.Entry,
                                 source: RecitalCatalog.Entry.Source) async throws -> LoadedRecital {
        guard !envelope.planJSON.isEmpty, envelope.planJSON.utf8.count <= 64 * 1_048_576,
              envelope.damperInterpretation == nil || envelope.motion == nil else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        var program = try await loadPlanned(entry, scoreURL: source.scoreURL, scoreHash: source.scoreHash,
            planBytes: Data(envelope.planJSON.utf8), reusing: nil, rebuild: false,
            damperInterpretation: envelope.damperInterpretation)
        if let document = envelope.motion {
            guard let stage = program.stage, let planHash = program.planHash,
                  document.identities.matches(score: program.scoreHash, plan: planHash) else {
                throw RecitalCompleteMotionError.identity
            }
            if document.identities.physicalConfiguration == stage.configuration.physicalIdentity {
                program.researchMotion = try RecitalResearchMotion(document: document, stage: stage, program: program)
            } else {
                program.unboundResearchMotion = document
            }
        }
        return program
    }

    #if os(macOS)
    func bindDeferredMotion(in program: LoadedRecital, to stage: LoadedRecitalStage) throws -> LoadedRecital {
        guard let document = program.unboundResearchMotion else { throw RecitalCompleteMotionError.identity }
        var bound = program
        bound.researchMotion = try RecitalResearchMotion(document: document, stage: stage, program: program)
        bound.unboundResearchMotion = nil
        return bound
    }
    #endif

    private func loadScore(for entry: RecitalCatalog.Entry, source: RecitalCatalog.Entry.Source) async throws -> LoadedRecital {
        // Listening and motion preparation start from the same piano timing;
        // listening does not require a physically achievable key assignment.
        let options = ScorePreparationOptions.r1ReferencePlayback
        let input = try await preparationSource(songID: source.songID, scoreURL: source.scoreURL,
                                                folder: source.folderURL, options: options)
        guard input.identity.scoreRevision == source.scoreHash else { throw RecitalArchiveError.inconsistentPerformance }
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let audition = try input.prepareAudition(handAssignments: hands)
        return try assemble(entry, prepared: audition.prepared, options: audition.options, configuration: nil, planHash: nil,
            physical: nil, stage: loadStage())
    }

    /// Prepare the physical input for a native author without requiring an archive.
    /// The caller owns the existing score playback and may keep it unchanged if this
    /// optional preparation or motion generation fails.
    func prepareNativeMotionProgram(for reference: LoadedRecital) async throws -> LoadedRecital {
        let entry = reference.entry
        guard let source = entry.source, source.performanceFile == nil,
              reference.scoreHash == source.scoreHash, reference.planHash == nil,
              let stage = reference.stage, stage.nativeImportContract != nil else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let options = ScorePreparationOptions.r1ReferencePlayback
        let input = try await preparationSource(songID: source.songID, scoreURL: source.scoreURL,
                                                folder: source.folderURL, options: options)
        guard input.identity.scoreRevision == source.scoreHash else { throw RecitalArchiveError.inconsistentPerformance }
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        let configuration = PianoPerformancePlanningConfiguration(keyboardSHA256: stage.configuration.piano.geometry.sha256,
                                                                   leadInSeconds: reference.leadInSeconds)
        let request = try PianoPerformancePlanningRequest(configuration: configuration, keyboardGeometryBytes: stage.geometryBytes)
        let plan = try PianoPerformancePlanPreparation.prepare(facts.performancePlan, request: request,
                                                               writtenVoices: facts.writtenPlanningVoices)
        guard let physical = plan.physicalKeyPlan else { throw RecitalArchiveError.inconsistentPerformance }
        let prepared = try facts.project(performancePlan: plan)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let planHash = RecitalStageResources.digest(try encoder.encode(plan))
        let planned = try assemble(entry, prepared: prepared, options: options, configuration: configuration,
                                   planHash: planHash, physical: physical, stage: stage)
        guard planned.audioSequence.midiData == reference.audioSequence.midiData else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        return planned
    }

    private func loadPlanned(_ entry: RecitalCatalog.Entry, scoreURL: URL, scoreHash: String,
                             planBytes: Data, reusing previous: ReusablePreparation?, rebuild: Bool,
                             damperInterpretation: PianoDamperInterpretation? = nil) async throws -> LoadedRecital {
        let plan = try JSONDecoder().decode(ScorePerformancePlan.self, from: planBytes)
        guard plan.sourceScoreIdentity.scoreRevision == scoreHash,
              let physical = plan.physicalKeyPlan,
              physical.interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id,
              let configuration = physical.planning?.configuration,
              configuration.matchesDamperInterpretation(damperInterpretation),
              plan.physicalKeyValidationIssues.isEmpty else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let handTicket = configuration.revisitsInferredHands
        let stage = try loadStage(revalidating: handTicket)
        let keyboardHash = stage.configuration.piano.geometry.sha256
        guard configuration.keyboardSHA256 == keyboardHash else {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        if configuration.retaining != nil {
            let externalStudyStage = stageConfigurationURL.map { !RecitalStageResources.isBundledConfiguration($0) } ?? false
                && stage.configuration.scope == .localResearch
            guard entry.source?.performanceFile != nil || externalStudyStage else {
                throw RecitalArchiveError.inconsistentPerformance
            }
        }
        let options = ScorePreparationOptions.r1ReferencePlayback
        let planHash = RecitalStageResources.digest(planBytes)
        let identity = VerifiedPlanIdentity(score: scoreHash, plan: planHash, stage: stage.configurationSHA256)
        let isLibraryPerformance = entry.source?.performanceFile != nil
        let prepared: PreparedScorePerformance
        let bridges: [String: PianoFingerDamperBridge]
        if let source = entry.source, isLibraryPerformance, !rebuild,
           let saved = verifiedPlans.first(where: { $0.id == identity }) {
            // Cache hits don't parse the original, so verify its current bytes directly.
            guard try Self.readLinkedFile(source.scoreURL, under: source.folderURL, scoreDigest) == scoreHash else {
                throw RecitalArchiveError.inconsistentPerformance
            }
            prepared = saved.score
            bridges = saved.damperBridges
        } else if !isLibraryPerformance, !handTicket, let previous, previous.options == options,
           previous.prepared.identity.songID == plan.sourceScoreIdentity.songID,
           previous.prepared.identity.scoreRevision == scoreHash,
           previous.prepared.performancePlan == plan {
            prepared = previous.prepared
            bridges = [:]
        } else {
            let planningRequest = try PianoPerformancePlanningRequest(
                configuration: configuration, keyboardGeometryBytes: stage.geometryBytes)
            let input = try await preparationSource(songID: plan.sourceScoreIdentity.songID, scoreURL: scoreURL,
                                                    folder: entry.source?.folderURL, options: options)
            guard input.identity.scoreRevision == scoreHash else { throw RecitalArchiveError.inconsistentPerformance }
            let handAssignments = PianoHandRouter().assignments(for: input.handRoutingInput)
            let facts = try input.preparePerformance(handAssignments: handAssignments, repeatTurn: configuration.repeatTurn)
            bridges = configuration.couplesFingeringAndDamper
                ? facts.fingerDamperBridges(keyCenters: planningRequest.keyboardLayout.centersByMIDI) : [:]
            if rebuild {
                let planned = try PianoPerformancePlanPreparation.prepare(facts.performancePlan, request: planningRequest,
                    writtenVoices: facts.writtenPlanningVoices, damperBridges: bridges)
                try PianoPerformancePlanPreparation.verifyRepeatTurnFingering(planned,
                    basis: facts.repeatTurnBasis, request: planningRequest, writtenVoices: facts.writtenPlanningVoices)
                prepared = try facts.project(performancePlan: planned)
            } else {
                do {
                    try PianoPerformancePlanPreparation.validateFrozen(plan, against: facts.performancePlan,
                                                                     request: planningRequest, damperBridges: bridges)
                    try PianoPerformancePlanPreparation.verifyRepeatTurnFingering(plan,
                        basis: facts.repeatTurnBasis, request: planningRequest, writtenVoices: facts.writtenPlanningVoices)
                    prepared = try facts.project(performancePlan: plan)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw RecitalArchiveError.inconsistentPerformance
                }
            }
        }
        try Task.checkCancellation()
        guard prepared.performancePlan == plan else { throw RecitalArchiveError.inconsistentPerformance }
        let loaded = try assemble(entry, prepared: prepared, options: options, configuration: configuration,
            planHash: planHash, physical: physical, stage: stage, damperBridges: bridges)
        if isLibraryPerformance {
            verifiedPlans.removeAll { $0.id == identity }
            verifiedPlans.append((identity, prepared, bridges))
            if verifiedPlans.count > 3 { verifiedPlans.removeFirst() }
        }
        return loaded
    }

    private func preparationSource(songID: UUID, scoreURL: URL, folder: URL?,
                                   options: ScorePreparationOptions) async throws -> ScorePreparationInput {
        guard let folder else {
            return try await preparation.preparePerformanceSource(songID: songID, from: scoreURL, options: options)
        }
        let service = ScorePreparationService()
        let score = try await service.readLinkedScore(from: scoreURL, folder: folder)
        return try await service.preparePerformanceSource(songID: songID, parsedScore: score, options: options)
    }

    private func assemble(_ entry: RecitalCatalog.Entry, prepared: PreparedScorePerformance,
                          options: ScorePreparationOptions, configuration: PianoPerformancePlanningConfiguration?,
                          planHash: String?, physical: ScorePhysicalKeyPlan?, stage: LoadedRecitalStage,
                          damperBridges: [String: PianoFingerDamperBridge] = [:]) throws -> LoadedRecital {
        let plan = prepared.performancePlan
        let leadInSeconds = configuration?.leadInSeconds ?? 1
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0, leadInSeconds: leadInSeconds)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        func time(at tick: Int) -> Double {
            schedule.timeSeconds(atTick: tick, tickToSeconds: tempo.timeSeconds(atTick:))
        }
        var channelEvents = schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:))
        if !damperBridges.isEmpty {
            let predicted = prepared.coupledDamperEvents(bridges: damperBridges, leadInSeconds: leadInSeconds)
            channelEvents = ScorePerformanceChannelEvent.playbackOrdered(channelEvents + predicted)
        }
        let strokes = physical?.strokes ?? plan.playbackKeyStrokes
        let performance = try RecitalPerformance(prepared: prepared, physical: physical, playbackStrokes: strokes,
            schedule: schedule, contacts: contacts, channelEvents: channelEvents, tickTime: time)
        let audioSequence = try RecitalMIDISequenceBuilder().buildSequence(from: channelEvents)
        guard audioSequence.durationSeconds <= performance.duration else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let notes = Dictionary(uniqueKeysWithValues: performance.notes.map { ($0.id, $0) })
        let intervals: [RecitalNotationInterval]
        if physical != nil || plan.isPianoAudition {
            intervals = try strokes.flatMap { stroke -> [RecitalNotationInterval] in
                guard let note = notes[stroke.id.description] else {
                    if physical != nil { throw RecitalArchiveError.inconsistentPerformance }
                    return []
                }
                return stroke.owners.map { owner in
                    RecitalNotationInterval(eventID: owner.noteEventID,
                        start: max(note.time, time(at: owner.startTick)), end: min(note.release, time(at: owner.endTick)))
                }
            }
        } else {
            intervals = plan.noteEvents.compactMap { event in
                guard let note = notes[event.id.description] else { return nil }
                return RecitalNotationInterval(eventID: event.id, start: note.time, end: note.release)
            }
        }
        // The paper belongs to the selected written score; its layout belongs to the stage.
        struct Geometry: Decodable { let musicDesk: RecitalScorePaperContent.Layout }
        let layout = try JSONDecoder().decode(Geometry.self, from: stage.geometryBytes).musicDesk
        try layout.validate(pageCount: layout.paperCentersLocal.count)
        let source = prepared.scoreContext.sourceScore
        let scorePaper = RecitalScorePaperContent(layout: layout,
            projection: prepared.writtenNotationProjection,
            measureSpans: prepared.writtenMeasureSpans,
            attributeTimeline: try prepared.scoreContext.logicalInstrument.attributeTimeline(for: source),
            title: entry.title, composer: entry.composer)
        return LoadedRecital(entry: entry, scoreHash: prepared.identity.scoreRevision, planHash: planHash,
            leadInSeconds: leadInSeconds, performance: performance, planningConfiguration: configuration,
            prepared: prepared, preparationOptions: options, audioSequence: audioSequence, timeline: timeline,
            schedule: schedule, contactTimeline: contacts, notationIntervals: intervals, scorePaper: scorePaper, stage: stage)
    }

    static func containedURL(_ path: String, relativeTo directory: URL, root: URL) throws -> URL {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw RecitalArchiveError.unsafePath
        }
        let url = directory.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        guard url.path.hasPrefix(rootPath + "/") else { throw RecitalArchiveError.unsafePath }
        return url
    }

    func validated(_ reference: RecitalManifest.File, relativeTo directory: URL, root: URL,
                           limit: Int64 = 64 * 1_048_576) throws -> URL {
        guard reference.sha256.count == 64,
              reference.sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let url = try Self.containedURL(reference.file, relativeTo: directory, root: root)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value > 0 else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        guard size.int64Value <= limit else { throw RecitalArchiveError.fileTooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data: bytes)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == reference.sha256 else { throw RecitalArchiveError.hashMismatch(url.lastPathComponent) }
        return url
    }

    nonisolated func limitedData(_ url: URL, limit: Int) throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value > 0 else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        guard size.int64Value <= limit else { throw RecitalArchiveError.fileTooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: limit + 1), !bytes.isEmpty else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        guard bytes.count <= limit else { throw RecitalArchiveError.fileTooLarge }
        return bytes
    }
}
