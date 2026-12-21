#if DEBUG
import Foundation
import RecitalAssets
import PianoPerformance
import RealityKit
import simd
#if os(macOS)
@testable import HappyPianistMac
#else
@testable import HappyPianistAVP
#endif

/// Scoreless screening, not a physical force/contact proof. Associate the stroke
/// candidates with score events only after inference. Stream one series per
/// (fixed original pad material point, key); never switch the point to a per-frame minimum.
struct RecitalStrikeObservation {
    enum Measure: Equatable {
        case outside         // outside endpoint cap bounds; not evidence of release
        case ambiguous       // missing, contradictory or unsupported cap geometry/rate
        case free            // above raised top under a stable finite projection
        case swept(Double)   // normalized estimated depth, 0 < value < 1
        case bottomed        // point at/below full top; penetration magnitude ignored

        /// Straight secant approximation of the pivoted cap's top height.
        /// Caller verifies finite top membership at both poses and proper opposing
        /// orientation. For curved/ambiguous geometry use exact posed depths or flag unknown.
        static func fromGaps(raised: Double?, full: Double?, supportsTop: Bool = true) -> Self {
            guard supportsTop, let r = raised, let f = full, r.isFinite, f.isFinite, r < f
            else { return .ambiguous }
            if r >= 0 { return .free }
            if f <= 0 { return .bottomed }
            return .swept(-r / (f-r))
        }
    }

    struct Sample: Equatable {
        let t: Double
        let value: Measure
        var y: Double? = nil // actual piano-local height, not inferred depth
    }
    enum End: String, Codable { case released, slidOff, uncertain, cutOff }
    struct Stroke: Equatable, Codable {
        let previousFree: Double?
        let firstLoaded: Double
        let lastLoaded: Double
        let end: End
        let endTime: Double
        let downWitness: Bool
        let upWitness: Bool
        let maximum: Double
        let peakTime: Double
        // Temporal order is key: a high stationary point or a start in penetration is not a stroke.
        var attackWitness: Bool { previousFree != nil && downWitness }
        var releaseWitness: Bool { end == .released && upWitness }
    }

    private struct Load {
        var start, last, depth, maximum, peakTime, lastY: Double
        let previousFree: Double?
        var down = false
        var up = false
    }
    private var latestTime: Double?
    private var free: (time: Double, y: Double)?
    private var load: Load?

    /// Returns a completed load episode. Preserve invalid/missing observations as .ambiguous
    /// rather than connecting across them. Subdivide fast/near-tied frames, no timestamp dedup.
    mutating func consume(_ sample: Sample) -> Stroke? {
        guard sample.t.isFinite else { return invalidate() }
        if let last = latestTime, sample.t <= last { return invalidate() }
        latestTime = sample.t
        switch sample.value {
        case .free:
            guard let y = sample.y, y.isFinite else { return invalidate() }
            let observedRise = load.map { $0.up && y >= $0.lastY } == true
            let result = close(observedRise ? .released : .uncertain, at: sample.t)
            free = (sample.t, y)
            return result
        case .outside:
            free = nil
            return close(.slidOff, at: sample.t)
        case .ambiguous:
            return invalidate()
        case .swept(let depth):
            guard depth.isFinite, depth > 0, depth < 1, let y = sample.y, y.isFinite
            else { return invalidate() }
            ingest(depth, at: sample.t, y: y)
        case .bottomed:
            guard let y = sample.y, y.isFinite else { return invalidate() }
            ingest(1, at: sample.t, y: y)
        }
        return nil
    }

    private mutating func ingest(_ depth: Double, at time: Double, y: Double) {
        if var q = load {
            // Rising out of the key must go through a finite intermediate witness.
            // An increasing depth after a rebound opens a possible *partial* reattack,
            // not a new attack unless separately supported by mechanical evidence.
            // Cap slope alone can change inferred depth during a horizontal slide.
            if depth < q.depth && depth < 1 && y > q.lastY { q.up = true }
            if !q.up && depth > q.depth && y < q.lastY { q.down = true }
            if depth >= q.maximum {
                q.maximum = depth
                q.peakTime = time
                q.up = false
            }
            q.last = time
            q.depth = depth
            q.lastY = y
            load = q
        } else {
            load = .init(start: time, last: time, depth: depth, maximum: depth,
                         peakTime: time, lastY: y, previousFree: free?.time,
                         down: free.map { y < $0.y } == true && depth < 1)
            free = nil
        }
    }

