import Foundation
import PianoPerformance
import RecitalAssets

enum RecitalWholeMotionPreview {
    typealias Motion = RecitalNativeMotionGeneration

    struct Take: Sendable {
        let samples: [RecitalEventMotion.Sample]
        let export: Motion.ResearchExport
    }

    static func performanceURL(for performer: String, generatedAt: Date, in directory: URL,
                               timeZone: TimeZone = .current) -> URL {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.calendar = Calendar(identifier: .gregorian)
        stamp.timeZone = timeZone
        stamp.dateFormat = "yyyy-MM-dd HH-mm"
        let minute = directory.appending(path: "\(performer) · \(stamp.string(from: generatedAt)).hpperformance")
        guard FileManager.default.fileExists(atPath: minute.path) else { return minute }
        stamp.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return directory.appending(path: "\(performer) · \(stamp.string(from: generatedAt)).hpperformance")
    }

    static func author(engine: Motion.Engine, stage: LoadedRecitalStage, request: Motion.Request,
                       observeRoute: ((RecitalEventMotion.RouteObservation) throws -> Void)? = nil,
                       checkBudget: () throws -> Void) throws -> Take {
        guard request.window == 0...request.duration else {
            throw Motion.Failure.input("A whole preview requires the whole musical clock")
        }
        let review = try engine.gestureReview(request: request, stage: stage)
        let intent = try RecitalEventMotion.gestureScore(review.hands, request: request, geometry: stage.geometry,
            keyboard: engine.keyboard, duration: request.duration, checkBudget: checkBudget)
        var knots = [intent.clock.startIndex]
        for index in intent.clock.indices.dropFirst() {
            if index == intent.clock.count - 1 || intent.goals.contains(where: { $0[index].anchor })
                || intent.clock[index] - intent.clock[knots[knots.count - 1]] >= 1.0 / 24 {
                knots.append(index)
            }
        }
        let samples = try RecitalEventMotion.author(review.hands,
            intent.goals.map { goals in knots.map { goals[$0] } }, knots.map { intent.clock[$0] },
            repeating: intent.repeating, evidence: { _, _ in nil }, observeRoute: observeRoute, checkBudget: checkBudget)
        let times = Set(samples.map(\.time))
        guard samples.first?.time == 0, samples.last?.time == request.duration,
              request.events.allSatisfy({ note in
                  [note.start, note.strike, note.release, note.end].allSatisfy(times.contains)
              }) else { throw Motion.Failure.input("The preview omits mechanical events") }

        let columns = Dictionary(uniqueKeysWithValues: engine.rig.rest.jointNames.enumerated().map {
            ($0.element, $0.offset)
        })
        let ordered = try review.paths.map { name in
            guard let index = columns[name] else { throw Motion.Failure.missingBinding }
            return index
        }
        let frames: [RecitalCompleteMotionDocument.Pose] = try samples.map { sample in
            try checkBudget()
            let worlds = try engine.kinematics.pose(values: sample.values, points: []).worldMatrices
            let joints = try engine.rig.nativeOutput(worlds: worlds).joints
            return .init(time: sample.time, joints: ordered.map { joints[$0] }, morphs: review.morphs)
        }
        guard let interval = zip(frames, frames.dropFirst()).map({ $1.time - $0.time }).max() else {
            throw Motion.Failure.input("The preview has no playable intervals")
        }
        struct ProvenanceTrack: Encodable { let times: [Double]; let values: [[Double]] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let bytes = try encoder.encode(ProvenanceTrack(times: samples.map(\.time), values: samples.map(\.values)))
        let export = Motion.ResearchExport(title: stage.configuration.performer.title,
            identities: request.identities, provenance: .init(sourceMotionSHA256: RecitalStageResources.digest(bytes),
                method: "同谱同版原生手势作者，保留机械音事件的低密度观感预览。",
                morphs: "保持该人物实际静态绑定", limitations: ["尚未通过严格手部几何复验。"]),
            maximumFrameInterval: interval.nextUp, binding: review.binding, frames: frames)
        return .init(samples: samples, export: export)
    }
}
