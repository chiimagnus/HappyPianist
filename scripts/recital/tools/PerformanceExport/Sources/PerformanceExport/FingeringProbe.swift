import Foundation
import MusicCore
import CryptoKit
import MusicXML
import Practice

/// A read-only planner comparison, not a new score or a way around wrist-evidence validation.
enum FingeringProbe {
    private struct FrozenPiece: Decodable {
        struct Note: Decodable {
            let id: String
            let midi: Int
            let time: Double
            let release: Double
            let velocity: Double
            let hand: String
            let staff: Int
            let finger: Int?
            let fingeringSource: String?
            let attackStart: Double?
            let releaseEnd: Double?
        }
        let notes: [Note]
    }
    private struct Result: Encodable {
        let id: String
        let hand: String?
        let finger: Int?
        let source: String?
        let unplannedReason: String?
    }
    private struct Scale: Encodable {
        let name: String
        let midis: [Int]
        let results: [Result]
    }
    private struct ReleasePreview: Encodable {
        let status: String
        let notes: [ExportNote]?
        let error: String?
    }
    private struct Report: Encodable {
        let interpretation: String
        let inputSHA256: String
        let plannerSHA256: String
        let keyboardSHA256: String
        let results: [Result]
        let scales: [Scale]
        let releaseInitialization: ReleasePreview?
    }