    private mutating func close(_ reason: End, at time: Double) -> Stroke? {
        guard let q = load else { return nil }
        load = nil
        return .init(previousFree: q.previousFree, firstLoaded: q.start, lastLoaded: q.last,
                     end: reason, endTime: time, downWitness: q.down, upWitness: q.up,
                     maximum: q.maximum, peakTime: q.peakTime)
    }
    private mutating func invalidate() -> Stroke? {
        free = nil
        return close(.uncertain, at: latestTime ?? 0)
    }
    mutating func interrupt() -> Stroke? { invalidate() }
    mutating func finish() -> Stroke? { close(.cutOff, at: latestTime ?? 0) }

    static func infer(_ samples: [Sample]) -> [Stroke] {
        var analyzer = RecitalStrikeObservation()
        var output = samples.compactMap { analyzer.consume($0) }
        if let final = analyzer.finish() { output.append(final) }
        return output
    }
}


/// Geometry-only observer for a single continuous decoder window.
/// Input deliberately has no score, event IDs or played key depths.
struct RecitalStrikeProbe {
    typealias Stroke = RecitalStrikeObservation.Stroke
    typealias Measure = RecitalStrikeObservation.Measure

    struct Point: Hashable, Encodable {
        let pad: Int
        let sourcePart: RecitalNativePartID
        let sourceVertex: Int
        let midi: Int
    }
    struct Episode: Encodable {
        let point: Point
        let stroke: Stroke
    }
    private struct Key {
        let midi: Int
        let raised: PianoContactGeometry.KeyCap
        let held: PianoContactGeometry.KeyCap
        var low: SIMD3<Double> { simd_min(raised.minimum, held.minimum) }
        var high: SIMD3<Double> { simd_max(raised.maximum, held.maximum) }
    }
    private let pads: [RecitalNativeHandRig.FingerPad]
    private let keys: [Key]
    private var tracks: [Point: RecitalStrikeObservation] = [:]
    private(set) var episodes: [Episode] = []
    private(set) var splitBefore: [Double] = []

    init(pads: [RecitalNativeHandRig.FingerPad],
         raised: [RecitalPianoContactSurface.PosedKey],
         held: [RecitalPianoContactSurface.PosedKey]) {
        self.pads = pads
        keys = zip(raised, held).map { .init(midi: $0.midi, raised: $0.cap, held: $1.cap) }
    }

    mutating func observe(_ surfaces: [RecitalSkinSurface.Surface], at time: Double,
                          breakBefore: Bool) throws {
        if breakBefore {
            splitBefore.append(time)
            for (point, var track) in tracks {
                if let stroke = track.interrupt() {
                    episodes.append(.init(point: point, stroke: stroke))
                }
            }
            tracks.removeAll(keepingCapacity: true)
        }

        var next: [Point: RecitalStrikeObservation] = [:]
        next.reserveCapacity(tracks.count)
        for (index, pad) in pads.enumerated() {
            let positions = pad.vertices.map { SIMD3<Double>(surfaces[$0.part].positions[$0.index]) }
            var normals = Array(repeating: SIMD3<Double>.zero, count: positions.count)
            for face in pad.triangles {
                let a = positions[face.x], b = positions[face.y], c = positions[face.z]
                let n = simd_cross(b - a, c - a)
                normals[face.x] += n; normals[face.y] += n; normals[face.z] += n
            }
            let low = positions.reduce(SIMD3<Double>(repeating: .infinity), simd_min)
            let high = positions.reduce(SIMD3<Double>(repeating: -.infinity), simd_max)
            for key in keys {
                let minimum = key.low, maximum = key.high
                if high.x < minimum.x || low.x > maximum.x || high.z < minimum.z || low.z > maximum.z { continue }
                for (j, p) in positions.enumerated() {
                    if p.x < minimum.x || p.x > maximum.x || p.z < minimum.z || p.z > maximum.z { continue }
                    let a = try key.raised.verticalContact(at: p)
                    let b = try key.held.verticalContact(at: p)
                    let vertex = pad.vertices[j]
                    let point = Point(pad: index, sourcePart: vertex.sourcePart,
                                      sourceVertex: vertex.sourceIndex, midi: key.midi)
                    let normal = normals[j]
                    let supported = a.map { simd_dot(normal, $0.geometricNormal) < 0 } == true
                                 && b.map { simd_dot(normal, $0.geometricNormal) < 0 } == true
                    let value = Measure.fromGaps(raised: a?.signedVerticalGapMeters,
                                                 full: b?.signedVerticalGapMeters, supportsTop: supported)
                    var track = tracks.removeValue(forKey: point) ?? RecitalStrikeObservation()
                    if let stroke = track.consume(.init(t: time, value: value, y: p.y)) {
                        episodes.append(.init(point: point, stroke: stroke))
                    }
                    if value != .ambiguous { next[point] = track }
                }
            }
        }
        for (point, var track) in tracks {
            if let stroke = track.consume(.init(t: time, value: .outside)) {
                episodes.append(.init(point: point, stroke: stroke))
            }
        }
        tracks = next
    }

