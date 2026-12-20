import Foundation
import MusicCore
import ScorePerformance
import Darwin
import CryptoKit
import MusicXML
import PianoPerformance
import ScorePreparation
import RecitalAssets

let exportRepositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let exportKeyboardGeometryURL = exportRepositoryRoot.appendingPathComponent("Resources/Piano/piano-geometry.json")

func exportKeyboardLayout(from data: Data? = nil) throws -> PianoFingeringKeyboardLayout {
    try PianoFingeringKeyboardLayout.fromPianoGeometry(data ?? Data(contentsOf: exportKeyboardGeometryURL))
}

func prepareExportSource(at input: URL,
                         pianoPerformancePlanning: PianoPerformancePlanningRequest) async throws
        -> (PreparedScorePerformance, [String: PianoFingerDamperBridge]) {
    let preparation = ScorePreparationService()
    let score = try await preparation.readScore(from: input)
    try SourceCandidate.validateSourceTimingSupport(in: score)
    let source = try await preparation.preparePerformanceSource(
        songID: UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211")!,
        parsedScore: score, options: .r1ReferencePlayback)
    let hands = PianoHandRouter().assignments(for: source.handRoutingInput)
    let facts = try source.preparePerformance(handAssignments: hands,
        repeatTurn: pianoPerformancePlanning.configuration.repeatTurn)
    let bridges = pianoPerformancePlanning.configuration.couplesFingeringAndDamper
        ? facts.fingerDamperBridges(keyCenters: pianoPerformancePlanning.keyboardLayout.centersByMIDI) : [:]
    let plan = try PianoPerformancePlanPreparation.prepare(
        facts.performancePlan, request: pianoPerformancePlanning, writtenVoices: facts.writtenPlanningVoices,
        damperBridges: bridges)
    try PianoPerformancePlanPreparation.verifyRepeatTurnFingering(plan,
        basis: facts.repeatTurnBasis, request: pianoPerformancePlanning, writtenVoices: facts.writtenPlanningVoices)
    return (try facts.project(performancePlan: plan), bridges)
}

/// Logical notation facts are retained once; schema 2 notes are physical key strokes.
struct ExportLogicalNote: Codable, Equatable {
    let id: String
    let sourceNoteID: String
    let performedNoteID: String
    let contributingSourceNoteIDs: [String]
    let contributingPerformedNoteIDs: [String]
    let purpose: ScorePerformanceNotePurpose
    let writtenOnTick: Int
    let writtenOffTick: Int
    let performedOnTick: Int
    let performedOffTick: Int
    let writtenPitch: ScoreWrittenPitch?
    let midiNote: Int
    let velocityResolution: ScorePerformanceVelocityResolution
    let staff: Int
    let voice: Int
    let handAssignment: ScoreHandAssignment
    let fingerings: [ScoreFingering]
    let timingProvenance: [ScorePerformanceProvenance]

    init(_ event: ScorePerformanceNoteEvent) {
        id = event.id.description
        sourceNoteID = event.sourceNoteID.description
        performedNoteID = event.performedNoteID.description
        contributingSourceNoteIDs = event.contributingSourceNoteIDs.map(\.description)
        contributingPerformedNoteIDs = event.contributingPerformedNoteIDs.map(\.description)
        purpose = event.purpose
        writtenOnTick = event.writtenOnTick
        writtenOffTick = event.writtenOffTick
        performedOnTick = event.performedOnTick
        performedOffTick = event.performedOffTick
        writtenPitch = event.writtenPitch
        midiNote = event.midiNote
        velocityResolution = event.velocityResolution
        staff = event.staff
        voice = event.voice
        handAssignment = event.handAssignment
        fingerings = event.fingerings
        timingProvenance = event.timingProvenance
    }
}

struct ExportPhysicalOwner: Codable, Equatable {
    let noteEventID: String
    let startTick: Int
    let endTick: Int
}

struct ExportNote: Codable {
    let id: String
    let occurrenceID: String
    let sourceID: String
    let midi: Int
    let time: Double
    let nativeTime: Double
    let duration: Double
    let nativeRelease: Double
    let release: Double
    let physicalRelease: Double
    let releaseSource: String
    let soundOff: Double
    let velocity: Double
    let hand: String
    let measure: Int
    let staff: Int
    let voice: Int
    let tick: Int
    let offTick: Int
    let finger: Int
    let fingeringSource: String
    let sourceHandAssignment: ScoreHandAssignment
    let performanceHandAssignment: ScoreHandAssignment
    let handAssignmentReason: String
    let attackStart: Double
    let releaseEnd: Double
    let attackEventID: String
    let attackEventIDs: [String]
    let owners: [ExportPhysicalOwner]
    let handSourceEventID: String
    let rearmForEventID: String?
    let physicalProvenance: [ScorePerformanceProvenance]

