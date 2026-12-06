import Foundation
import Darwin
import CryptoKit
import MusicXML
import Practice
import Diagnostics

let exportPrototypeRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
let exportKeyboardGeometryURL = exportPrototypeRoot.appendingPathComponent("public/assets/r1/piano-geometry.json")

private struct ExportKeyboardGeometry: Decodable {
    struct Key: Decodable { let midi: Int; let black: Bool; let x: Double }
    let version: Int
    let units: String
    let keys: [Key]
}

func exportKeyboardLayout(from data: Data? = nil) throws -> PianoFingeringKeyboardLayout {
    let geometry = try JSONDecoder().decode(ExportKeyboardGeometry.self,
        from: data ?? Data(contentsOf: exportKeyboardGeometryURL))
    let keys = geometry.keys.sorted { $0.midi < $1.midi }
    guard geometry.version == 1, geometry.units == "metres", keys.map(\.midi) == Array(21...108),
          keys.allSatisfy({ $0.x.isFinite && $0.black == [1, 3, 6, 8, 10].contains($0.midi % 12) }),
          zip(keys, keys.dropFirst()).allSatisfy({ left, right in left.x < right.x }) else {
        throw NSError(domain: "PerformanceExport", code: 4,
            userInfo: [NSLocalizedDescriptionKey: "Invalid canonical 88-key geometry"])
    }
    return PianoFingeringKeyboardLayout(keys: keys.map {
        .init(midiNote: $0.midi, kind: $0.black ? .black : .white, localX: $0.x)
    })
}

