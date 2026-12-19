import CryptoKit
import Foundation
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
import ScorePreparation
import Testing
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

struct RecitalArchiveFixture {
    let directory: URL
    let entry: RecitalCatalog.Entry
    let loader: RecitalArchiveLoader
    let prepared: PreparedScorePerformance

    func rewriteJSON(_ file: String, reference: String, mutation: (inout [String: Any]) -> Void) throws {
        let url = directory.appendingPathComponent(file)
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        mutation(&object)
        let bytes = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try bytes.write(to: url)
        let manifestURL = directory.appendingPathComponent("manifest.json")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as! [String: Any]
        var resource = manifest[reference] as! [String: Any]
        resource["sha256"] = recitalTestHash(bytes)
        manifest[reference] = resource
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)
    }
}

func makeRecitalArchiveFixture(fermata: Bool = false, sharedUnison: Bool = false,
                               writtenAppearance: Bool = false, id: String = "fixture", alternate: Bool = false,
                               withPedal: Bool = false, parent: URL = FileManager.default.temporaryDirectory) async throws -> RecitalArchiveFixture {
    let directory = parent.appending(path: "recital-archive-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    do {
        let scoreURL = directory.appendingPathComponent("score.musicxml")
        let score = """
        <score-partwise version="4.0">
          <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>\(sharedUnison ? 2 : 1)</divisions><key><fifths>2</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time>
              <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
            </attributes>
            <direction><sound tempo="120"/></direction>
            \(withPedal ? "<direction><sound damper-pedal=\"yes\"/></direction>" : "")
            <note\(sharedUnison ? " dynamics=\"40\"" : "")><pitch><step>\(alternate ? "G" : "C")</step><octave>4</octave></pitch><duration>\(sharedUnison ? 2 : 1)</duration><type>quarter</type><staff>1</staff>\(fermata ? "<notations><fermata/></notations>" : "")</note>
            \(sharedUnison ? "<note dynamics=\"80\"><chord/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>eighth</type><staff>2</staff></note>" : "")
            <note><pitch><step>D</step><octave>4</octave></pitch><duration>\(sharedUnison ? 2 : 1)</duration><type>quarter</type><staff>1</staff></note>
            \(withPedal ? "<direction><sound damper-pedal=\"no\"/></direction>" : "")
            <note><rest/><duration>\(sharedUnison ? 4 : 2)</duration><type>half</type><staff>1</staff></note>
          </measure></part>
        </score-partwise>
        """
        let writtenScore = writtenAppearance
            ? score.replacingOccurrences(of: "<type>quarter</type><staff>1</staff>",
                with: "<type>quarter</type><accidental color=\"#2468AC\">natural</accidental><notehead color=\"#123456\">diamond</notehead><staff>1</staff><notations><technical><fingering placement=\"below\" color=\"#654321\">2</fingering></technical></notations>",
                range: score.range(of: "<type>quarter</type><staff>1</staff>"))
            : score
        try Data(writtenScore.utf8).write(to: scoreURL)
        let encoder = JSONEncoder()
        let configURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let (stageConfiguration, _) = try RecitalStageResources.configuration(at: configURL, allowResearchMotions: false)
        let keyboardBytes = try Data(contentsOf: stageConfiguration.piano.geometry.resolvedURL(relativeTo: configURL.deletingLastPathComponent()))
        try keyboardBytes.write(to: directory.appendingPathComponent("piano-geometry.json"))
        let configuration = PianoPerformancePlanningConfiguration(keyboardSHA256: recitalTestHash(keyboardBytes))
        let keyboardLayout = try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardBytes)
        let preparation = ScorePreparationService()
        let input = try await preparation.preparePerformanceSource(songID: UUID(), from: scoreURL,
            options: .r1ReferencePlayback)
        let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        let prepared = try facts.project(performancePlan: PianoPerformancePlanPreparation.prepare(facts.performancePlan,
            request: .init(configuration: configuration, keyboardLayout: keyboardLayout), writtenVoices: facts.writtenPlanningVoices))
        let plan = prepared.performancePlan
        let physical = try #require(plan.physicalKeyPlan)
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: 0, leadInSeconds: 1)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        let notes: [[String: Any]] = try physical.strokes.map { stroke in
            let contact = try #require(contacts.contact(forOccurrenceID: stroke.id.description))
            let onset = try #require(contact.onsetSeconds), release = try #require(contact.releaseSeconds)
            let decision = try #require(stroke.performance)
            return ["id": stroke.id.description, "attackEventID": stroke.id.description,
                    "attackEventIDs": stroke.attackEventIDs.map(\.description), "midi": stroke.midiNote,
                    "time": onset, "nativeTime": onset - 1, "release": release, "nativeRelease": release - 1,
                    "velocity": Double(contact.velocity) / 127, "hand": contact.hand.rawValue,
                    "sourceHandAssignment": try JSONSerialization.jsonObject(with: encoder.encode(stroke.sourceHandAssignment)),
                    "performanceHandAssignment": try JSONSerialization.jsonObject(with: encoder.encode(stroke.handAssignment)),
                    "handAssignmentReason": "native-joint-hand-fingering",
                    "finger": decision.finger, "fingeringSource": decision.fingeringSource.rawValue,
                    "attackStart": decision.mechanicalGate.attackStart, "releaseEnd": decision.mechanicalGate.releaseEnd,
                    "tick": stroke.onTick, "offTick": stroke.physicalReleaseTick,
                    "owners": stroke.owners.map { ["noteEventID": $0.noteEventID.description,
                                                   "startTick": $0.startTick, "endTick": $0.endTick] as [String: Any] }]
        }
        let pedals = timeline.events.compactMap { event -> [String: Double]? in
            guard case let .controlChange(controller, value) = event.kind, controller == 64,
                  let time = schedule.timeSeconds(forEventID: event.id) else { return nil }
            return ["time": time, "value": Double(value) / 127]
        }
        let performance: [String: Any] = [
            "performanceSchemaVersion": 2, "id": id, "leadInSeconds": 1, "duration": 4,
            "source": ["sha256": prepared.identity.scoreRevision, "nativePlanID": plan.id.rawValue,
                       "interpretationProfile": MusicXMLInterpretationProfile.r1PianoReference.id,
                       "physicalKeyPlanSchemaVersion": physical.schemaVersion,
                       "handAllocation": ["keyboardSHA256": configuration.keyboardSHA256],
                       "jointPlanning": try JSONSerialization.jsonObject(with: encoder.encode(configuration))],
            "notes": notes, "pedals": pedals,
            "measures": [["number": 1, "index": 0, "occurrence": 0, "time": 1, "end": fermata ? 3.25 : 3, "beats": 4, "beatType": 4]],
        ]
        let performanceData = try JSONSerialization.data(withJSONObject: performance, options: [.sortedKeys])
        try performanceData.write(to: directory.appendingPathComponent("performance.json"))
        let planData = try encoder.encode(plan)
        try planData.write(to: directory.appendingPathComponent("plan.json"))
        let manifest = RecitalManifest(version: 3, id: id, leadInSeconds: 1,
            performance: .init(file: "performance.json", sha256: recitalTestHash(performanceData)),
            score: .init(file: "score.musicxml", sha256: prepared.identity.scoreRevision),
            plan: .init(file: "plan.json", sha256: recitalTestHash(planData)),
            keyboard: .init(file: "piano-geometry.json", sha256: configuration.keyboardSHA256))
        try encoder.encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
        let entry = RecitalCatalog.Entry(id: id, title: "Archive fixture", composer: "Test", manifest: "manifest.json")
        try encoder.encode(RecitalCatalog(version: 1, pieces: [entry])).write(to: directory.appendingPathComponent("catalog.json"))
        return RecitalArchiveFixture(directory: directory, entry: entry,
            loader: RecitalArchiveLoader(rootURL: directory, preparation: preparation), prepared: prepared)
    } catch {
        try? FileManager.default.removeItem(at: directory)
        throw error
    }
}

