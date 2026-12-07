import Foundation
import Practice
import RealityKit
import simd

/// One pose candidate for the existing recital pipeline. Music, rendering and final acceptance
/// remain with their existing owners. This value owns no RealityKit object or playback clock.
struct RecitalContactPlanner: Sendable {
    enum Failure: Error {
        case binding, initialPose, unsupportedCoordinateSpace, missingPad(String)
        case jointDomain(String), conflictingContacts, invalidTime, landingGeometry(Int), invalidPadRegion(String)
    }

    struct SourceVertex: Hashable, Sendable {
        let part: Int
        let vertex: Int
    }

    struct SourceTriangle: Hashable, Sendable {
        let part: Int
        let triangle: Int
    }

    struct PadRegion: Sendable {
        let markerName: String
        let hand: RecitalSkinSurface.Hand
        let marker: SourceVertex
        /// Original native vertices remain distinct; static equivalence is used only for adjacency.
        let vertices: [SourceVertex]
        let triangles: [SIMD3<Int>]
        let sourceTriangles: [SourceTriangle]
        let referenceTriangle: Int
        let barycentric: SIMD3<Double>
    }

    struct Contact: Sendable {
        let ids: [String]
        let hand: RecitalSkinSurface.Hand
        let finger: Int
        let midi: Int
        let region: PadRegion
    }

    struct SearchContact: Sendable {
        let contact: Contact
        /// Region vertex order into the unchanged flattened original clearance-material prefix.
        let materialPointIndices: [Int]
    }

    struct ContactMeasurement: Sendable {
        let contact: Contact
        let part: Int
        let triangle: Int
        let regionTriangle: Int
        let barycentric: SIMD3<Double>
        let position: SIMD3<Double>
        let normal: SIMD3<Double>
        let distanceMeters: Double
        let signedNormalGapMeters: Double
        let projectionInside: Bool
        let normalDot: Double
        let normalY: Double
    }

    struct SurfaceReview: Sendable {
        let part: Int
        let midi: Int
        let report: PianoSurfaceContactReview.Report
    }

    /// Existing whole-key posterior counters, identified by original hand part and posed MIDI.
    struct SurfaceDepthBound: Sendable {
        let part: Int
        let midi: Int
        let depthBoundFacetTests: Int
    }

    struct Progress: Sendable {
        let pass: Int
        /// Groups supplied for this pass, not active constraint rows.
        let clearanceGroupCount: Int
        /// Unique points in the clearance geometry, including original vertices and nonvertex witnesses.
        let materialPointCount: Int
        let iterations: Int
        let termination: PianoHandContactSolver.Termination
        let values: [Double]
        let sourceMorphRows: [[Double]]
        let objective: Double
        let maximumContactDistanceMeters: Double
        let maximumNormalViolation: Double
        let minimumSearchMarginLowerBoundMeters: Double?
        let maximumClearanceDeficitMeters: Double
        /// Accepted solver iterations, not sampled performance motion.
        let steps: [PianoHandContactSolver.StepTrace]
        /// Every actual shared trial from this pass, including unevaluated correction proposals.
        let constraintTrials: [PianoHandContactSolver.ConstraintTrialTrace]
        let contacts: [ContactMeasurement]
        let violatingTriangles: Int
        let unresolvedTriangles: Int
        let surfaceDepthBounds: [SurfaceDepthBound]
        let skinSurfaceReport: PianoSkinSurfaceReview.Report
    }

    /// ponytail: 仅保留最后一次调用的真实输入；共享值数组，不保存各轮几何历史。
    struct LastSearchInput: Sendable {
        let initialValues: [Double]
        let modelToContact: simd_double4x4
        let clearanceGeometry: PianoHandContactSolver.ClearanceGeometry
        /// Finite contact caps and complete obstacle bodies from the exact same posed key geometry.
        let posedKeys: [RecitalPianoContactSurface.PosedKey]
        let contacts: [SearchContact]
        let tangentialPreferences: [PianoHandContactSolver.TangentialPreference?]
    }

    struct Candidate: Sendable {
        let pose: RecitalCompleteMotionDocument.Pose
        let skinPose: RecitalSkinSurface.Pose
        let search: PianoHandContactSolver.Result
        let kinematics: PianoHandKinematics
        let initialValues: [Double]
        let lastSearchInput: LastSearchInput
        let progress: [Progress]
        let contacts: [ContactMeasurement]
        let surfaces: [SurfaceReview]
        let skinSurfaceReport: PianoSkinSurfaceReview.Report
        let passes: Int

        /// Only these particular finite-cap and whole-key, single-frame checks are covered.
        var keyboardContactChecksPass: Bool {
            contacts.allSatisfy {
                $0.projectionInside && $0.distanceMeters < 0.0004
                    && $0.normalDot <= -0.2 + 1e-8 && $0.normalY <= -0.2
            } && surfaces.allSatisfy { $0.report.status == .clear }
        }

        /// Same-frame original hand surfaces only; this does not cover body containment or motion between frames.
        var handSurfaceChecksPass: Bool { skinSurfaceReport.status == .clear }
        var staticHandChecksPass: Bool { keyboardContactChecksPass && handSurfaceChecksPass }
    }

    struct LandingInput: Sendable {
        let hand: RecitalSkinSurface.Hand
        let capIndex: Int
        let restPad: SIMD3<Double>
        let footprint: [SIMD3<Double>]
    }

    struct PreparationAnchor: Sendable {
        let hand: RecitalSkinSurface.Hand
        let joint: String
        let point: PianoHandKinematics.MaterialPoint
        let initial: SIMD3<Double>
        let target: SIMD3<Double>
        let actual: SIMD3<Double>
        let actualFloat: SIMD3<Double>
    }

    struct PreparationHand: Sendable {
        let hand: RecitalSkinSurface.Hand
        let requestedLiftMeters: Double
        let initialMinimumY: Double
        let initialFloatMinimumY: Double
        let finalMinimumY: Double
        let finalFloatMinimumY: Double
    }

    struct InitialPreparation: Sendable {
        let pose: RecitalCompleteMotionDocument.Pose
        let neutralPose: RecitalCompleteMotionDocument.Pose
        let armReference: RecitalCompleteMotionDocument.Pose
        let skinPose: RecitalSkinSurface.Pose
        let kinematics: PianoHandKinematics
        let search: PianoHandContactSolver.Result
        /// All original materials constrain numerical step length; preparation has no obstacle-search groups or surfaces.
        let clearanceGeometry: PianoHandContactSolver.ClearanceGeometry
        /// Actual posed keyboard geometry used for the separate height and whole-surface acceptance checks.
        let capTriangles: [[PianoContactGeometry.Triangle]]
        let modelToContact: simd_double4x4
        let highestCapY: Double
        let hands: [PreparationHand]
        let anchors: [PreparationAnchor]
        let surfaces: [SurfaceReview]
        let skinSurfaceReport: PianoSkinSurfaceReview.Report

        var readyForContactSearch: Bool {
            search.termination == .residualThresholdsReached
                && anchors.allSatisfy {
                    simd_distance($0.actual, $0.target) <= PianoHandContactSolver.contactDistanceScaleMeters
                        && simd_distance($0.actualFloat, $0.target) <= PianoHandContactSolver.contactDistanceScaleMeters
                }
                && hands.allSatisfy { $0.finalMinimumY > highestCapY && $0.finalFloatMinimumY > highestCapY }
                && surfaces.allSatisfy { $0.report.status == .clear }
                && skinSurfaceReport.status == .clear
        }
    }

    private struct MaterialEdge: Hashable {
        let lower: Int
        let upper: Int

        init(_ a: Int, _ b: Int) {
            lower = min(a, b)
            upper = max(a, b)
        }
    }