func prepareExportSource(at input: URL, interpretationProfileID: String? = nil,
                         requireMechanicalSourceSupport: Bool = false) async throws -> PreparedPractice {
    let options: PracticePreparationOptions
    switch interpretationProfileID {
    case nil, MusicXMLInterpretationProfile.generic.id: options = .referencePlayback
    case MusicXMLInterpretationProfile.r1PianoReference.id: options = .r1ReferencePlayback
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
    let writtenPitch: ScorePerformanceWrittenPitch?
    let midiNote: Int
    let velocityResolution: ScorePerformanceVelocityResolution
    let staff: Int
    let voice: Int
    let handAssignment: ScoreHandAssignment
    let fingerings: [MusicXMLFingering]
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
    let writtenPitch: ScorePerformanceWrittenPitch?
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

    // Engineering gates shared with motion.ts, not physiological limits.
    static let current = WristMotionContract(kind: "wrist-quintic/v2",
        maximumPlaybackRate: 1.25, maximumLinearMetersPerSecond: 2.5,
        maximumAngularRadiansPerSecond: 6, commonWristRotationToleranceRadians: 1e-4,
        commonWristPositionToleranceMeters: 0.00005, quinticPeakFactor: 1.875)
    static let mechanical = WristMotionContract(kind: "wrist-quintic/v3",
        maximumPlaybackRate: 1.25, maximumLinearMetersPerSecond: 2.5,
        maximumAngularRadiansPerSecond: 6, commonWristRotationToleranceRadians: 1e-4,
        commonWristPositionToleranceMeters: 0.00005, quinticPeakFactor: 1.875,
        maximumFingerAngularRadiansPerSecond: 12)
}

private func wristDistance(_ a: [Double], _ b: [Double]) -> Double {
    sqrt(zip(a, b).reduce(0) { $0 + pow($1.1 - $1.0, 2) })
}

private func validWristQuaternion(_ value: [Double]) -> Bool {
    value.count == 4 && value.allSatisfy(\.isFinite)
        && abs(value.reduce(0) { $0 + $1 * $1 } - 1) <= 1e-5
}

private func wristQuaternionAngle(_ a: [Double], _ b: [Double]) -> Double {
    let norm = sqrt(a.reduce(0) { $0 + $1 * $1 } * b.reduce(0) { $0 + $1 * $1 })
    let dot = zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
    return 2 * acos(min(1, abs(dot) / norm))
}

struct WristConstraints: Decodable {
    struct PerformanceSource: Decodable { let path: String; let sha256: String }
    struct Track: Decodable {
        struct Pose: Decodable {
            let sourceTime: Double
            let position: [Double]
            let rotation: [Double]
            let upPosition: [Double]
            let upRotation: [Double]
            let occurrenceIDs: [String]
            let upContactOccurrenceIDs: [String]
            let contactOccurrenceIDs: [String]
        }
        let hand: String
        let poses: [Pose]
    }
    let schemaVersion: Int
    let evidenceKind: String?
    let motionContract: WristMotionContract?
    let performanceSource: PerformanceSource?
    let sourceReportSHA256: String
    let hashes: [String: String]
    let tracks: [Track]
}
func measuredWristTransfers(_ geometry: WristConstraints, notes: [ExportNote]) throws
    -> [String: PerformancePreparation.WristTransfer] {
    guard notes.allSatisfy({ !$0.hasExplicitMechanicalGates }) else {
        throw PerformancePreparation.failure("Explicit mechanical gates require schema 4 event evidence; legacy wrist-quintic/v2 cannot promote this input")
    }
    guard let contract = geometry.motionContract, contract == .current else {
        throw PerformancePreparation.failure("Wrist motion contract differs from the shared preparation contract")
    }
    let notesByID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
    var transfers: [String: PerformancePreparation.WristTransfer] = [:]
    var seen = Set<String>(), hands = Set<String>()
    for track in geometry.tracks {
        guard ["left", "right"].contains(track.hand), hands.insert(track.hand).inserted else {
            throw PerformancePreparation.failure("Wrist evidence must identify each playing hand once")
        }
        for (index, pose) in track.poses.enumerated() {
            guard pose.position.count == 3, pose.position.allSatisfy(\.isFinite),
                  pose.upPosition.count == 3, pose.upPosition.allSatisfy(\.isFinite),
                  validWristQuaternion(pose.rotation), validWristQuaternion(pose.upRotation),
                  pose.sourceTime.isFinite, !pose.occurrenceIDs.isEmpty,
                  index == 0 || track.poses[index - 1].sourceTime < pose.sourceTime,
                  pose.occurrenceIDs.allSatisfy({ id in
                      guard let note = notesByID[id] else { return false }
                      return note.hand == track.hand && seen.insert(id).inserted
                          && abs(note.time - pose.sourceTime) <= 1e-8
                  }) else {
                throw PerformancePreparation.failure("Invalid or mismatched wrist occurrence geometry; remeasure the selected allocation")
            }
            // The attack and its reverse release use the same measured endpoints, without a lift.
            let strokeDistance = wristDistance(pose.upPosition, pose.position)
            let strokeAngle = wristQuaternionAngle(pose.upRotation, pose.rotation)
            for duration in [0.035, 0.045] {
                let peakScale = contract.quinticPeakFactor * contract.maximumPlaybackRate / duration
                guard peakScale * strokeDistance <= contract.maximumLinearMetersPerSecond + 1e-8,
                      peakScale * strokeAngle <= contract.maximumAngularRadiansPerSecond + 1e-8 else {
                    throw PerformancePreparation.failure("Measured wrist stroke exceeds the shared wall-speed limits")
                }
            }
            for (phaseTime, ids) in [(pose.sourceTime - 0.035, pose.upContactOccurrenceIDs),
                                      (pose.sourceTime, pose.contactOccurrenceIDs)] {
                let active = notes.filter {
                    $0.hand == track.hand && $0.time <= pose.sourceTime + 1e-8
                        && $0.time - 0.035 <= phaseTime + 1e-8 && $0.release + 0.045 >= phaseTime - 1e-8
                }
                guard Set(ids).count == ids.count, Set(ids) == Set(active.map(\.id)),
                      active.allSatisfy({ $0.finger.map { (1...5).contains($0) } == true }),
                      Set(active.compactMap(\.finger)).count == active.count,
                      Set(active.map(\.midi)).count == active.count else {
                    throw PerformancePreparation.failure("Wrist phase contact identities or mechanical finger/key occupancy differ from the measured input")
                }
                guard active.allSatisfy({ $0.time >= pose.sourceTime - 1e-8 }) else {
                    throw PerformancePreparation.failure("Overlapping mechanical contacts require a constrained stroke; wrist-quintic/v2 cannot promote this input")
                }
            }
            guard index > 0 else { continue }
            let previous = track.poses[index - 1]
            // The preceding stroke has returned to up before the free transfer starts.
            let delta = zip(previous.upPosition, pose.upPosition).map { $1 - $0 }
            let distance = wristDistance(previous.upPosition, pose.upPosition)
            let angle = wristQuaternionAngle(previous.upRotation, pose.upRotation)
            let lift = min(0.028, 0.15 * distance)
            let derivativeBound = sqrt(delta[0] * delta[0] + delta[2] * delta[2]
                + pow(abs(delta[1]) + Double.pi * lift, 2))
            for id in pose.occurrenceIDs {
                transfers[id] = .init(precedingIDs: Set(previous.occurrenceIDs),
                    fromTime: previous.sourceTime, toTime: pose.sourceTime,
                    distance: distance, angle: angle, derivativeBound: derivativeBound)
            }
        }
    }
    guard seen == Set(notesByID.keys) else {
        throw PerformancePreparation.failure("Wrist evidence must cover every score occurrence")
    }
    return transfers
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
        guard arguments.count == 7 else {
            throw PerformancePreparation.failure("Usage: PerformanceExport source.musicxml output.json|--check-only wrist-transfers.json --performance-input measured.json --hand-policy native-source/v1|wide-chord-highest-note/v1")
        }
        let options = [(arguments[3], arguments[4]), (arguments[5], arguments[6])]
        guard Set(options.map(\.0)) == Set(["--performance-input", "--hand-policy"]) else {
            throw PerformancePreparation.failure("Both --performance-input and --hand-policy must be explicit")
        }
        let inputURL = URL(fileURLWithPath: arguments[0]).standardizedFileURL
        let checkOnly = arguments[1] == "--check-only"
        let outputURL = checkOnly ? nil : URL(fileURLWithPath: arguments[1]).standardizedFileURL
        let wristURL = URL(fileURLWithPath: arguments[2]).standardizedFileURL
        let performanceURL = URL(fileURLWithPath: options.first { $0.0 == "--performance-input" }!.1).standardizedFileURL
        let policy = options.first { $0.0 == "--hand-policy" }!.1
        try validateMusicXMLImportCandidate(at: inputURL)
        var snapshots: [URL: Data] = [:]
        for url in [inputURL, performanceURL, wristURL, exportKeyboardGeometryURL] {
            snapshots[url] = try Data(contentsOf: url)
        }
        let sourceBytes = snapshots[inputURL]!, performanceBytes = snapshots[performanceURL]!
        let wristBytes = snapshots[wristURL]!, keyboardBytes = snapshots[exportKeyboardGeometryURL]!
        let header = try JSONSerialization.jsonObject(with: wristBytes) as? [String: Any]
        if header?["schemaVersion"] as? Int == 4 {
            try await MechanicalWristEvents.run(sourceURL: inputURL, performanceURL: performanceURL,
                wristURL: wristURL, outputURL: outputURL, sourceBytes: sourceBytes,
                performanceBytes: performanceBytes, wristBytes: wristBytes, keyboardBytes: keyboardBytes, policy: policy)
            return
        }
        let geometry = try JSONDecoder().decode(WristConstraints.self, from: wristBytes)
        guard geometry.schemaVersion == 3, let measuredSource = geometry.performanceSource,
              let evidenceKind = geometry.evidenceKind, ["endpoints", "rendered-clip"].contains(evidenceKind),
              let motionContract = geometry.motionContract, motionContract == .current else {
            throw PerformancePreparation.failure("Regenerate wrist geometry with prepare_transfers.py (schema 3 with the current wall-speed motion contract)")
        }
        // Recorded source paths are provenance only: the caller supplies the actual measured bytes.
        guard measuredSource.sha256 == PerformancePreparation.hash(performanceBytes) else {
            throw PerformancePreparation.failure("Wrist evidence does not match --performance-input bytes")
        }
        let assetPaths = ["public/assets/r1/performer.glb", "public/assets/r1/performer-rig.json",
                          "public/assets/r1/piano.glb", "public/assets/r1/piano-geometry.json"]
        for path in assetPaths {
            let url = exportPrototypeRoot.appendingPathComponent(path)
            let data = try Data(contentsOf: url)
            guard geometry.hashes[path] == PerformancePreparation.hash(data) else {
                throw PerformancePreparation.failure("Stale wrist geometry asset: \(path)")
            }
            snapshots[url] = data
        }
        guard outputURL.map({ output in
            ([inputURL, performanceURL, wristURL] + assetPaths.map { exportPrototypeRoot.appendingPathComponent($0) })
                .allSatisfy({ !PerformancePreparation.sameFile(output, $0) })
        }) ?? true else {
            throw PerformancePreparation.failure("Output must not replace the source score, frozen performance input, wrist evidence or geometry assets")
        }
        let prepared = try await PerformancePreparation.prepare(sourceURL: inputURL, sourceBytes: sourceBytes,
            inputBytes: performanceBytes, keyboardBytes: keyboardBytes, policy: policy)
        guard prepared.valid else {
            throw PerformancePreparation.failure("Selected hand policy has unresolved fingering/contact constraints")
        }
        var result = prepared.piece
        let changedMeasuredFingers = zip(prepared.measuredNotes, result.notes).filter {
            $0.id != $1.id || $0.hand != $1.hand || $0.finger != $1.finger
        }
        guard changedMeasuredFingers.isEmpty else {
            throw PerformancePreparation.failure("Replanned measured hand/finger identity differs for \(changedMeasuredFingers.count) notes; prepare and remeasure the selected candidate before using wrist evidence")
        }
        let layout = prepared.layout
        let wristTransfers = try measuredWristTransfers(geometry, notes: result.notes)

        try PerformancePreparation.preparePhysicalReleases(&result, layout: layout,
            evidence: .measuredWrists(wristTransfers, motionContract))
        result.source.releaseInitialization = nil
        let resolutions = try PerformancePreparation.resolveFingers(&result.notes,
            nativeContacts: prepared.nativeContacts, layout: layout)
        let (_, issues) = PerformancePreparation.audit(result.notes, layout: layout)
        guard resolutions.allSatisfy({ $0.unplannedReason == nil }), issues.isEmpty else {
            throw PerformancePreparation.failure("Recomputed releases have unresolved native fingering/contact constraints; no output written")
        }
        result.source.transferGeometry = TransferGeometrySource(file: wristURL.lastPathComponent,
            sha256: PerformancePreparation.hash(wristBytes), sourceReportSHA256: geometry.sourceReportSHA256,
            baselineScoreSHA256: measuredSource.sha256,
            performerSHA256: geometry.hashes["public/assets/r1/performer.glb"]!,
            averageTravelMetersPerSecond: 1.2, minimumContactSeconds: 0.035, fixedPreparationSeconds: 0.125,
            evidenceKind: evidenceKind, motionContract: motionContract)
        result.source.motionEvidenceInvalidation = .init(
            reason: "Actual hands, physical releases and native fingerings were recomputed. Wrist evidence names the measured input; validate a fresh full clip against these output notes.",
            previousTransferSHA256: PerformancePreparation.hash(wristBytes), requiresFreshWristAndClip: true)
        guard try snapshots.allSatisfy({ try Data(contentsOf: $0.key) == $0.value }) else {
            throw PerformancePreparation.failure("An input changed during export; no output written")
        }
        if checkOnly {
            let changed = zip(prepared.measuredNotes, result.notes).filter { before, after in
                before.id != after.id || before.hand != after.hand || before.finger != after.finger
                    || abs(before.time - after.time) > 1e-8 || abs(before.release - after.release) > 1e-8
                    || abs(before.physicalRelease - after.physicalRelease) > 1e-8
                    || abs(before.duration - after.duration) > 1e-8
            }
            guard changed.isEmpty else {
                let sample = changed.prefix(8).map { "\($0.0.id): \($0.0.hand)/\($0.0.finger ?? 0)/\($0.0.release) -> \($0.1.hand)/\($0.1.finger ?? 0)/\($0.1.release)" }.joined(separator: "; ")
                throw PerformancePreparation.failure("Not a fixed point: \(changed.count) hand/finger/release facts change; export a new candidate and remeasure it. \(sample)")
            }
            print("Fixed point verified; no output written. Performance: \(measuredSource.sha256); wrist evidence: \(PerformancePreparation.hash(wristBytes)); kind: \(evidenceKind).")
            print("This verifies discrete release/fingering consistency only; a fresh matching full clip and continuous surface review remain required.")
            return
        }
        let destination = outputURL!
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(result)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: destination, options: .atomic)
        print("Exported \(result.notes.count) notes using \(policy); \(result.source.handAllocation!.transferredOccurrenceIDs.count) actual-hand transfers; no discrete contact issues.")
        print("Measured input: \(measuredSource.sha256); output: \(PerformancePreparation.hash(bytes)); fresh full clip validation required.")
    }
}