    static func run(_ arguments: [String]) throws {
        guard arguments.count == 2 || (arguments.count == 3 && arguments[2] == "--initialize-release")
            || (arguments.count == 4 && arguments[2] == "--release-wrists") else {
            throw failure("Usage: PerformanceExport --fingering-probe frozen-performance.json report.json [--initialize-release | --release-wrists wrist-transfers.json]")
        }
        let previewRelease = arguments.count > 2
        let wristURL = arguments.count == 4 ? URL(fileURLWithPath: arguments[3]) : nil
        let input = URL(fileURLWithPath: arguments[0])
        let output = URL(fileURLWithPath: arguments[1])
        guard !PerformancePreparation.sameFile(input, output),
              wristURL.map({ !PerformancePreparation.sameFile($0, output) }) ?? true else {
            throw failure("Probe output must not replace its performance or wrist input")
        }
        let bytes = try Data(contentsOf: input)
        let piece = try JSONDecoder().decode(FrozenPiece.self, from: bytes)
        guard Set(piece.notes.map(\.id)).count == piece.notes.count,
              piece.notes.allSatisfy({ note in
                  note.time.isFinite && note.release.isFinite && note.release >= note.time &&
                  note.velocity.isFinite && (0...1).contains(note.velocity) && (21...108).contains(note.midi) &&
                  ScoreHand(rawValue: note.hand) != nil &&
                  ((note.attackStart == nil && note.releaseEnd == nil) ||
                    (note.attackStart?.isFinite == true && note.releaseEnd?.isFinite == true &&
                     note.attackStart! >= 0 && note.attackStart! < note.time && note.release < note.releaseEnd!))
              }) else { throw failure("Frozen performance contains invalid or duplicate contacts") }
        let contacts = PianoKeyContactTimeline(contacts: piece.notes.map { note in
            makeContact(id: note.id, midi: note.midi, hand: ScoreHand(rawValue: note.hand)!,
                        staff: note.staff, onset: note.attackStart ?? note.time, release: note.releaseEnd ?? note.release,
                        velocity: UInt8((note.velocity * 127).rounded()),
                        manual: note.fingeringSource == "score" ? note.finger : nil)
        })
        let planner = PianoFingeringPlanner()
        let keyboardData = try Data(contentsOf: exportKeyboardGeometryURL)
        let layout = try exportKeyboardLayout(from: keyboardData)
        let plan = try planner.plan(contacts: contacts, keyboardLayout: layout)
        let diatonic = [48, 50, 52, 53, 55, 57, 59, 60, 62, 64, 65, 67, 69, 71, 72]
        var scales: [Scale] = []
        for hand in [ScoreHand.left, .right] {
            for ascending in [true, false] {
                for length in [8, 15] {
                    let ordered = ascending ? diatonic : Array(diatonic.reversed())
                    let pitches = Array(ordered.prefix(length))
                    let ids = pitches.indices.map { String(format: "note-%02d", $0) }
                    let firstFinger = hand == .right ? (ascending ? 1 : 5) : (ascending ? 5 : 1)
                    let line = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                        makeContact(id: ids[index], midi: midi, hand: hand, staff: hand == .right ? 1 : 2,
                                    onset: Double(index) * 0.2, release: Double(index) * 0.2 + 0.18,
                                    velocity: 80, manual: index == 0 ? firstFinger : nil)
                    })
                    let result = try planner.plan(contacts: line, keyboardLayout: layout)
                    scales.append(Scale(name: "\(hand.rawValue)-\(ascending ? "ascending" : "descending")-\(length)",
                                        midis: pitches, results: result.results.map(exportResult)))
                }
            }
        }
        for hand in [ScoreHand.left, .right] {
            let pitches = [74, 72, 71]
            let line = PianoKeyContactTimeline(contacts: pitches.enumerated().map { index, midi in
                let onset = Double(index) * 60.0 / 72.0
                return makeContact(id: String(format: "short-%02d", index), midi: midi, hand: hand,
                                   staff: hand == .right ? 1 : 2, onset: onset, release: onset + 0.65,
                                   velocity: 80, manual: nil)
            })
            let result = try planner.plan(contacts: line, keyboardLayout: layout)
            scales.append(Scale(name: "\(hand.rawValue)-short-descending-3",
                                midis: pitches, results: result.results.map(exportResult)))
        }
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let plannerSource = packageRoot.appendingPathComponent(
            "../../../../Packages/HappyPianistCore/Sources/Practice/PianoFingeringPlanner.swift").standardizedFileURL
        let plannerBytes = try Data(contentsOf: plannerSource)
        var releasePreview: ReleasePreview?
        var previewSnapshots: [URL: Data] = [input: bytes, exportKeyboardGeometryURL: keyboardData, plannerSource: plannerBytes]
        if previewRelease {
            do {
                var candidate = try JSONDecoder().decode(ExportPiece.self, from: bytes)
                guard candidate.leadInSeconds.isFinite, candidate.leadInSeconds >= 0,
                      zip(candidate.notes, candidate.notes.dropFirst()).allSatisfy({ a, b in
                          a.time < b.time || (a.time == b.time && a.id < b.id)
                      }), candidate.notes.allSatisfy({ note in
                          let nativeEnd = note.nativeRelease + candidate.leadInSeconds
                          return nativeEnd.isFinite && nativeEnd > note.time
                              && note.release <= nativeEnd + 1e-8 && abs(note.release - note.physicalRelease) <= 1e-8
                              && abs(note.duration - (note.release - note.time)) <= 1e-8
                              && note.soundOff.isFinite && note.soundOff >= note.release
                      }) else { throw failure("Invalid or unordered release diagnostic facts") }
                let native = Dictionary(uniqueKeysWithValues: contacts.contacts.map { ($0.occurrenceID, $0) })
                for index in candidate.notes.indices {
                    let id = candidate.notes[index].id
                    guard case let .planned(hand, finger, source) = plan.result(forOccurrenceID: id)?.resolution else {
                        throw failure("Native input fingering is unresolved: \(id)")
                    }
                    if wristURL != nil, candidate.notes[index].hand != hand.rawValue || candidate.notes[index].finger != finger {
                        throw failure("Replanned measured hand/finger identity differs: \(id)")
                    }
                    candidate.notes[index].hand = hand.rawValue
                    candidate.notes[index].finger = finger
                    candidate.notes[index].fingeringSource = source.rawValue
                    candidate.notes[index].performanceHandAssignment = .init(hand: hand, provenance: .heuristic)
                }
                let evidence: PerformancePreparation.ReleaseEvidence
                if let wristURL {
                    let wristBytes = try Data(contentsOf: wristURL)
                    previewSnapshots[wristURL] = wristBytes
                    let geometry = try JSONDecoder().decode(WristConstraints.self, from: wristBytes)
                    guard geometry.schemaVersion == 3, geometry.motionContract == .current,
                          ["endpoints", "rendered-clip"].contains(geometry.evidenceKind ?? ""),
                          geometry.performanceSource?.sha256 == hash(bytes) else {
                        throw failure("Wrist evidence does not match the exact diagnostic input")
                    }
                    for relative in ["public/assets/r1/performer.glb", "public/assets/r1/performer-rig.json",
                                     "public/assets/r1/piano.glb", "public/assets/r1/piano-geometry.json"] {
                        let url = exportRecitalToolRoot.appendingPathComponent(relative)
                        let data = try Data(contentsOf: url)
                        guard geometry.hashes[relative] == hash(data) else { throw failure("Stale wrist geometry asset: \(relative)") }
                        previewSnapshots[url] = data
                    }
                    evidence = .measuredWrists(try measuredWristTransfers(geometry, notes: candidate.notes), .current)
                } else {
                    evidence = .keyboardInitialization
                }
                try PerformancePreparation.preparePhysicalReleases(&candidate, layout: layout, evidence: evidence)
                let resolutions = try PerformancePreparation.resolveFingers(&candidate.notes, nativeContacts: native, layout: layout)
                let (_, issues) = PerformancePreparation.audit(candidate.notes, layout: layout)
                guard issues.isEmpty, resolutions.allSatisfy({ $0.unplannedReason == nil }) else {
                    throw failure("Initialized contacts have unresolved fingering or mechanical occupancy")
                }
                releasePreview = .init(status: wristURL == nil ? "provisional-requires-actual-wrist-endpoints"
                    : "measured-release-preview-requires-fresh-full-clip", notes: candidate.notes, error: nil)
            } catch {
                releasePreview = .init(status: "blocked", notes: nil, error: error.localizedDescription)
            }
        }
        let report = Report(
            interpretation: "Read-only native planner and optional release-helper diagnostics. Source MusicXML is not verified here; output is not publishable performance or wrist/motion evidence.",
            inputSHA256: hash(bytes), plannerSHA256: hash(plannerBytes),
            keyboardSHA256: hash(keyboardData),
            results: plan.results.map(exportResult), scales: scales, releaseInitialization: releasePreview)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard previewSnapshots.keys.allSatisfy({ !PerformancePreparation.sameFile($0, output) }) else {
            throw failure("Probe output must not replace a captured input")
        }
        guard try previewSnapshots.allSatisfy({ try Data(contentsOf: $0.key) == $0.value }) else {
            throw failure("A diagnostic input changed before report output")
        }
        try encoder.encode(report).write(to: output, options: .atomic)
        print("Probed \(report.results.count) frozen contacts and \(scales.count) scale cases; wrote \(output.path)")
    }

    private static func makeContact(id: String, midi: Int, hand: ScoreHand, staff: Int,
                                    onset: Double, release: Double, velocity: UInt8,
                                    manual: Int?) -> PianoKeyContactTimeline.Contact {
        PianoKeyContactTimeline.Contact(
            occurrenceID: id, midiNote: midi, staff: staff,
            handAssignment: ScoreHandAssignment(hand: hand, provenance: hand == .unknown ? .unresolved : .score),
            fingerings: manual.map { [ScoreFingering(text: String($0), provenance: .score)] } ?? [],
            velocity: velocity, guideID: nil, stepIndex: nil, carriedIn: false,
            timing: .scheduled(onsetSeconds: onset, releaseSeconds: release))
    }
    private static func exportResult(_ result: PianoFingeringPlanner.Result) -> Result {
        switch result.resolution {
        case let .planned(hand, finger, source):
            return Result(id: result.occurrenceID, hand: hand.rawValue, finger: finger,
                          source: source.rawValue, unplannedReason: nil)
        case let .unplanned(reason):
            return Result(id: result.occurrenceID, hand: nil, finger: nil, source: nil,
                          unplannedReason: reason.rawValue)
        }
    }
    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private static func failure(_ message: String) -> NSError {
        NSError(domain: "FingeringProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