func recitalTestHash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}


/// Two distinct, tiny scores using the same native music and stage pipeline as imported archives.
func makeStageTestCatalog(at root: URL) async throws {
    let catalog = root.appending(path: "catalog.json")
    guard !FileManager.default.fileExists(atPath: catalog.path) else { return }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    var entries: [RecitalCatalog.Entry] = []
    for alternate in [false, true] {
        let id = alternate ? "alternate" : "opening"
        let fixture = try await makeRecitalArchiveFixture(id: id, alternate: alternate, withPedal: !alternate, parent: root)
        entries.append(.init(id: id, title: fixture.entry.title, composer: fixture.entry.composer,
            manifest: "\(fixture.directory.lastPathComponent)/manifest.json"))
    }
    try JSONEncoder().encode(RecitalCatalog(version: 1, pieces: entries)).write(to: catalog)
}

func makeStageTestCatalog() async throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "stage-catalog-\(UUID().uuidString)")
    do {
        try await makeStageTestCatalog(at: root)
        return root
    } catch {
        try? FileManager.default.removeItem(at: root)
        throw error
    }
}

func testResearchArchiveRoot(environment: [String: String]) throws -> URL {
    URL(fileURLWithPath: try #require(environment["HAPPYPIANIST_TEST_RECITAL_ROOT"],
        "Pass a test-local directory containing catalog.json and the exact archives for this motion."), isDirectory: true)
}
