#if os(macOS) && HAPPYPIANIST_MAC_LOCAL_RESEARCH
import Foundation
import MIDIFile
import RecitalAssets

/// A private reconstruction, not an imported score or verified concert archive.
struct MacUnravelReplay: Sendable {
    static let title = "Unravel｜参考复刻"
    static let duration = 248.0
    static var local: URL? {
        let file = URL.applicationSupportDirectory.appending(path: "HappyPianist/UnravelReference/replay.json")
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    private struct Index: Decodable {
        let version: Int
        let timelineSHA256: String
        let motionSHA256: String
    }

    struct Timeline: Decodable, Sendable {
        struct Note: Decodable, Sendable {
            let id: Int
            let midi: Int
            let velocity: Int
            let onSeconds: Double
            let soundOffSeconds: Double
            let keyDownSeconds: Double
            let keyUpSeconds: Double
            let keyEventOwner: Bool
            let staffHint: Int
        }
        let schemaVersion: Int
        let referenceID: String
        let durationSeconds: Double
        let notes: [Note]
    }

    private struct Animation: Decodable {
        struct Identities: Decodable {
            let timeline: String
            let physicalConfiguration: String
        }
        let version: Int
        let kind: String
        let interpolation: String
        let title: String
        let identities: Identities
        let provenance: RecitalResearchMotion.Document.Provenance
        let maximumFrameInterval: Double
        let binding: RecitalCompleteMotionDocument.Binding
        let animatedJoints: [String]
        let rotationFrames: [RecitalRotationMotion.Frame]
    }

    let stageSHA256: String
    let keys: RecitalPianoMotion
    let midiData: Data
    let audioTracks: Int
    let rotations: RecitalRotationMotion

    @concurrent
    static func load(index url: URL, stage: LoadedRecitalStage) async throws -> Self {
        let decoder = JSONDecoder()
        let index = try decoder.decode(Index.self, from: read(url, maximum: 1_048_576))
        guard index.version == 1, stage.configuration.scope == .localResearch,
              let assets = stage.assets, stage.nativeImportContract != nil else {
            throw RecitalCompleteMotionError.identity
        }
        let root = url.deletingLastPathComponent()
        func asset(_ name: String, hash: String, maximum: Int) throws -> Data {
            let child = try RecitalArchiveLoader.containedURL(name, relativeTo: root, root: root)
            let data = try read(child, maximum: maximum)
            guard RecitalStageResources.digest(data) == hash else { throw RecitalArchiveError.hashMismatch(name) }
            return data
        }
        let timeline = try decoder.decode(Timeline.self,
            from: asset("unravel-timeline.json", hash: index.timelineSHA256, maximum: 4 * 1_048_576))
        let music = try prepare(timeline)
        let animation = try decoder.decode(Animation.self, from: asset("motion.json", hash: index.motionSHA256,
                                                                     maximum: RecitalResearchMotion.maximumFileBytes))
        let frames = animation.rotationFrames
        guard animation.version == 1, animation.kind == "reference-local-trs/v1", animation.title == title,
              animation.interpolation == RecitalPoseSampling.interpolation,
              animation.identities.timeline == index.timelineSHA256,
              animation.identities.physicalConfiguration == stage.configuration.physicalIdentity,
              RecitalSpatialAssets.isDigest(animation.provenance.sourceMotionSHA256),
              !animation.provenance.method.isEmpty, !animation.provenance.limitations.isEmpty
        else { throw RecitalCompleteMotionError.identity }
        guard (2...30_000).contains(frames.count), frames.first?.time == 0, frames.last?.time == duration,
              animation.maximumFrameInterval.isFinite, animation.maximumFrameInterval > 0,
              zip(frames, frames.dropFirst()).allSatisfy({ $1.time.isFinite && $1.time > $0.time
                  && $1.time - $0.time <= animation.maximumFrameInterval })
        else { throw RecitalCompleteMotionError.coverage }
        try animation.binding.validateAssets(assets)
        let rotations = try RecitalRotationMotion(binding: animation.binding, validation: animation.binding.poseValidation(),
                                                  animatedJoints: animation.animatedJoints, frames: frames)
        return Self(stageSHA256: stage.configurationSHA256, keys: music.keys, midiData: music.data,
                    audioTracks: music.tracks, rotations: rotations)
    }

    func pose(at time: Double) throws -> RecitalCompleteMotionDocument.Pose {
        try Task.checkCancellation()
        guard time.isFinite, (0...Self.duration).contains(time) else { throw RecitalCompleteMotionError.coverage }
        let frames = rotations.frames
        var lower = 0, upper = frames.count - 1
        while lower < upper {
            let middle = (lower + upper) / 2
            if frames[middle].time < time { lower = middle + 1 } else { upper = middle }
        }
        return try rotations.pose(at: time, upperIndex: lower)
    }

    static func prepare(_ timeline: Timeline) throws -> (keys: RecitalPianoMotion, data: Data, tracks: Int) {
        let notes = timeline.notes
        guard timeline.schemaVersion == 1, timeline.referenceID == "BV1UDCUzyEvT-p1",
              timeline.durationSeconds == duration, !notes.isEmpty,
              Set(notes.map(\.id)).count == notes.count else { throw Failure.timeline }
        for note in notes {
            guard (21...108).contains(note.midi), (1...127).contains(note.velocity),
                  note.onSeconds >= 0, note.onSeconds < note.soundOffSeconds, note.soundOffSeconds <= duration,
                  !note.keyEventOwner || (note.keyDownSeconds == note.onSeconds
                    && note.keyDownSeconds < note.keyUpSeconds && note.keyUpSeconds <= duration)
            else { throw Failure.timeline }
        }

        var strokes: [RecitalPianoMotion.Stroke] = []
        for group in Dictionary(grouping: notes.filter(\.keyEventOwner), by: \.midi).values {
            let ordered = group.sorted { $0.keyDownSeconds < $1.keyDownSeconds }
            func attackStart(_ i: Int) -> Double {
                let strike = ordered[i].keyDownSeconds
                let previous = i > 0 ? ordered[i - 1].keyDownSeconds : 0
                return max(0, strike - min(0.022, (strike - previous) / 4))
            }
            for (i, note) in ordered.enumerated() {
                let nextAttack = i + 1 < ordered.count ? attackStart(i + 1) : duration
                guard nextAttack > note.keyDownSeconds else { throw Failure.timeline }
                let end = min(note.keyUpSeconds + 0.024, nextAttack)
                let release = min(note.keyUpSeconds, end - min(0.018, (end - note.keyDownSeconds) / 4))
                strokes.append(.init(midi: note.midi, start: attackStart(i), strike: note.keyDownSeconds,
                                     leftHand: note.staffHint == 2, release: release, end: end))
            }
        }
        let keys = RecitalPianoMotion(referenceStrokes: strokes)

        // Separate samplers preserve both releases on overlapping voices.
        var tracks: [[MIDIFileChannelEvent]] = [[]]
        var releaseByPitch: [[Int: Double]] = [[:]]
        for note in notes.sorted(by: { ($0.onSeconds, $0.id) < ($1.onSeconds, $1.id) }) {
            let index: Int
            if let existing = releaseByPitch.firstIndex(where: { $0[note.midi, default: 0] <= note.onSeconds }) {
                index = existing
            } else {
                index = tracks.count
                tracks.append([])
                releaseByPitch.append([:])
            }
            releaseByPitch[index][note.midi] = note.soundOffSeconds
            tracks[index].append(.init(beat: note.onSeconds, status: 0x90,
                                       data1: UInt8(note.midi), data2: UInt8(note.velocity)))
            tracks[index].append(.init(beat: note.soundOffSeconds, status: 0x80, data1: UInt8(note.midi)))
        }
        let ordered = tracks.map { $0.sorted { ($0.beat, $0.status, $0.data1) < ($1.beat, $1.status, $1.data1) } }
        let bytes = try MIDIFileEncoder().encode(ticksPerQuarter: 24_000, quarterBPM: 60, tracks: ordered)
        return (keys, bytes, tracks.count)
    }

    private static func read(_ url: URL, maximum: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= maximum else {
            throw RecitalArchiveError.fileTooLarge
        }
        return try Data(contentsOf: url)
    }

    enum Failure: LocalizedError {
        case timeline
        var errorDescription: String? { "Unravel 的参考演奏时钟或音符无效。" }
    }
}
#endif