    var validMechanicalGates: Bool {
        attackStart.isFinite && releaseEnd.isFinite && attackStart >= 0
            && attackStart < time && time < release && release < releaseEnd
    }
}
struct ExportPedal: Codable, Equatable {
    let time: Double
    let value: Double
    let sourceID: String?
}
struct ExportTempo: Codable, Equatable {
    let time: Double
    let bpm: Double
    let endTime: Double?
    let endBPM: Double?
}
struct ExportMeasure: Codable {
    let number: Int
    let index: Int
    let occurrence: Int
    let time: Double
    let end: Double
    let beats: Int
    let beatType: Int
}
struct ExportSource: Codable {
    let url: String
    let scoreURL: String
    let license: String
    let edition: String
    let changes: String
    let sha256: String
    let nativePlanID: String
    var planSHA256: String? = nil
    let order: String
    let approximations: [String]
    let unplannedFingerings: [String: Int]
    let presentationIssues: [String: Int]
    let releaseIssues: [String: Int]
    var handAllocation: ExportHandAllocation? = nil
    var motionEvidenceInvalidation: ExportMotionInvalidation? = nil
    let interpretationProfile: String
    let physicalKeyPlanSchemaVersion: Int
    let jointPlanning: PianoPerformancePlanningConfiguration
}
struct ExportPiece: Codable {
    let id: String
    let title: String
    let subtitle: String
    let composer: String
    let bpm: Double
    let key: String
    let leadInSeconds: Double
    let duration: Double
    let notes: [ExportNote]
    let pedals: [ExportPedal]
    let tempos: [ExportTempo]
    let measures: [ExportMeasure]
    var source: ExportSource
    let performanceSchemaVersion: Int
    let logicalNotes: [ExportLogicalNote]
}

@main
private struct PerformanceExport {
    static func main() async {
        do { try await run() }
        catch {
            if let failure = error as? PianoPerformancePlanningFailure,
               case let .search(diagnostic) = failure {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                if let bytes = try? encoder.encode(diagnostic) {
                    FileHandle.standardError.write(bytes + Data("\n".utf8))
                }
            }
            var message = error.localizedDescription
            if let native = error as? ScorePreparationError {
                switch native {
                case let .unexpected(stage, reason): message = "Native preparation failed at \(stage): \(reason)"
                case let .xmlParseFailed(line, column, reason):
                    message = "Native MusicXML parse failed at \(line.map(String.init) ?? "?"):\(column.map(String.init) ?? "?"): \(reason)"
                default: break
                }
            }
            FileHandle.standardError.write(Data((message + "\n").utf8))
            Darwin.exit(1)
        }
    }

    private static func run() async throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "--validate-performer", arguments.count == 2 {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            do {
                let result = try RecitalPerformerPackage.validate(directory: URL(fileURLWithPath: arguments[1], isDirectory: true))
                let report = ["status": "package-valid", "title": result.performer.title,
                              "modelSHA256": result.performer.model.sha256, "pianoSHA256": result.pianoSHA256]
                FileHandle.standardOutput.write(try encoder.encode(report) + Data("\n".utf8))
            } catch let issue as RecitalPerformerPackage.Issue {
                FileHandle.standardOutput.write(try encoder.encode(issue) + Data("\n".utf8))
                Darwin.exit(1)
            }
            return
        }
        if arguments.first == "--recital-plan" {
            try await SourceCandidate.run(Array(arguments.dropFirst()), mode: .plan)
            return
        }
        if arguments.first == "--recital-performance" {
            try await SourceCandidate.run(Array(arguments.dropFirst()), mode: .performance)
            return
        }
        if arguments.first == "--source-candidate" {
            try await SourceCandidate.run(Array(arguments.dropFirst()))
            return
        }
        if arguments.first == "--fingering-probe" {
            try FingeringProbe.run(Array(arguments.dropFirst()))
            return
        }
        throw PerformancePreparation.failure("Usage: PerformanceExport --validate-performer <directory> | --source-candidate | --recital-plan | --recital-performance | --fingering-probe")
    }
}