    private struct MaterialID: Hashable {
        let part: Int
        let vertices: [Int]
        let weights: [Double]
    }

    private struct ClearanceGroupID: Hashable {
        let part: Int
        let joint: Int
        let surfaceIndex: Int
    }

    private let performer: RecitalPerformerSkinBinding
    private let cmc: RecitalPerformerSkinBinding.CMCCorrectives
    private var skin: RecitalSkinSurface { performer.skin }
    private var binding: RecitalCompleteMotionDocument.Binding { performer.binding }
    private let piano: RecitalPianoContactSurface
    private let sourceOrder: [Int]
    private let shortNames: [String]
    private let indexes: [String: Int]
    private let rest: [PianoHandKinematics.Joint]
    let padRegions: [String: PadRegion]
    private let reviewers: [PianoSurfaceContactReview]
    private let skinReviewer: PianoSkinSurfaceReview

    init(performer: RecitalPerformerSkinBinding, piano: RecitalPianoContactSurface) throws {
        let skin = performer.skin, binding = performer.binding
        let paths = try binding.jointPaths()
        guard skin.joints.count == paths.count, Set(skin.joints.map(\.name)) == Set(paths),
              piano.keys.map(\.midi) == Array(21...108) else { throw Failure.binding }
        let source = Dictionary(uniqueKeysWithValues: paths.enumerated().map { ($0.element, $0.offset) })
        let sourceOrder = try skin.joints.map { joint -> Int in
            guard let index = source[joint.name] else { throw Failure.binding }
            return index
        }
        let names = sourceOrder.map { binding.joints[$0].name }
        let indexes = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, $0.offset) })
        let rest = zip(skin.joints, sourceOrder).map { joint, source in
            let value = binding.joints[source].rest
            return PianoHandKinematics.Joint(parent: joint.parent,
                translation: SIMD3(value.position), rotation: simd_quatd(vector: SIMD4(value.rotation)),
                scale: SIMD3(value.scale))
        }
        let padRegions = try Self.calibratePadRegions(skin: skin, rest: rest, jointNames: names)
        self.performer = performer
        self.cmc = try .init(performer: performer)
        self.piano = piano
        self.sourceOrder = sourceOrder
        self.shortNames = names
        self.indexes = indexes
        self.rest = rest
        self.padRegions = padRegions
        reviewers = try piano.keys.map { try .init(keyTriangles: $0.triangles) }
        skinReviewer = try skin.makeSurfaceReviewer()
    }

    func reviewSkinSurfaces(_ surfaces: [RecitalSkinSurface.Surface]) throws -> PianoSkinSurfaceReview.Report {
        guard surfaces.count == skin.parts.count,
              zip(surfaces, skin.parts).allSatisfy({ actual, source in
                  actual.id == source.id && actual.hand == source.hand
                      && actual.positions.count == source.positions.count && actual.triangles == source.triangles
              }) else { throw Failure.binding }
        return skinReviewer.review(vertices: surfaces.flatMap(\.positions))
    }

    static func calibratePadRegions(skin: RecitalSkinSurface, rest: [PianoHandKinematics.Joint],
                                    jointNames: [String]) throws -> [String: PadRegion] {
        guard rest.count == skin.joints.count, jointNames.count == rest.count,
              Set(jointNames).count == jointNames.count,
              zip(rest, skin.joints).allSatisfy({ $0.parent == $1.parent }),
              zip(jointNames, skin.joints).allSatisfy({ $0 == $1.name.split(separator: "/").last?.description }) else {
            throw Failure.binding
        }
        let indexes = Dictionary(uniqueKeysWithValues: jointNames.enumerated().map { ($0.element, $0.offset) })
        var zeroMorphs: [String: [String: Float]] = [:]
        for part in skin.parts {
            guard let group = part.morphGroupID else { continue }
            let row = Dictionary(uniqueKeysWithValues: part.morphs.map { ($0.name, Float.zero) })
            if let previous = zeroMorphs[group], previous != row { throw Failure.binding }
            zeroMorphs[group] = row
        }
        // Preserve the native Float morph/inverse-bind arithmetic before the sole Core Double rest LBS.
        // Distal-local signs are measured after this rest deformation; do not substitute a direct bind-space point.
        let materials = try skin.materialPoints(morphWeights: zeroMorphs)
        let neutral = try PianoHandKinematics(joints: rest, rotations: [])
            .evaluate(values: [], points: materials.flatMap { $0 })
        var offsets: [Int] = []
        var offset = 0
        for part in skin.parts { offsets.append(offset); offset += part.positions.count }

        let classes = skin.materialVertexIDs
        var regions: [String: PadRegion] = [:]
        for side in ["l", "r"] {
            let hand: RecitalSkinSurface.Hand = side == "l" ? .left : .right
            for digit in ["thumb", "index", "middle", "ring", "little"] {
                try Task.checkCancellation()
                let name = "\(digit)_tip_\(side)"
                guard let tip = indexes[name], let distal = indexes["\(digit)_3_\(side)"] else {
                    throw Failure.missingPad(name)
                }
                let tipPoint = position(neutral.worldMatrices[tip])
                let inverse = simd_inverse(neutral.worldMatrices[distal])
                let palmarVector = direction([0, 0, -1], neutral.worldMatrices[distal])
                let palmarLength = simd_length(palmarVector)
                guard palmarLength.isFinite, palmarLength > 0 else { throw Failure.binding }
                let palmar = palmarVector / palmarLength
                var closest: (vertex: SourceVertex, distance: Double)?
                var eligible: [(source: SourceTriangle, classes: SIMD3<Int>)] = []
                for (partIndex, part) in skin.parts.enumerated() where part.hand == hand {
                    let allowed = try part.positions.indices.map { vertex -> Bool in
                        let weight = materials[partIndex][vertex].influences.reduce(0.0) {
                            $0 + ($1.joint == distal ? $1.weight : 0)
                        }
                        let restPoint = neutral.pointPositions[offsets[partIndex] + vertex]
                        if weight > 0.5 {
                            let distance = simd_distance(restPoint, tipPoint)
                            if closest == nil || distance < closest!.distance {
                                closest = (.init(part: partIndex, vertex: vertex), distance)
                            }
                        }
                        // Author distal rigid skin, distal half-space, palmar half-space, and palmar-facing original faces.
                        // No posed key, target distance, world-down test, or chord-dependent radius selects this region.
                        guard weight > 0.99999 else { return false }
                        let local = point(restPoint, inverse)
                        guard local.x.isFinite, local.y.isFinite, local.z.isFinite else { throw Failure.binding }
                        return local.y >= 0 && local.z <= 0
                    }
                    for triangle in 0..<part.triangles.count / 3 {
                        let ids = (0..<3).map { Int(part.triangles[triangle * 3 + $0]) }
                        guard ids.allSatisfy({ allowed[$0] }) else { continue }
                        let points = ids.map { neutral.pointPositions[offsets[partIndex] + $0] }
                        let cross = simd_cross(points[1] - points[0], points[2] - points[0])
                        let length = simd_length(cross)
                        guard length.isFinite, length > 0 else { throw Failure.invalidPadRegion(name) }
                        guard simd_dot(cross / length, palmar) > 0 else { continue }
                        eligible.append((.init(part: partIndex, triangle: triangle),
                            SIMD3(classes[partIndex][ids[0]], classes[partIndex][ids[1]], classes[partIndex][ids[2]])))
                    }
                }
                guard let closest, closest.distance < 0.000002 else { throw Failure.missingPad(name) }
                let markerClass = classes[closest.vertex.part][closest.vertex.vertex]
                let seeds = eligible.indices.filter { index in
                    (0..<3).contains { eligible[index].classes[$0] == markerClass }
                }
                guard let first = seeds.first else { throw Failure.missingPad(name) }
                var edges: [MaterialEdge: [Int]] = [:]
                for (index, face) in eligible.enumerated() {
                    for corner in 0..<3 {
                        edges[.init(face.classes[corner], face.classes[(corner + 1) % 3]), default: []].append(index)
                    }
                }
                var connected: Set<Int> = [first], queue = [first], cursor = 0
                while cursor < queue.count {
                    let face = eligible[queue[cursor]]
                    cursor += 1
                    for corner in 0..<3 {
                        let edge = MaterialEdge(face.classes[corner], face.classes[(corner + 1) % 3])
                        for neighbor in edges[edge, default: []] where connected.insert(neighbor).inserted {
                            queue.append(neighbor)
                        }
                    }
                }
                // Multiple edge components touching only the marker cannot be selected arbitrarily.
                guard seeds.allSatisfy({ connected.contains($0) }) else { throw Failure.invalidPadRegion(name) }
                let faces = connected.sorted().map { eligible[$0].source }
                var vertexSet: Set<SourceVertex> = []
                for face in faces {
                    for corner in 0..<3 {
                        let vertex = Int(skin.parts[face.part].triangles[face.triangle * 3 + corner])
                        vertexSet.insert(.init(part: face.part, vertex: vertex))
                    }
                }
                let vertices = vertexSet.sorted { $0.part == $1.part ? $0.vertex < $1.vertex : $0.part < $1.part }
                let vertexIndexes: [SourceVertex: Int] = Dictionary(
                    uniqueKeysWithValues: vertices.enumerated().map { ($0.element, $0.offset) })
                let triangles = faces.map { face in
                    let ids = (0..<3).map { SourceVertex(part: face.part,
                        vertex: Int(skin.parts[face.part].triangles[face.triangle * 3 + $0])) }
                    return SIMD3(vertexIndexes[ids[0]]!, vertexIndexes[ids[1]]!, vertexIndexes[ids[2]]!)
                }
                guard let reference = faces.firstIndex(where: { face in
                    (0..<3).contains { classes[face.part][Int(skin.parts[face.part].triangles[face.triangle * 3 + $0])] == markerClass }
                }), let corner = (0..<3).first(where: {
                    let vertex = vertices[triangles[reference][$0]]
                    return classes[vertex.part][vertex.vertex] == markerClass
                }) else { throw Failure.missingPad(name) }
                var barycentric = SIMD3<Double>.zero
                barycentric[corner] = 1
                let region = PadRegion(markerName: name, hand: hand, marker: closest.vertex,
                    vertices: vertices, triangles: triangles, sourceTriangles: faces,
                    referenceTriangle: reference, barycentric: barycentric)
                try validatePadRegion(region, skin: skin)
                regions[name] = region
            }
        }
        return regions
    }

    static func validatePadRegion(_ region: PadRegion, skin: RecitalSkinSurface) throws {
        func valid(_ vertex: SourceVertex) -> Bool {
            skin.parts.indices.contains(vertex.part) && skin.parts[vertex.part].hand == region.hand
                && skin.parts[vertex.part].positions.indices.contains(vertex.vertex)
        }
        guard !region.markerName.isEmpty, valid(region.marker), region.vertices.count >= 3,
              region.vertices.allSatisfy(valid), Set(region.vertices).count == region.vertices.count,
              !region.triangles.isEmpty, region.triangles.count == region.sourceTriangles.count,
              region.triangles.indices.contains(region.referenceTriangle),
              Set(region.sourceTriangles).count == region.sourceTriangles.count,
              region.sourceTriangles == region.sourceTriangles.sorted(by: {
                  $0.part == $1.part ? $0.triangle < $1.triangle : $0.part < $1.part
              }) else { throw Failure.invalidPadRegion(region.markerName) }
        var used: Set<Int> = []
        for (ids, face) in zip(region.triangles, region.sourceTriangles) {
            guard skin.parts.indices.contains(face.part), skin.parts[face.part].hand == region.hand,
                  face.triangle >= 0, face.triangle < skin.parts[face.part].triangles.count / 3,
                  (0..<3).allSatisfy({ region.vertices.indices.contains(ids[$0]) }),
                  ids.x != ids.y, ids.y != ids.z, ids.z != ids.x else {
                throw Failure.invalidPadRegion(region.markerName)
            }
            for corner in 0..<3 {
                used.insert(ids[corner])
                guard region.vertices[ids[corner]] == SourceVertex(part: face.part,
                    vertex: Int(skin.parts[face.part].triangles[face.triangle * 3 + corner])) else {
                    throw Failure.invalidPadRegion(region.markerName)
                }
            }
        }
        guard used.count == region.vertices.count,
              let corner = (0..<3).first(where: { region.barycentric[$0] == 1 }),
              (0..<3).allSatisfy({ region.barycentric[$0] == ($0 == corner ? 1 : 0) }) else {
            throw Failure.invalidPadRegion(region.markerName)
        }
        let anchor = region.vertices[region.triangles[region.referenceTriangle][corner]]
        guard skin.materialVertexIDs[region.marker.part][region.marker.vertex]
            == skin.materialVertexIDs[anchor.part][anchor.vertex] else {
            throw Failure.invalidPadRegion(region.markerName)
        }
    }

    static func measureContacts(_ contacts: [Contact], skin: RecitalSkinSurface,
                                surfaces: [RecitalSkinSurface.Surface], caps: [PianoContactGeometry.KeyCap]) throws
        -> [ContactMeasurement] {
        guard caps.count == 88, surfaces.count == skin.parts.count,
              zip(surfaces, skin.parts).allSatisfy({ actual, source in
                  actual.id == source.id && actual.hand == source.hand
                      && actual.positions.count == source.positions.count && actual.triangles == source.triangles
                      && actual.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }
              }) else { throw Failure.binding }
        return try contacts.map { contact in
            guard (1...5).contains(contact.finger), (21...108).contains(contact.midi),
                  contact.hand == contact.region.hand else { throw Failure.binding }
            let digit = ["thumb", "index", "middle", "ring", "little"][contact.finger - 1]
            let side = contact.hand == .left ? "l" : "r"
            guard contact.region.markerName == "\(digit)_tip_\(side)" else { throw Failure.binding }
            try validatePadRegion(contact.region, skin: skin)
            let vertices = contact.region.vertices.map { SIMD3<Double>(surfaces[$0.part].positions[$0.vertex]) }
            let sample = try PianoHandContactSolver.measureContact(vertices: vertices,
                triangles: contact.region.triangles, cap: caps[contact.midi - 21])
            let face = contact.region.sourceTriangles[sample.triangleIndex]
            return .init(contact: contact, part: face.part, triangle: face.triangle,
                regionTriangle: sample.triangleIndex, barycentric: sample.capContact.skinBarycentric,
                position: sample.capContact.skinPoint, normal: sample.normal,
                distanceMeters: sample.capContact.distanceMeters,
                signedNormalGapMeters: sample.capContact.signedNormalGapMeters,
                projectionInside: sample.projectionInside,
                normalDot: simd_dot(sample.normal, sample.capContact.geometricNormal), normalY: sample.normal.y)
        }
    }

    private func neutralPose(body: RecitalCompleteMotionDocument.Pose) throws -> RecitalCompleteMotionDocument.Pose {
        try validateFixedGeometry(body)
        var joints = body.joints
        for side in ["l", "r"] {
            for digit in ["thumb", "index", "middle", "ring", "little"] {
                for segment in 1...3 {
                    guard let index = indexes["\(digit)_\(segment)_\(side)"] else { throw Failure.binding }
                    let source = sourceOrder[index], old = joints[source]
                    joints[source] = .init(position: old.position, rotation: binding.joints[source].rest.rotation,
                        scale: old.scale)
                }
            }
        }
        return try cmc.applying(to: .init(time: body.time, joints: joints, morphs: body.morphs))
    }

    func prepareInitial(at time: Double, performance: RecitalPerformance,
                        body: RecitalCompleteMotionDocument.Pose,
                        modelToPiano: simd_float4x4) throws -> InitialPreparation {
        try Task.checkCancellation()
        guard time.isFinite, time >= 0, time <= performance.duration else { throw Failure.invalidTime }
        let neutral = try neutralPose(body: body)
        let morphWeights = try performer.morphWeights(for: neutral)
        let modelMap = try Self.cartesianMatrix(modelToPiano)
        let depths = try RecitalPianoMotion(performance: performance).keyDepths(at: time)
        let posed = try piano.keys.map { try piano.posedKey(midi: $0.midi, depth: depths[$0.midi - 21]) }
        let caps = posed.map(\.cap)
        guard let highest = caps.map({ $0.maximum.y }).max(), highest.isFinite else { throw Failure.initialPose }
        let materials = try skin.materialPoints(morphWeights: morphWeights, cmcCorrections: cmc.materialCorrections)
        let points = materials.flatMap { $0 }
        let joints = sourceOrder.enumerated().map { index, source -> PianoHandKinematics.Joint in
            let value = neutral.joints[source]
            return .init(parent: rest[index].parent, translation: SIMD3(value.position),
                rotation: simd_quatd(vector: SIMD4(value.rotation)), scale: SIMD3(value.scale))
        }
        let base = try PianoHandKinematics(joints: joints, rotations: [], cmcDrivers: cmc.drivers)
        let before = try base.evaluate(values: [], points: points)
        let initialPositions = before.pointPositions.map { Self.point($0, modelMap) }
        func nativePose(_ frame: RecitalCompleteMotionDocument.Pose) -> RecitalSkinSurface.Pose {
            .init(jointNames: skin.joints.map(\.name),
                jointTransforms: sourceOrder.map { frame.joints[$0].nativeTransform.matrix },
                morphWeights: morphWeights, modelToOutput: modelToPiano)
        }
        let initialSurfaces = try skin.deform(nativePose(neutral))
        var offsets: [Int] = [], offset = 0
        for part in materials { offsets.append(offset); offset += part.count }
        let members = RecitalSkinSurface.Hand.allCases.map { hand in
            skin.parts.indices.filter { skin.parts[$0].hand == hand }.flatMap { part in
                Array(offsets[part]..<(offsets[part] + materials[part].count))
            }
        }
        var rotations: [PianoHandKinematics.Rotation] = []
        var definitions: [(hand: RecitalSkinSurface.Hand, joint: Int, point: PianoHandKinematics.MaterialPoint,
                           initial: SIMD3<Double>, target: SIMD3<Double>)] = []
        func appendAnchors(hand: RecitalSkinSurface.Hand, lift: Double) throws {
            let side = hand == .left ? "l" : "r"
            let anchors = try ["hand", "index_1", "little_1"].map { stem -> Int in
                guard let joint = indexes["\(stem)_\(side)"] else { throw Failure.binding }
                return joint
            }
            let starts = anchors.map { Self.point(Self.position(before.worldMatrices[$0]), modelMap) }
            let area = simd_length_squared(simd_cross(starts[1] - starts[0], starts[2] - starts[0]))
            guard area.isFinite, area > 0 else { throw Failure.initialPose }
            for (joint, start) in zip(anchors, starts) {
                let point = PianoHandKinematics.MaterialPoint(influences: [
                    .init(joint: joint, localPosition: [0, 0, 0, 1], weight: 1)
                ])
                definitions.append((hand, joint, point, start, start + SIMD3(0, lift, 0)))
            }
        }
        var initialMinimums: [(Double, Double, Double)] = []
        for (handIndex, hand) in RecitalSkinSurface.Hand.allCases.enumerated() {
            try Task.checkCancellation()
            guard let minimum = members[handIndex].map({ initialPositions[$0].y }).min(),
                  let floatMinimum = initialSurfaces.filter({ $0.hand == hand })
                    .flatMap({ $0.positions.map { Double($0.y) } }).min() else { throw Failure.initialPose }
            // ponytail: 2mm只定义准备目标的正余量，复用现有材料信赖域尺度；实际高度与原全表面另行验收。
            let lift = max(0, highest + PianoHandContactSolver.maximumMaterialStepMeters - min(minimum, floatMinimum))
            initialMinimums.append((minimum, floatMinimum, lift))
            guard lift > 0 else { continue }
            let side = hand == .left ? "l" : "r"
            for stem in ["upperarm", "forearm", "hand"] {
                guard let joint = indexes["\(stem)_\(side)"] else { throw Failure.binding }
                for axis in [SIMD3<Double>(0, 0, 1), SIMD3<Double>(0, 1, 0), SIMD3<Double>(1, 0, 0)] {
                    rotations.append(.init(joint: joint, axis: axis, range: -0.18...0.18))
                }
            }
            try appendAnchors(hand: hand, lift: lift)
        }
        if definitions.isEmpty {
            // ponytail: 两手已安全时以真实三锚恒等目标验证原姿态；无旋转变量，不把空问题当成功。
            for hand in RecitalSkinSurface.Hand.allCases { try appendAnchors(hand: hand, lift: 0) }
        }
        let kinematics = try PianoHandKinematics(joints: joints, rotations: rotations, cmcDrivers: cmc.drivers)
        // ponytail: 全部真实材料只约束每步2mm；此非时间化起点准备不沿穿透rest规划演奏路径。
        // 键盘障碍不进入准备目标；锚、真实高度和全部原面后验仍必须通过后才允许触键。
        let geometry = PianoHandContactSolver.ClearanceGeometry(points: points, groups: [], surfaces: [])
        let targets = definitions.map { PianoHandContactSolver.PointTarget(point: $0.point, target: $0.target) }
        // ponytail: 仅一次24步腕臂准备，指关节固定；它是数值起点，不是演奏轨迹或触键预算的一部分。
        let search = try PianoHandContactSolver.solve(kinematics: kinematics,
            initial: Array(repeating: 0, count: rotations.count), contacts: [],
            clearanceGeometry: geometry, modelToContact: modelMap, pointTargets: targets, maximumIterations: 24)
        try Task.checkCancellation()
        var angles = joints.map(\.rotation)
        for (index, variable) in rotations.enumerated() {
            angles[variable.joint] = angles[variable.joint] * simd_quatd(angle: search.values[index], axis: variable.axis)
        }
        var output = neutral.joints
        for joint in Set(rotations.map(\.joint)) {
            let source = sourceOrder[joint], previous = output[source], q = simd_normalize(angles[joint]).vector
            output[source] = .init(position: previous.position, rotation: [q.x, q.y, q.z, q.w], scale: previous.scale)
        }
        let frame = RecitalCompleteMotionDocument.Pose(time: time, joints: output, morphs: neutral.morphs)
        try binding.validate(frame)
        let skinPose = nativePose(frame)
        let finalSurfaces = try skin.deform(skinPose)
        let finalPositions = try kinematics.positions(values: search.values, points: points).map { Self.point($0, modelMap) }
        let actualAnchors = try kinematics.positions(values: search.values, points: definitions.map(\.point))
            .map { Self.point($0, modelMap) }
        var nativeWorlds: [simd_float4x4] = []
        for (index, joint) in joints.enumerated() {
            let local = skinPose.jointTransforms[index]
            nativeWorlds.append(joint.parent.map { nativeWorlds[$0] * local } ?? local)
        }
        let anchorResults = definitions.enumerated().map { index, item -> PreparationAnchor in
            let actual = modelToPiano * nativeWorlds[item.joint][3]
            return .init(hand: item.hand, joint: skin.joints[item.joint].name, point: item.point,
                initial: item.initial, target: item.target, actual: actualAnchors[index],
                actualFloat: SIMD3(Double(actual.x), Double(actual.y), Double(actual.z)))
        }
        let hands = try RecitalSkinSurface.Hand.allCases.enumerated().map { index, hand -> PreparationHand in
            guard let minimum = members[index].map({ finalPositions[$0].y }).min(),
                  let floatMinimum = finalSurfaces.filter({ $0.hand == hand })
                    .flatMap({ $0.positions.map { Double($0.y) } }).min() else { throw Failure.initialPose }
            let before = initialMinimums[index]
            return .init(hand: hand, requestedLiftMeters: before.2,
                initialMinimumY: before.0, initialFloatMinimumY: before.1,
                finalMinimumY: minimum, finalFloatMinimumY: floatMinimum)
        }
        let inverseKeys = try piano.keys.map { key in
            simd_inverse(try Self.cartesianMatrix(key.restTransform
                * simd_float4x4(simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0]))))
        }
        return .init(pose: frame, neutralPose: neutral, armReference: body, skinPose: skinPose,
            kinematics: kinematics, search: search, clearanceGeometry: geometry,
            capTriangles: posed.map(\.capTriangles), modelToContact: modelMap, highestCapY: highest,
            hands: hands, anchors: anchorResults,
            surfaces: try surfaceReviews(finalSurfaces, inverseKeys: inverseKeys),
            skinSurfaceReport: try reviewSkinSurfaces(finalSurfaces))
    }

    func contacts(at time: Double, performance: RecitalPerformance) throws -> [Contact] {
        guard time.isFinite, time >= 0, time <= performance.duration else { throw Failure.invalidTime }
        let digits = ["thumb", "index", "middle", "ring", "little"]
        var contacts: [Contact] = []
        var occupied: [String: Int] = [:]
        for note in performance.notes {
            guard let begin = note.attackStart, let end = note.releaseEnd else { throw Failure.binding }
            guard begin <= time && time <= end else { continue }
            guard ["left", "right"].contains(note.hand), (1...5).contains(note.finger) else { throw Failure.binding }
            let side = note.hand == "left" ? "l" : "r"
            let name = "\(digits[note.finger - 1])_tip_\(side)"
            guard let pad = padRegions[name] else { throw Failure.binding }
            if let index = occupied[name] {
                let prior = contacts[index]
                guard prior.midi == note.midi else { throw Failure.conflictingContacts }
                contacts[index] = .init(ids: prior.ids + [note.id], hand: prior.hand, finger: prior.finger,
                    midi: prior.midi, region: prior.region)
            } else {
                occupied[name] = contacts.count
                contacts.append(.init(ids: [note.id], hand: side == "l" ? .left : .right,
                    finger: note.finger, midi: note.midi, region: pad))
            }
        }
        return contacts
    }

    /// Uses the actual physical-note gates. A failed candidate is returned with its measurements;
    /// it is not inserted into an accepted motion track or used to fill an unsolved interval.
    func solve(at time: Double, performance: RecitalPerformance,
               initial: RecitalCompleteMotionDocument.Pose,
               armReference: RecitalCompleteMotionDocument.Pose,
               modelToPiano: simd_float4x4,
               maximumPasses: Int = 6) throws -> Candidate {
        guard time.isFinite, time >= 0, time <= performance.duration, maximumPasses > 0 else {
            throw Failure.invalidTime
        }
        try validateFixedGeometry(initial)
        try cmc.validate(initial)
        try validateFixedGeometry(armReference)
        let morphWeights = try performer.morphWeights(for: initial)
        let modelMap = try Self.cartesianMatrix(modelToPiano)
        let motion = try RecitalPianoMotion(performance: performance)
        let depths = motion.keyDepths(at: time)
        let posed = try piano.keys.map { try piano.posedKey(midi: $0.midi, depth: depths[$0.midi - 21]) }
        let caps = posed.map(\.cap)
        let keyMatrices = try piano.keys.map { key in
            try Self.cartesianMatrix(key.restTransform
                * simd_float4x4(simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0])))
        }
        let inverseKeys = keyMatrices.map(simd_inverse)
        let digits = ["thumb", "index", "middle", "ring", "little"]
        let contacts = try contacts(at: time, performance: performance)
        let materials = try skin.materialPoints(morphWeights: morphWeights, cmcCorrections: cmc.materialCorrections)
        var joints = rest
        for (index, source) in sourceOrder.enumerated() {
            let seed = initial.joints[source]
            joints[index] = .init(parent: rest[index].parent,
                translation: rest[index].parent == nil ? SIMD3(seed.position) : rest[index].translation,
                rotation: simd_quatd(vector: SIMD4(seed.rotation)), scale: rest[index].scale)
        }
        var rotations: [PianoHandKinematics.Rotation] = []
        var values: [Double] = []
        var armParameters = Set<Int>()
        func append(_ joint: Int, axis: SIMD3<Double>, range: ClosedRange<Double>, value: Double) throws {
            guard value.isFinite, value >= range.lowerBound - 2e-6, value <= range.upperBound + 2e-6 else {
                throw Failure.jointDomain(shortNames[joint])
            }
            rotations.append(.init(joint: joint, axis: axis, range: range))
            // Only the numeric decomposition allowance is projected, never an infeasible pose.
            values.append(min(range.upperBound, max(range.lowerBound, value)))
        }
        let restWorlds = try PianoHandKinematics(joints: rest, rotations: []).evaluate(values: [], points: []).worldMatrices
        for side in ["l", "r"] {
            // ponytail: 准备与触键共用原bodySeed的腕臂域；warm start只分解当前角，不重新居中或复位。
            for stem in ["upperarm", "forearm", "hand"] {
                guard let joint = indexes["\(stem)_\(side)"] else { throw Failure.binding }
                let reference = simd_quatd(vector: SIMD4(armReference.joints[sourceOrder[joint]].rotation))
                let current = Self.angles(reference.inverse * joints[joint].rotation)
                joints[joint] = .init(parent: joints[joint].parent, translation: joints[joint].translation,
                    rotation: reference, scale: joints[joint].scale)
                for (axis, value) in [(SIMD3<Double>(0, 0, 1), current.z),
                                      (SIMD3<Double>(0, 1, 0), current.y),
                                      (SIMD3<Double>(1, 0, 0), current.x)] {
                    armParameters.insert(rotations.count)
                    try append(joint, axis: axis, range: -0.18...0.18, value: value)
                }
            }
            for (digitIndex, digit) in digits.enumerated() {
                guard let mcp = indexes["\(digit)_1_\(side)"],
                      let pip = indexes["\(digit)_2_\(side)"],
                      let dip = indexes["\(digit)_3_\(side)"] else { throw Failure.binding }
                let mcpAngles = Self.angles(rest[mcp].rotation.inverse * joints[mcp].rotation)
                let pipAngles = Self.angles(rest[pip].rotation.inverse * joints[pip].rotation)
                let dipAngles = Self.angles(rest[dip].rotation.inverse * joints[dip].rotation)
                guard abs(pipAngles.y) < 2e-5, abs(pipAngles.z) < 2e-5,
                      abs(dipAngles.y) < 2e-5, abs(dipAngles.z) < 2e-5 else {
                    throw Failure.jointDomain("\(digit)_\(side)")
                }
                for index in [mcp, pip, dip] {
                    joints[index] = .init(parent: rest[index].parent, translation: rest[index].translation,
                        rotation: rest[index].rotation, scale: rest[index].scale)
                }
                let outward: ClosedRange<Double>
                switch digitIndex {
                case 0: outward = -0.4...0.4 // common valid box of the existing coupled thumb-opening domain
                case 1: outward = -0.45...0.22
                case 4: outward = -0.22...0.45
                default: outward = -0.22...0.22
                }
                let spread = side == "l" ? outward : -outward.upperBound ... -outward.lowerBound
                try append(mcp, axis: [0, 0, 1], range: spread, value: mcpAngles.z)
                try append(mcp, axis: [0, 1, 0], range: digitIndex == 0 ? -0.2...0.2 : -0.1...0.1, value: mcpAngles.y)
                try append(mcp, axis: [1, 0, 0], range: (digitIndex == 0 ? -0.4 : -0.6)...0.25, value: mcpAngles.x)
                let proximal = simd_normalize(Self.position(restWorlds[pip]) - Self.position(restWorlds[mcp]))
                let middle = simd_normalize(Self.position(restWorlds[dip]) - Self.position(restWorlds[pip]))
                let distal = simd_normalize(Self.direction([0, 1, 0], restWorlds[dip]))
                func straightening(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ joint: Int) -> Double {
                    let axis = simd_normalize(Self.direction([1, 0, 0], restWorlds[joint]))
                    return max(0, -atan2(simd_dot(simd_cross(a, b), axis), simd_dot(a, b)))
                }
                try append(pip, axis: [1, 0, 0], range: (digitIndex == 0 ? -0.65 : -0.9)...straightening(proximal, middle, pip), value: pipAngles.x)
                try append(dip, axis: [1, 0, 0], range: (digitIndex == 0 ? -0.35 : -0.5)...straightening(middle, distal, dip), value: dipAngles.x)
            }
        }
        let kinematics = try PianoHandKinematics(joints: joints, rotations: rotations, cmcDrivers: cmc.drivers)
        let originalPoints = materials.flatMap { $0 }
        var partOffsets: [Int] = []
        var offset = 0
        for points in materials {
            partOffsets.append(offset)
            offset += points.count
        }
        let landingValues = values.indices.map { armParameters.contains($0) ? values[$0] : 0 }
        let restPositions = try kinematics.positions(values: landingValues,
            points: originalPoints).map { Self.point($0, modelMap) }
        let landings = try contacts.map { contact -> LandingInput in
            let side = contact.hand == .left ? "l" : "r"
            guard let distal = indexes["\(digits[contact.finger - 1])_3_\(side)"] else { throw Failure.binding }
            var affected = Array(repeating: false, count: joints.count)
            affected[distal] = true
            for index in joints.indices {
                if let parent = joints[index].parent, affected[parent] { affected[index] = true }
            }
            let affectedJoints = Set(affected.indices.filter { affected[$0] })
            let footprint = try Self.footprintIndices(originalPoints, affectedJoints: affectedJoints)
                .map { restPositions[$0] }
            let reference = contact.region.triangles[contact.region.referenceTriangle]
            let vertexIndices = (0..<3).map { corner in
                let vertex = contact.region.vertices[reference[corner]]
                return partOffsets[vertex.part] + vertex.vertex
            }
            let pad = restPositions[vertexIndices[0]] * contact.region.barycentric.x
                + restPositions[vertexIndices[1]] * contact.region.barycentric.y
                + restPositions[vertexIndices[2]] * contact.region.barycentric.z
            return .init(hand: contact.hand, capIndex: contact.midi - 21, restPad: pad, footprint: footprint)
        }
        let preferences = try Self.tangentialPreferences(landings, caps: caps, triangles: posed.map(\.capTriangles))
        let searchContacts = try contacts.map { contact -> SearchContact in
            try Self.validatePadRegion(contact.region, skin: skin)
            return .init(contact: contact, materialPointIndices: contact.region.vertices.map {
                partOffsets[$0.part] + $0.vertex
            })
        }
        let demands = searchContacts.enumerated().map { index, input in
            let region = input.contact.region
            return PianoHandContactSolver.Contact(vertices: input.materialPointIndices.map { originalPoints[$0] },
                triangles: region.triangles, referenceTriangle: region.referenceTriangle,
                barycentric: region.barycentric, cap: caps[input.contact.midi - 21],
                tangentialPreference: preferences[index])
        }
        func pose(_ values: [Double]) throws -> RecitalCompleteMotionDocument.Pose {
            var angles = joints.map(\.rotation)
            for (index, variable) in rotations.enumerated() {
                angles[variable.joint] = angles[variable.joint] * simd_quatd(angle: values[index], axis: variable.axis)
            }
            var output = initial.joints
            for (index, source) in sourceOrder.enumerated() {
                let value = joints[index], q = simd_normalize(angles[index]).vector
                output[source] = .init(position: [value.translation.x, value.translation.y, value.translation.z],
                    rotation: [q.x, q.y, q.z, q.w], scale: [value.scale.x, value.scale.y, value.scale.z])
            }
            return try cmc.applying(to: .init(time: time, joints: output, morphs: initial.morphs))
        }
        func skinPose(_ frame: RecitalCompleteMotionDocument.Pose, output: simd_float4x4) throws -> RecitalSkinSurface.Pose {
            .init(jointNames: skin.joints.map(\.name),
                jointTransforms: sourceOrder.map { frame.joints[$0].nativeTransform.matrix },
                morphWeights: try performer.morphWeights(for: frame), modelToOutput: output)
        }
        let baseClearance = try clearanceGroups(materials: materials, surfaceCount: posed.count)
        let baseGroups = baseClearance.groups, baseGroupIndexes = baseClearance.indexes
        let initialValues = values
        var progress: [Progress] = []
        var previousReviews: [SurfaceReview] = []
        var candidate: Candidate?
        // ponytail: 同一姿态问题的材料见证必须跨外层保留；暂时脱离键体不代表该面约束永久消失。
        var points = originalPoints
        var groups = baseGroups
        var groupIndexes = baseGroupIndexes
        var witnessPoints: [MaterialID: (index: Int, owner: Int)] = [:]
        var witnessMembers: [Int: Set<Int>] = [:]
        func appendWitness(part: Int, midi: Int, vertices: [Int], weights: [Double]) throws {
            guard materials.indices.contains(part), (21...108).contains(midi),
                  !vertices.isEmpty, vertices.count == weights.count,
                  vertices.allSatisfy({ materials[part].indices.contains($0) }),
                  weights.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw Failure.binding }
            // ponytail: 材料身份不含琴键，不按位置焊接；不同键仍保留独立的固定成员组。
            let entries = zip(vertices, weights).filter { $0.1 != 0 }.sorted {
                $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0
            }
            var combined: [Int: Double] = [:]
            for (vertex, weight) in entries { combined[vertex, default: 0] += weight }
            let ids = combined.keys.sorted()
            let combinedWeights = ids.map { combined[$0]! }
            guard !ids.isEmpty, combinedWeights.allSatisfy({ $0.isFinite && $0 > 0 }) else {
                throw Failure.binding
            }
            let surfaceIndex = midi - 21
            if ids.count == 1, combinedWeights[0] == 1 {
                let index = partOffsets[part] + ids[0]
                let owner = try Self.dominantJoint(originalPoints[index])
                let groupID = ClearanceGroupID(part: part, joint: owner, surfaceIndex: surfaceIndex)
                guard let groupIndex = groupIndexes[groupID], groups[groupIndex].pointIndices.contains(index) else {
                    throw Failure.binding
                }
                return
            }
            let id = MaterialID(part: part, vertices: ids, weights: combinedWeights)
            let material: (index: Int, owner: Int)
            if let existing = witnessPoints[id] {
                material = existing
            } else {
                let point = try Self.materialWitness(ids.map { materials[part][$0] }, weights: combinedWeights)
                material = (points.count, try Self.dominantJoint(point))
                points.append(point)
                witnessPoints[id] = material
            }
            let groupID = ClearanceGroupID(part: part, joint: material.owner, surfaceIndex: surfaceIndex)
            if let groupIndex = groupIndexes[groupID] {
                if witnessMembers[groupIndex, default: []].insert(material.index).inserted {
                    let previous = groups[groupIndex]
                    var members = previous.pointIndices
                    members.append(material.index)
                    groups[groupIndex] = .init(pointIndices: members, surfaceIndex: surfaceIndex)
                }
            } else {
                let groupIndex = groups.count
                groupIndexes[groupID] = groupIndex
                witnessMembers[groupIndex] = [material.index]
                groups.append(.init(pointIndices: [material.index], surfaceIndex: surfaceIndex))
            }
        }
        for pass in 1...maximumPasses {
            try Task.checkCancellation()
            for item in previousReviews {
                let part = skin.parts[item.part]
                for witness in item.report.witnesses {
                    let ids = (0..<3).map { Int(part.triangles[witness.skinTriangleIndex * 3 + $0]) }
                    try appendWitness(part: item.part, midi: item.midi, vertices: ids,
                        weights: [witness.barycentric.x, witness.barycentric.y, witness.barycentric.z])
                }
            }
            let clearanceGeometry = PianoHandContactSolver.ClearanceGeometry(points: points, groups: groups, surfaces: posed.map(\.surface))
            let lastSearchInput = LastSearchInput(initialValues: values, modelToContact: modelMap,
                clearanceGeometry: clearanceGeometry, posedKeys: posed, contacts: searchContacts,
                tangentialPreferences: demands.map(\.tangentialPreference))
            let search = try PianoHandContactSolver.solve(kinematics: kinematics, initial: values,
                contacts: demands, clearanceGeometry: clearanceGeometry, modelToContact: modelMap,
                maximumIterations: 24)
            values = search.values
            let frame = try pose(values)
            try binding.validate(frame)
            let posedSkin = try skinPose(frame, output: modelToPiano)
            let surfaces = try skin.deform(posedSkin)
            let measurements = try Self.measureContacts(contacts, skin: skin, surfaces: surfaces, caps: caps)
            let reviews = try surfaceReviews(surfaces, inverseKeys: inverseKeys)
            let skinSurfaceReport = try reviewSkinSurfaces(surfaces)
            progress.append(.init(pass: pass, clearanceGroupCount: clearanceGeometry.groups.count,
                materialPointCount: clearanceGeometry.points.count,
                iterations: search.iterations, termination: search.termination, values: search.values,
                sourceMorphRows: frame.morphs,
                objective: search.objective, maximumContactDistanceMeters: search.maximumContactDistanceMeters,
                maximumNormalViolation: search.maximumNormalViolation,
                minimumSearchMarginLowerBoundMeters: search.minimumSearchMarginLowerBoundMeters,
                maximumClearanceDeficitMeters: search.maximumClearanceDeficitMeters,
                steps: search.steps, constraintTrials: search.constraintTrials, contacts: measurements,
                violatingTriangles: reviews.reduce(0) { $0 + $1.report.metrics.violatingTriangles },
                unresolvedTriangles: reviews.reduce(0) { $0 + $1.report.metrics.unresolvedTriangles },
                surfaceDepthBounds: reviews.map {
                    .init(part: $0.part, midi: $0.midi, depthBoundFacetTests: $0.report.metrics.depthBoundFacetTests)
                },
                skinSurfaceReport: skinSurfaceReport))
            let result = Candidate(pose: frame, skinPose: posedSkin, search: search,
                kinematics: kinematics, initialValues: initialValues, lastSearchInput: lastSearchInput, progress: progress,
                contacts: measurements, surfaces: reviews, skinSurfaceReport: skinSurfaceReport, passes: pass)
            candidate = result
            if result.staticHandChecksPass { return result }
            previousReviews = reviews.filter { $0.report.status != .clear }
        }
        guard let candidate else { throw Failure.initialPose }
        return candidate
    }

    static func materialWitness(_ points: [PianoHandKinematics.MaterialPoint],
                                weights: [Double]) throws -> PianoHandKinematics.MaterialPoint {
        guard !points.isEmpty, points.count == weights.count,
              weights.allSatisfy({ $0.isFinite && $0 >= 0 }), weights.contains(where: { $0 > 0 }) else {
            throw Failure.binding
        }
        let active = zip(points, weights).filter { $0.1 != 0 }
        let drivers = Set(active.compactMap { $0.0.cmcCorrection?.driver })
        guard drivers.count <= 1 else { throw Failure.binding }
        let driver = drivers.first
        var influences: [PianoHandKinematics.Influence] = []
        var offsets: [[SIMD4<Double>]] = []
        for (point, barycentric) in active {
            if let correction = point.cmcCorrection {
                guard correction.influenceOffsets.count == point.influences.count,
                      correction.influenceOffsets.allSatisfy({ $0.count == PianoCMCCorrectiveField.channelCount }) else {
                    throw Failure.binding
                }
            }
            for (index, influence) in point.influences.enumerated() {
                let weight = influence.weight * barycentric
                guard weight != 0 else { continue }
                guard weight.isFinite, weight > 0 else { throw Failure.binding }
                influences.append(.init(joint: influence.joint, localPosition: influence.localPosition, weight: weight))
                if driver != nil {
                    offsets.append(point.cmcCorrection?.influenceOffsets[index]
                        ?? Array(repeating: .zero, count: PianoCMCCorrectiveField.channelCount))
                }
            }
        }
        return .init(influences: influences, cmcCorrection: driver.map {
            .init(driver: $0, influenceOffsets: offsets)
        })
    }

    static func tangentialPreferences(_ inputs: [LandingInput], caps: [PianoContactGeometry.KeyCap],
                                      triangles: [[PianoContactGeometry.Triangle]]) throws
        -> [PianoHandContactSolver.TangentialPreference] {
        guard caps.count == triangles.count else { throw Failure.landingGeometry(-1) }
        struct Band { let x: Double; let lower: Double; let upper: Double }
        let bands = try inputs.map { input -> Band in
            guard caps.indices.contains(input.capIndex), !input.footprint.isEmpty,
                  input.restPad.x.isFinite, input.restPad.y.isFinite, input.restPad.z.isFinite,
                  input.footprint.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
                throw Failure.landingGeometry(input.capIndex)
            }
            let cap = caps[input.capIndex]
            var minimum = input.footprint[0] - input.restPad, maximum = minimum
            for point in input.footprint.dropFirst() {
                minimum = simd_min(minimum, point - input.restPad)
                maximum = simd_max(maximum, point - input.restPad)
            }
            let x = (cap.minimum.x + cap.maximum.x - minimum.x - maximum.x) / 2
            let insetLower = cap.minimum.z - minimum.z, insetUpper = cap.maximum.z - maximum.z
            let lower = insetLower <= insetUpper ? insetLower : cap.minimum.z
            let upper = insetLower <= insetUpper ? insetUpper : cap.maximum.z
            var preferredLower = lower
            // ponytail: footprint盒只选软落点，不能证明整指避碰；长邻键无法前绕时仍交原全表面门。
            for (index, obstacle) in caps.enumerated() where index != input.capIndex {
                guard x + minimum.x <= obstacle.maximum.x, x + maximum.x >= obstacle.minimum.x,
                      obstacle.maximum.y > cap.maximum.y + minimum.y else { continue }
                let beyond = obstacle.maximum.z - minimum.z
                if beyond <= upper { preferredLower = max(preferredLower, beyond) }
            }
            guard x.isFinite, preferredLower.isFinite, upper.isFinite, preferredLower <= upper else {
                throw Failure.landingGeometry(input.capIndex)
            }
            return .init(x: x, lower: preferredLower, upper: upper)
        }
        var shifts = Array(repeating: 0.0, count: inputs.count)
        for hand in [RecitalSkinSurface.Hand.left, .right] {
            let indices = inputs.indices.filter { inputs[$0].hand == hand }
            guard !indices.isEmpty else { continue }
            let lower = indices.map { bands[$0].lower - inputs[$0].restPad.z }.max()!
            let upper = indices.map { bands[$0].upper - inputs[$0].restPad.z }.min()!
            let shift: Double
            if lower <= upper {
                shift = lower + (upper - lower) / 2
            } else {
                shift = indices.reduce(0.0) { sum, index in
                    sum + (bands[index].lower + (bands[index].upper - bands[index].lower) / 2
                        - inputs[index].restPad.z) / Double(indices.count)
                }
            }
            guard shift.isFinite else { throw Failure.landingGeometry(-1) }
            for index in indices { shifts[index] = shift }
        }
        return try inputs.indices.map { index in
            let input = inputs[index], band = bands[index], cap = caps[input.capIndex]
            let z = min(band.upper, max(band.lower, input.restPad.z + shifts[index]))
            var location = SIMD2(band.x, z)
            if try cap.verticalContact(at: [location.x, 0, location.y]) == nil {
                var nearest: (location: SIMD2<Double>, squaredDistance: Double)?
                for triangle in triangles[input.capIndex] {
                    let center = triangle.a / 3 + triangle.b / 3 + triangle.c / 3
                    let candidate = SIMD2(center.x, center.z)
                    guard try cap.verticalContact(at: [candidate.x, 0, candidate.y]) != nil else { continue }
                    let distance = simd_length_squared(candidate - location)
                    guard distance.isFinite else { throw Failure.landingGeometry(input.capIndex) }
                    if nearest == nil || distance < nearest!.squaredDistance { nearest = (candidate, distance) }
                }
                guard let nearest else { throw Failure.landingGeometry(input.capIndex) }
                location = nearest.location
            }
            let width = cap.maximum.x - cap.minimum.x
            guard width.isFinite, width > 0,
                  try cap.verticalContact(at: [location.x, 0, location.y]) != nil else {
                throw Failure.landingGeometry(input.capIndex)
            }
            // ponytail: 法向距离与切向软落点统一用钢琴空间米制尺度；不增加物理接受条件。
            return .init(locationXZ: location, scaleMeters: PianoHandContactSolver.contactDistanceScaleMeters)
        }
    }

    static func footprintIndices(_ points: [PianoHandKinematics.MaterialPoint],
                                 affectedJoints: Set<Int>) throws -> [Int] {
        // ponytail: 仅软落点按主要骨归属取形状；完整碰撞材料及其所有原始权重从不经此筛选。
        try points.indices.filter { affectedJoints.contains(try dominantJoint(points[$0])) }
    }

    private func validateFixedGeometry(_ frame: RecitalCompleteMotionDocument.Pose) throws {
        try binding.validate(frame)
        for (index, joint) in binding.joints.enumerated() {
            guard frame.joints[index].scale == joint.rest.scale,
                  joint.parent == nil || frame.joints[index].position == joint.rest.position else {
                throw Failure.initialPose
            }
        }
    }

    private func clearanceGroups(materials: [[PianoHandKinematics.MaterialPoint]], surfaceCount: Int) throws
        -> (groups: [PianoHandContactSolver.ClearanceGroup], indexes: [ClearanceGroupID: Int]) {
        guard surfaceCount > 0 else { throw Failure.binding }
        var groups: [PianoHandContactSolver.ClearanceGroup] = []
        var indexes: [ClearanceGroupID: Int] = [:]
        var offset = 0
        for (part, points) in materials.enumerated() {
            var members: [Int: [Int]] = [:]
            for (vertex, point) in points.enumerated() {
                members[try Self.dominantJoint(point), default: []].append(offset + vertex)
            }
            for owner in members.keys.sorted() {
                let indices = members[owner]!
                for surfaceIndex in 0..<surfaceCount {
                    let id = ClearanceGroupID(part: part, joint: owner, surfaceIndex: surfaceIndex)
                    indexes[id] = groups.count
                    groups.append(.init(pointIndices: indices, surfaceIndex: surfaceIndex))
                }
            }
            offset += points.count
        }
        return (groups, indexes)
    }

    private func surfaceReviews(_ surfaces: [RecitalSkinSurface.Surface], inverseKeys: [simd_double4x4]) throws
        -> [SurfaceReview] {
        guard inverseKeys.count == piano.keys.count else { throw Failure.binding }
        var reviews: [SurfaceReview] = []
        for (partIndex, surface) in surfaces.enumerated() {
            for key in piano.keys {
                try Task.checkCancellation()
                let points = surface.positions.map { Self.point(SIMD3<Double>($0), inverseKeys[key.midi - 21]) }
                let triangles = stride(from: 0, to: surface.triangles.count, by: 3).map { i in
                    PianoContactGeometry.Triangle(points[Int(surface.triangles[i])],
                        points[Int(surface.triangles[i + 1])], points[Int(surface.triangles[i + 2])])
                }
                reviews.append(.init(part: partIndex, midi: key.midi,
                    report: reviewers[key.midi - 21].review(skinTriangles: triangles)))
            }
        }
        return reviews
    }

    private static func dominantJoint(_ point: PianoHandKinematics.MaterialPoint) throws -> Int {
        var weights: [Int: Double] = [:]
        for influence in point.influences {
            guard influence.joint >= 0, influence.weight.isFinite, influence.weight >= 0 else { throw Failure.binding }
            if influence.weight != 0 { weights[influence.joint, default: 0] += influence.weight }
        }
        var owner: Int?
        var maximum = 0.0
        for (joint, weight) in weights {
            guard weight.isFinite, weight > 0 else { throw Failure.binding }
            if weight > maximum || (weight == maximum && joint < (owner ?? Int.max)) {
                owner = joint
                maximum = weight
            }
        }
        guard let owner else { throw Failure.binding }
        return owner
    }

    private static func angles(_ value: simd_quatd) -> SIMD3<Double> {
        let m = simd_double3x3(simd_normalize(value))
        return [atan2(m[1].z, m[2].z), asin(min(1, max(-1, -m[0].z))), atan2(m[0].y, m[0].x)]
    }

    private static func cartesianMatrix(_ value: simd_float4x4) throws -> simd_double4x4 {
        guard RecitalSkinSurface.affine(value) else { throw Failure.unsupportedCoordinateSpace }
        // The imported position contract uses output.xyz without dividing by w.
        // This is the exact affine Cartesian map represented by those three output rows.
        return .init(SIMD4(Double(value[0].x), Double(value[0].y), Double(value[0].z), 0),
              SIMD4(Double(value[1].x), Double(value[1].y), Double(value[1].z), 0),
              SIMD4(Double(value[2].x), Double(value[2].y), Double(value[2].z), 0),
              SIMD4(Double(value[3].x), Double(value[3].y), Double(value[3].z), 1))
    }

    private static func position(_ value: simd_double4x4) -> SIMD3<Double> {
        [value[3].x, value[3].y, value[3].z]
    }

    private static func point(_ p: SIMD3<Double>, _ matrix: simd_double4x4) -> SIMD3<Double> {
        let result = matrix * SIMD4(p, 1)
        return [result.x, result.y, result.z]
    }

    private static func direction(_ p: SIMD3<Double>, _ matrix: simd_double4x4) -> SIMD3<Double> {
        let result = matrix * SIMD4(p, 0)
        return [result.x, result.y, result.z]
    }
}
