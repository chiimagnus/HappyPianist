import CryptoKit
import RecitalAssets
import MusicCore
import ScorePerformance
import Foundation
import MusicXML
import PianoNotation
import PianoPerformance
import ScorePreparation

struct RecitalCatalog: Codable, Sendable {
    struct Entry: Codable, Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let composer: String
        let manifest: String
    }
    let version: Int
    let pieces: [Entry]
}

struct RecitalManifest: Codable, Sendable {
    struct File: Codable, Sendable { let file: String; let sha256: String }
    let version: Int
    let id: String
    let leadInSeconds: Double
    let performance: File
    let score: File
    let plan: File
    let keyboard: File
    var spatial: File? = nil
}

struct RecitalPerformance: Decodable, Sendable {
    struct Owner: Decodable, Sendable {
        let noteEventID: String
        let startTick: Int
        let endTick: Int
    }
    struct Note: Decodable, Sendable {
        let id: String
        let attackEventID: String
        let attackEventIDs: [String]
        let midi: Int
        let time: Double
        let nativeTime: Double
        let release: Double
        let nativeRelease: Double
        let velocity: Double
        let hand: String
        let sourceHandAssignment: ScoreHandAssignment
        let performanceHandAssignment: ScoreHandAssignment
        let handAssignmentReason: String
        let finger: Int
        let fingeringSource: PianoFingeringSource
        let tick: Int
        let offTick: Int
        let owners: [Owner]
        let attackStart: Double?
        let releaseEnd: Double?
    }
    struct Pedal: Decodable, Sendable { let time: Double; let value: Double }
    struct Measure: Decodable, Sendable {
        let number: Int
        let index: Int
        let occurrence: Int
        let time: Double
        let end: Double
        let beats: Int
        let beatType: Int
    }
    struct Source: Decodable, Sendable {
        struct HandAllocation: Decodable, Sendable { let keyboardSHA256: String }
        let handAllocation: HandAllocation?
        let sha256: String
        let nativePlanID: String
        let interpretationProfile: String
        let physicalKeyPlanSchemaVersion: Int
        let jointPlanning: PianoPerformancePlanningConfiguration
    }
    let performanceSchemaVersion: Int
    let id: String
    let leadInSeconds: Double
    let duration: Double
    let source: Source
    let notes: [Note]
    let pedals: [Pedal]
    let measures: [Measure]
}

struct RecitalNotationInterval: Sendable {
    let eventID: ScorePerformanceNoteEventID
    let start: Double
    let end: Double
}

struct LoadedRecital: Sendable {
    let entry: RecitalCatalog.Entry
    let manifest: RecitalManifest
    let performance: RecitalPerformance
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
    #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
    var researchMotion: RecitalResearchMotion? = nil
    var researchMotionID: String? = nil
    #endif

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
        case let .hashMismatch(file): "演出资源已改变：\(file)。请重新安装完整演出。"
        case .inconsistentPerformance: "曲谱、演奏计划和归档清单不属于同一版本。"
        case .inconsistentSpatialAssets: "人物、钢琴或动作资源不完整，或与本次演出版本不符。"
        }
    }
}

