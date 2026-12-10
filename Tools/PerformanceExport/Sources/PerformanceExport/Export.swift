import Foundation
import MusicCore
import Darwin
import CryptoKit
import MusicXML
import Practice
import Diagnostics

let exportRepositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let exportKeyboardGeometryURL = exportRepositoryRoot.appendingPathComponent("scripts/recital/public/assets/r1/piano-geometry.json")
let exportHistoricalFixtureURL = exportRepositoryRoot.appendingPathComponent("Tools/PerformanceExport/Fixtures/historical-satie-performance.json")

func exportKeyboardLayout(from data: Data? = nil) throws -> PianoFingeringKeyboardLayout {
    try PianoFingeringKeyboardLayout.fromPianoGeometry(data ?? Data(contentsOf: exportKeyboardGeometryURL))
}

func prepareExportSource(at input: URL, interpretationProfileID: String? = nil,
                         requireMechanicalSourceSupport: Bool = false,
                         pianoPerformancePlanning: PianoPerformancePlanningRequest? = nil) async throws -> PreparedPractice {
    let options: PracticePreparationOptions
    switch interpretationProfileID {
    case nil, MusicXMLInterpretationProfile.generic.id: options = .referencePlayback
    case MusicXMLInterpretationProfile.r1PianoReference.id:
        options = .init(scoreOrder: PracticePreparationOptions.r1ReferencePlayback.scoreOrder,
            interpretationProfile: .r1PianoReference, pianoPerformancePlanning: pianoPerformancePlanning)
    default: throw PerformancePreparation.failure("Unsupported interpretation profile")
    }
    if requireMechanicalSourceSupport || interpretationProfileID == MusicXMLInterpretationProfile.r1PianoReference.id {
        try SourceCandidate.validateSourceTimingSupport(at: input)
    }
    return try await PracticePreparationService(diagnosticsReporter: ExportDiagnostics()).prepare(
        songID: UUID(uuidString: "DF4C6C32-22C2-4E8A-AB4B-55B6A58D2211")!,
        from: input, file: ImportedMusicXMLFile(fileName: input.lastPathComponent, storedURL: input,
            importedAt: Date(timeIntervalSince1970: 0)),
        options: options)
}

private struct ExportDiagnostics: DiagnosticsReporting {
    func recordSystem(_ event: DiagnosticEvent) {}
    func record(_ event: DiagnosticEvent) async -> DiagnosticRecordResult {
        DiagnosticRecordResult(persistedForExport: false)
    }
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
    var time: Double
    let nativeTime: Double
    var duration: Double
    let nativeRelease: Double
    var release: Double
    var physicalRelease: Double
    var releaseSource: String
    var transferTargets: [String]?
    var transferKind: String?
    var transferPreparationSeconds: Double?
    var transferDistanceMeters: Double?
    var transferWristDistanceMeters: Double?
    var transferWristAngleRadians: Double?
    var transferDerivativeBoundMeters: Double?
    var transferAirSeconds: Double?
    var releaseIssue: String?
    var soundOff: Double
    let velocity: Double
    var hand: String
    let measure: Int
    let staff: Int
    let voice: Int
    let tick: Int
    let offTick: Int
    let writtenOnTick: Int?
    let writtenOffTick: Int?
    let writtenPitch: ScoreWrittenPitch?
    let timingProvenance: [ScorePerformanceProvenance]?
    let velocityResolution: ScorePerformanceVelocityResolution?
    var finger: Int?
    var fingeringSource: String?
    var unplannedReason: String?
    var presentationIssue: String?
    var sourceHandAssignment: ScoreHandAssignment? = nil
    var performanceHandAssignment: ScoreHandAssignment? = nil
    var handAssignmentReason: String? = nil
    var attackStart: Double? = nil
    var releaseEnd: Double? = nil
    var attackEventID: String? = nil
    var attackEventIDs: [String]? = nil
    var owners: [ExportPhysicalOwner]? = nil
    var handSourceEventID: String? = nil
    var rearmForEventID: String? = nil
    var physicalProvenance: [ScorePerformanceProvenance]? = nil

