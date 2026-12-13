import Foundation
import MusicCore
import ScorePerformance
import CryptoKit
import PianoPerformance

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
    private struct Report: Encodable {
        let interpretation: String
        let inputSHA256: String
        let plannerSHA256: String
        let keyboardSHA256: String
        let results: [Result]
        let scales: [Scale]
    }

    static func run(_ arguments: [String]) throws {
        guard arguments.count == 2 else {
            throw failure("Usage: PerformanceExport --fingering-probe frozen-performance.json report.json")
        }
        let input = URL(fileURLWithPath: arguments[0])
        let output = URL(fileURLWithPath: arguments[1])
        guard !PerformancePreparation.sameFile(input, output) else {
            throw failure("Probe output must not replace its performance input")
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
            "../../Packages/PianoPerformance/Sources/PianoPerformance/PianoFingeringPlanner.swift").standardizedFileURL
        let plannerBytes = try Data(contentsOf: plannerSource)
        let plannerValuesSource = packageRoot.appendingPathComponent(
            "../../Packages/PianoPerformance/Sources/ScorePerformance/PianoFingeringValues.swift").standardizedFileURL
        let plannerValuesBytes = try Data(contentsOf: plannerValuesSource)
        let sourceEncoder = JSONEncoder()
        sourceEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let plannerSources = try sourceEncoder.encode([
            "PianoFingeringPlanner.swift": hash(plannerBytes),
            "ScorePerformance/PianoFingeringValues.swift": hash(plannerValuesBytes),
        ])
        let snapshots: [URL: Data] = [
            input: bytes, exportKeyboardGeometryURL: keyboardData,
            plannerSource: plannerBytes, plannerValuesSource: plannerValuesBytes,
        ]
        let report = Report(
            interpretation: "Read-only native planner diagnostics. Source MusicXML is not verified here; output is not publishable performance or wrist/motion evidence.",
            inputSHA256: hash(bytes), plannerSHA256: hash(plannerSources),
            keyboardSHA256: hash(keyboardData),
            results: plan.results.map(exportResult), scales: scales)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard snapshots.keys.allSatisfy({ !PerformancePreparation.sameFile($0, output) }) else {
            throw failure("Probe output must not replace a captured input")
        }
        guard try snapshots.allSatisfy({ try Data(contentsOf: $0.key) == $0.value }) else {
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
            velocity: velocity, carriedIn: false,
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