actor RecitalArchiveLoader {
    private let rootURL: URL?
    private let preparation: any ScorePreparationServiceProtocol
    let stageConfigurationURL: URL?
    var loadedStage: LoadedRecitalStage?

    init(rootURL: URL?, preparation: any ScorePreparationServiceProtocol,
         stageConfigurationURL: URL? = nil) {
        self.rootURL = rootURL?.resolvingSymlinksInPath()
        self.preparation = preparation
        self.stageConfigurationURL = stageConfigurationURL
    }

    func catalog() throws -> [RecitalCatalog.Entry] {
        guard let rootURL else { return [] }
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

    #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
    func researchOptions(for entries: [RecitalCatalog.Entry]) throws -> [String: [RecitalStageConfiguration.ResearchMotion]] {
        guard let rootURL, stageConfigurationURL != nil,
              let registry = try loadStage().configuration.researchMotions, !registry.isEmpty else { return [:] }
        let decoder = JSONDecoder()
        return try Dictionary(uniqueKeysWithValues: entries.map { entry in
            try Task.checkCancellation()
            let url = try Self.containedURL(entry.manifest, relativeTo: rootURL, root: rootURL)
            let manifest = try decoder.decode(RecitalManifest.self, from: limitedData(url, limit: 1_048_576))
            guard manifest.version == 3, manifest.id == entry.id else { throw RecitalArchiveError.inconsistentPerformance }
            return (entry.id, registry.filter {
                $0.matches(score: manifest.score.sha256, plan: manifest.plan.sha256,
                           performance: manifest.performance.sha256)
            })
        })
    }
    #endif

    /// Match the actual selected score, not a display title, filename or a different catalog entry.
    func catalog(matching scoreURL: URL) throws -> [RecitalCatalog.Entry] {
        let entries = try catalog()
        guard !entries.isEmpty, let rootURL else { return [] }
        let score = try limitedData(scoreURL, limit: 64 * 1_048_576)
        let hash = SHA256.hash(data: score).map { String(format: "%02x", $0) }.joined()
        return try entries.filter { entry in
            let url = try Self.containedURL(entry.manifest, relativeTo: rootURL, root: rootURL)
            let manifest = try JSONDecoder().decode(RecitalManifest.self, from: limitedData(url, limit: 1_048_576))
            guard manifest.version == 3, manifest.id == entry.id else {
                throw RecitalArchiveError.inconsistentPerformance
            }
            return manifest.score.sha256 == hash
        }
    }

    func load(_ entry: RecitalCatalog.Entry,
              reusing previous: (prepared: PreparedScorePerformance, options: ScorePreparationOptions)? = nil) async throws -> LoadedRecital {
        guard let rootURL else { throw RecitalArchiveError.invalidCatalog }
        let manifestURL = try Self.containedURL(entry.manifest, relativeTo: rootURL, root: rootURL)
        let manifest = try JSONDecoder().decode(RecitalManifest.self, from: limitedData(manifestURL, limit: 1_048_576))
        guard manifest.version == 3, manifest.id == entry.id,
              manifest.leadInSeconds.isFinite, manifest.leadInSeconds >= 0 else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let directory = manifestURL.deletingLastPathComponent()
        let performanceURL = try validated(manifest.performance, relativeTo: directory, root: rootURL)
        let scoreURL = try validated(manifest.score, relativeTo: directory, root: rootURL)
        let planURL = try validated(manifest.plan, relativeTo: directory, root: rootURL)
        let keyboardURL = try validated(manifest.keyboard, relativeTo: directory, root: rootURL, limit: 1_048_576)
        let keyboardBytes = try limitedData(keyboardURL, limit: 1_048_576)
        let keyboardHash = SHA256.hash(data: keyboardBytes).map { String(format: "%02x", $0) }.joined()
        guard keyboardHash == manifest.keyboard.sha256 else {
            throw RecitalArchiveError.hashMismatch(keyboardURL.lastPathComponent)
        }
        let decoder = JSONDecoder()
        let performance = try decoder.decode(RecitalPerformance.self, from: limitedData(performanceURL, limit: 64 * 1_048_576))
        let plan = try decoder.decode(ScorePerformancePlan.self, from: limitedData(planURL, limit: 64 * 1_048_576))
        guard performance.performanceSchemaVersion == 2, performance.id == entry.id,
              performance.leadInSeconds == manifest.leadInSeconds,
              performance.source.sha256 == manifest.score.sha256,
              performance.source.nativePlanID == plan.id.rawValue,
              plan.sourceScoreIdentity.scoreRevision == manifest.score.sha256,
              performance.source.interpretationProfile == MusicXMLInterpretationProfile.r1PianoReference.id,
              plan.physicalKeyPlan != nil, plan.physicalKeyValidationIssues.isEmpty,
              performance.source.physicalKeyPlanSchemaVersion == plan.physicalKeyPlan?.schemaVersion,
              performance.source.jointPlanning.isValid,
              performance.source.jointPlanning == plan.physicalKeyPlan?.planning?.configuration,
              performance.source.jointPlanning.keyboardSHA256 == keyboardHash,
              performance.source.jointPlanning.leadInSeconds == manifest.leadInSeconds,
              performance.source.handAllocation?.keyboardSHA256 == keyboardHash,
              performance.duration.isFinite, performance.duration > 0 else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let handTicket = performance.source.jointPlanning.revisitsInferredHands
        let stage = try stageConfigurationURL.map { url in
            if handTicket {
                let fresh = try RecitalStageResources.resolve(configurationURL: url,
                                                              allowResearch: RecitalStageResources.allowsResearch)
                guard loadedStage.map({ $0.configurationSHA256 == fresh.configurationSHA256 }) ?? true else {
                    throw RecitalArchiveError.inconsistentSpatialAssets
                }
                return fresh
            }
            return try loadStage()
        }
        if performance.source.jointPlanning.retaining != nil {
            #if DEBUG || (os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH)
            guard stage?.configuration.scope == .localResearch else { throw RecitalArchiveError.inconsistentPerformance }
            #else
            throw RecitalArchiveError.inconsistentPerformance
            #endif
        }
        let options = ScorePreparationOptions.r1ReferencePlayback
        let planningRequest = try PianoPerformancePlanningRequest(
            configuration: performance.source.jointPlanning, keyboardGeometryBytes: keyboardBytes)
        let prepared: PreparedScorePerformance
        // ponytail: 仅复用当前演出已验证的纯值；来源、完整准备与物理参数或计划变化必须重新准备。
        if !handTicket, let previous, previous.options == options,
           previous.prepared.identity.songID == plan.sourceScoreIdentity.songID,
           previous.prepared.identity.scoreRevision == manifest.score.sha256,
           previous.prepared.performancePlan == plan {
            prepared = previous.prepared
        } else {
            let input = try await preparation.preparePerformanceSource(
                songID: plan.sourceScoreIdentity.songID, from: scoreURL, options: options)
            let handAssignments = PianoHandRouter().assignments(for: input.handRoutingInput)
            let facts = try input.preparePerformance(handAssignments: handAssignments)
            let planned = try PianoPerformancePlanPreparation.prepare(facts.performancePlan, request: planningRequest,
                writtenVoices: facts.writtenPlanningVoices)
            prepared = try facts.project(performancePlan: planned)
        }
        try Task.checkCancellation()
        guard prepared.performancePlan == plan else { throw RecitalArchiveError.inconsistentPerformance }
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0, leadInSeconds: manifest.leadInSeconds)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        func time(at tick: Int) -> Double {
            schedule.timeSeconds(atTick: tick, tickToSeconds: tempo.timeSeconds(atTick:))
        }
        try Self.validate(performance: performance, prepared: prepared, timeline: timeline,
                          schedule: schedule, contacts: contacts, tickTime: time)
        let audioSequence = try RecitalMIDISequenceBuilder().buildSequence(
            from: schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:)))
        guard audioSequence.durationSeconds <= performance.duration else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let eventIDs = Dictionary(uniqueKeysWithValues: plan.noteEvents.map { ($0.id.description, $0.id) })
        let intervals = try performance.notes.flatMap { note in
            try note.owners.map { owner in
                guard let eventID = eventIDs[owner.noteEventID] else { throw RecitalArchiveError.inconsistentPerformance }
                return RecitalNotationInterval(eventID: eventID,
                    start: max(note.time, time(at: owner.startTick)), end: min(note.release, time(at: owner.endTick)))
            }
        }
        if let stage, stage.configuration.piano.geometry.sha256 != keyboardHash {
            throw RecitalArchiveError.inconsistentSpatialAssets
        }
        // The paper belongs to the selected written score, independently of the
        // motion candidate. Stage-less archive consumers do not need a texture.
        let scorePaper: RecitalScorePaperContent?
        if stage != nil {
            struct Geometry: Decodable { let musicDesk: RecitalScorePaperContent.Layout }
            let layout = try JSONDecoder().decode(Geometry.self, from: keyboardBytes).musicDesk
            try layout.validate(pageCount: layout.paperCentersLocal.count)
            let source = prepared.scoreContext.sourceScore
            scorePaper = RecitalScorePaperContent(layout: layout,
                projection: prepared.writtenNotationProjection,
                measureSpans: prepared.writtenMeasureSpans,
                attributeTimeline: try prepared.scoreContext.logicalInstrument.attributeTimeline(for: source),
                title: entry.title, composer: entry.composer)
        } else {
            scorePaper = nil
        }
        let spatial = try manifest.spatial.map {
            try loadSpatial($0, relativeTo: directory, root: rootURL,
                            performance: performance, performanceHash: manifest.performance.sha256,
                            keyboardHash: keyboardHash, stage: stage)
        }
        return LoadedRecital(entry: entry, manifest: manifest, performance: performance, prepared: prepared,
                             preparationOptions: options, audioSequence: audioSequence, timeline: timeline, schedule: schedule,
                             contactTimeline: contacts, notationIntervals: intervals, spatial: spatial, scorePaper: scorePaper,
                             stage: stage)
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

    func limitedData(_ url: URL, limit: Int) throws -> Data {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.int64Value <= limit else {
            throw RecitalArchiveError.fileTooLarge
        }
        return try Data(contentsOf: url)
    }

    private static func validate(performance: RecitalPerformance, prepared: PreparedScorePerformance,
                                 timeline: ScorePerformanceTimeline, schedule: ScorePerformanceTimeSchedule,
                                 contacts: PianoKeyContactTimeline, tickTime: (Int) -> Double) throws {
        let notes = performance.notes
        guard performance.duration >= performance.leadInSeconds,
              notes.allSatisfy({ $0.release <= performance.duration }),
              performance.measures.allSatisfy({ $0.end <= performance.duration }),
              timeline.events.allSatisfy({ event in
                  schedule.timeSeconds(forEventID: event.id).map({ $0 <= performance.duration }) ?? false
              }) else { throw RecitalArchiveError.inconsistentPerformance }
        let plan = prepared.performancePlan
        guard let physicalPlan = plan.physicalKeyPlan,
              Set(notes.map(\.id)).count == notes.count,
              notes.count == contacts.contacts.count,
              performance.measures.count == prepared.measureSpans.count else {
            throw RecitalArchiveError.inconsistentPerformance
        }
        let byID = Dictionary(uniqueKeysWithValues: contacts.contacts.map { ($0.occurrenceID, $0) })
        let strokes = Dictionary(uniqueKeysWithValues: physicalPlan.strokes.map { ($0.id.description, $0) })
        for note in notes {
            guard let contact = byID[note.id], let stroke = strokes[note.id],
                  let onset = contact.onsetSeconds, let release = contact.releaseSeconds,
                  note.time.isFinite, note.release.isFinite, note.time >= 0, note.time < note.release,
                  abs(note.time - onset) < 1e-7, abs(note.release - release) < 1e-7,
                  abs(note.nativeTime + performance.leadInSeconds - onset) < 1e-7,
                  abs(note.nativeRelease + performance.leadInSeconds - release) < 1e-7,
                  note.attackEventID == stroke.id.description,
                  note.attackEventIDs == stroke.attackEventIDs.map(\.description),
                  note.midi == contact.midiNote, note.tick == stroke.onTick,
                  note.offTick == stroke.physicalReleaseTick,
                  abs(note.velocity * 127 - Double(contact.velocity)) < 1e-7,
                  note.hand == contact.hand.rawValue,
                  note.sourceHandAssignment == stroke.sourceHandAssignment,
                  note.performanceHandAssignment == stroke.handAssignment,
                  note.handAssignmentReason == "native-joint-hand-fingering",
                  let decision = stroke.performance,
                  note.finger == decision.finger, note.fingeringSource == decision.fingeringSource,
                  note.attackStart == decision.mechanicalGate.attackStart,
                  note.releaseEnd == decision.mechanicalGate.releaseEnd,
                  abs(note.time - decision.mechanicalGate.noteOn) < 1e-7,
                  abs(note.release - decision.mechanicalGate.noteOff) < 1e-7,
                  note.owners.count == stroke.owners.count,
                  zip(note.owners, stroke.owners).allSatisfy({ owner, expected in
                      owner.noteEventID == expected.noteEventID.description && owner.startTick == expected.startTick && owner.endTick == expected.endTick
                  }) else { throw RecitalArchiveError.inconsistentPerformance }
        }
        let pedals = timeline.events.compactMap { event -> (Double, Double)? in
            guard case let .controlChange(controller, value) = event.kind, controller == 64,
                  let time = schedule.timeSeconds(forEventID: event.id) else { return nil }
            return (time, Double(value) / 127)
        }
        guard pedals.count == performance.pedals.count,
              zip(pedals, performance.pedals).allSatisfy({ expected, actual in
                  abs(expected.0 - actual.time) < 1e-7 && abs(expected.1 - actual.value) < 1e-7
              }), zip(performance.measures, prepared.measureSpans).enumerated().allSatisfy({ index, pair in
                  let (actual, expected) = pair
                  guard let meter = prepared.attributeTimeline?.timeSignature(atTick: expected.startTick, partID: expected.partID) else { return false }
                  return actual.beats == meter.beats && actual.beatType == meter.beatType
                      && actual.time.isFinite && actual.end.isFinite && actual.time <= actual.end
                      && actual.index == index
                      && actual.number == (expected.sourceMeasureNumberToken.flatMap(Int.init) ?? expected.sourceMeasureIndex)
                      && actual.occurrence == expected.occurrenceIndex
                      && abs(actual.time - tickTime(expected.startTick)) < 1e-7
                      && abs(actual.end - tickTime(expected.endTick)) < 1e-7
              }) else { throw RecitalArchiveError.inconsistentPerformance }
    }
}