    mutating func finish() -> [Episode] {
        for (point, var track) in tracks {
            if let stroke = track.finish() {
                episodes.append(.init(point: point, stroke: stroke))
            }
        }
        tracks.removeAll()
        return episodes.sorted {
            ($0.stroke.firstLoaded, $0.point.pad, $0.point.midi,
             $0.point.sourcePart.modelID, $0.point.sourcePart.partID, $0.point.sourceVertex)
          < ($1.stroke.firstLoaded, $1.point.pad, $1.point.midi,
             $1.point.sourcePart.modelID, $1.point.sourcePart.partID, $1.point.sourceVertex)
        }
    }
}
/// Necessary rate bounds on decoded endpoint motion, not a certificate of
/// peak velocity or acceleration. Uses the 1.25× engineering check documented
/// in docs/testing.md (2.5 m/s wrist translation, 6 rad/s wrist, 12 rad/s digits),
/// not a product requirement or a generator-specific acceptance verdict.
struct RecitalStrikeRate {
    struct Sample {
        let wrists: [(position: SIMD3<Double>, rotation: simd_quatd)]
        let digits: [simd_quatd]
    }
    private let skinJoints: [RecitalSkinSurface.Joint]
    private let jointNames: [String]
    private let wrists: [Int]
    private let digits: [(joint: Int, parent: Int)]
    private let order: [Int]

    init(rig: RecitalNativeHandRig, binding: RecitalCompleteMotionDocument.Binding) throws {
        skinJoints = rig.skin.joints
        jointNames = rig.rest.jointNames
        let native = Dictionary(uniqueKeysWithValues: jointNames.enumerated().map { ($1, $0) })
        let byName = Dictionary(uniqueKeysWithValues: skinJoints.enumerated().map { ($1.name, $0) })
        let chains = RecitalSkinSurface.Hand.allCases.map(rig.semantics.chain)
        func indices(_ names: [String], in mapping: [String: Int]) throws -> [Int] {
            try names.map { name in
                guard let index = mapping[name] else { throw RecitalNativeHandRig.Failure.missingJoint(name) }
                return index
            }
        }
        order = try indices(skinJoints.map(\.name), in: native)
        wrists = try indices(chains.map { $0.arm[2] }, in: byName)
        let paths = try binding.jointPaths()
        let geometricParents = try binding.poseValidation().geometricParents
        let bindingIndices = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($1, $0) })
        digits = try chains.flatMap { $0.digits.flatMap { $0 } }.map { name in
            guard let j = byName[name], let b = bindingIndices[name],
                  let p = geometricParents[b], let parent = byName[paths[p]] else {
                throw RecitalNativeHandRig.Failure.invalidPose
            }
            return (j, parent)
        }
    }

    func measure(_ pose: RecitalSkinSurface.Pose) throws -> Sample {
        guard pose.jointNames == jointNames, let transforms = pose.nativeTransforms,
              transforms.count == jointNames.count, pose.jointTransforms.count == jointNames.count else {
            throw RecitalNativeHandRig.Failure.invalidPose
        }
        let locals = transforms.map { simd_normalize(simd_quatd(vector: SIMD4<Double>($0.rotation.vector))) }
        var matrices: [simd_float4x4] = []
        var rotations: [simd_quatd] = []
        for (index, joint) in skinJoints.enumerated() {
            let column = order[index]
            matrices.append((joint.parent.map { matrices[$0] } ?? pose.modelToOutput) * pose.jointTransforms[column])
            rotations.append(joint.parent.map { rotations[$0] * locals[column] } ?? locals[column])
        }
        // An imported local rotation can include motion from other finger segments.
        return .init(wrists: wrists.map {
            let p = matrices[$0].columns.3
            return (SIMD3(Double(p.x), Double(p.y), Double(p.z)), simd_normalize(rotations[$0]))
        }, digits: digits.map { simd_normalize(rotations[$0.parent].inverse * rotations[$0.joint]) })
    }

    func canConnect(_ a: Sample, _ b: Sample, elapsed: Double) -> Bool {
        let dt = elapsed / 1.25
        guard dt.isFinite, dt > 0 else { return false }
        func angle(_ u: simd_quatd, _ v: simd_quatd) -> Double {
            if u.vector == v.vector || u.vector == -v.vector { return 0 }
            let relative = v * u.inverse
            return 2 * atan2(simd_length(relative.imag), abs(relative.real))
        }
        return zip(a.wrists, b.wrists).allSatisfy { u, v in
            simd_distance(u.position, v.position) <= 2.5 * dt && angle(u.rotation, v.rotation) <= 6 * dt
        } && zip(a.digits, b.digits).allSatisfy { angle($0, $1) <= 12 * dt }
    }
}
#endif