    var mechanicalStart: Double { attackStart ?? time - 0.035 }
    var mechanicalEnd: Double { releaseEnd ?? release + 0.045 }
    var hasExplicitMechanicalGates: Bool { attackStart != nil && releaseEnd != nil }
    var validMechanicalGates: Bool {
        if attackStart == nil && releaseEnd == nil { return true }
        guard let attackStart, let releaseEnd else { return false }
        return attackStart.isFinite && releaseEnd.isFinite && attackStart >= 0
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
struct WristMotionContract: Codable, Equatable, Sendable {
    let kind: String
    let maximumPlaybackRate: Double
    let maximumLinearMetersPerSecond: Double
    let maximumAngularRadiansPerSecond: Double
    let commonWristRotationToleranceRadians: Double
    let commonWristPositionToleranceMeters: Double
    let quinticPeakFactor: Double
    var maximumFingerAngularRadiansPerSecond: Double? = nil

    // Historical keyboard-distance diagnostic limits, not physiological limits.
    static let current = WristMotionContract(kind: "wrist-quintic/v2",
        maximumPlaybackRate: 1.25, maximumLinearMetersPerSecond: 2.5,
        maximumAngularRadiansPerSecond: 6, commonWristRotationToleranceRadians: 1e-4,
        commonWristPositionToleranceMeters: 0.00005, quinticPeakFactor: 1.875)

}

struct TransferGeometrySource: Codable {
    let file: String
    let sha256: String
    let sourceReportSHA256: String
    let baselineScoreSHA256: String
    let performerSHA256: String
    var averageTravelMetersPerSecond: Double? = nil
    var minimumContactSeconds: Double? = nil
    var fixedPreparationSeconds: Double? = nil
    var evidenceKind: String? = nil
    var motionContract: WristMotionContract? = nil
    var mechanicalEventCount: Int? = nil
}
struct ReleaseInitializationSource: Codable {
    let kind: String
    let inputPerformanceSHA256: String
    let keyboardSHA256: String
    let motionContract: WristMotionContract
    let status: String
    let unmeasured: [String]
}
struct ExportSource: Codable {
    let url: String
    let scoreURL: String
    let license: String
    let edition: String
    let changes: String
    let sha256: String
    let nativePlanID: String
    let order: String
    let approximations: [String]
    let unplannedFingerings: [String: Int]
    let presentationIssues: [String: Int]
    let releaseIssues: [String: Int]
    var transferGeometry: TransferGeometrySource?
    var handAllocation: ExportHandAllocation? = nil
    var motionEvidenceInvalidation: ExportMotionInvalidation? = nil
    var releaseInitialization: ReleaseInitializationSource? = nil
    var interpretationProfile: String? = nil
    var physicalKeyPlanSchemaVersion: Int? = nil
    var jointPlanning: PianoPerformancePlanningConfiguration? = nil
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
    var notes: [ExportNote]
    let pedals: [ExportPedal]
    let tempos: [ExportTempo]
    let measures: [ExportMeasure]
    var source: ExportSource
    var performanceSchemaVersion: Int? = nil
    var logicalNotes: [ExportLogicalNote]? = nil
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
            if let native = error as? PracticePreparationError {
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
        if arguments.first == "--recital-plan" {
            try await SourceCandidate.exportRecitalPlan(Array(arguments.dropFirst()))
            return
        }
        if arguments.first == "--source-candidate" {
            try await SourceCandidate.run(Array(arguments.dropFirst()))
            return
        }
        if let mode = arguments.first, ["--fingering-probe", "--hand-allocation-probe"].contains(mode) {
            if mode == "--fingering-probe" {
                try FingeringProbe.run(Array(arguments.dropFirst()))
            } else {
                try await HandAllocationProbe.run(Array(arguments.dropFirst()))
            }
            return
        }
        throw PerformancePreparation.failure("Usage: PerformanceExport --source-candidate | --recital-plan | --fingering-probe | --hand-allocation-probe")
    }
}
