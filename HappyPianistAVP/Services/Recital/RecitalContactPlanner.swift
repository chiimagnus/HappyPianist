import Foundation
import Practice
import RealityKit
import simd

/// One pose candidate for the existing recital pipeline. Music, rendering and final acceptance
/// remain with their existing owners. This value owns no RealityKit object or playback clock.
struct RecitalContactPlanner: Sendable {
    enum Failure: Error {
        case binding, initialPose, unsupportedCoordinateSpace, missingPad(String)
        case jointDomain(String), conflictingContacts, invalidTime, landingGeometry(Int)
    }

    struct Contact: Sendable {
        let ids: [String]
        let hand: RecitalSkinSurface.Hand
        let finger: Int
        let midi: Int
        let part: Int
        let triangle: Int
        let barycentric: SIMD3<Double>
    }

    struct ContactMeasurement: Sendable {
        let contact: Contact
        let distanceMeters: Double
        let projectionInside: Bool
        let normalDot: Double
        let normalY: Double
    }

    struct SurfaceReview: Sendable {
        let part: Int
        let midi: Int
        let report: PianoSurfaceContactReview.Report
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
        let objective: Double
        let maximumContactDistanceMeters: Double
        let maximumNormalViolation: Double
        let minimumSearchMarginLowerBoundMeters: Double?
        let maximumClearanceDeficitMeters: Double
        /// Accepted solver iterations, not sampled performance motion.
        let steps: [PianoHandContactSolver.StepTrace]
        let contacts: [ContactMeasurement]
        let violatingTriangles: Int
        let unresolvedTriangles: Int
    }

    /// ponytail: 仅保留最后一次调用的真实输入；共享值数组，不保存各轮几何历史。
    struct LastSearchInput: Sendable {
        let initialValues: [Double]
        let modelToContact: simd_double4x4
        let clearanceGeometry: PianoHandContactSolver.ClearanceGeometry
        /// Finite contact caps and complete obstacle bodies from the exact same posed key geometry.
        let posedKeys: [RecitalPianoContactSurface.PosedKey]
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
        let passes: Int

        /// Only these particular finite-cap and whole-key, single-frame checks are covered.
        var keyboardContactChecksPass: Bool {
            contacts.allSatisfy {
                $0.projectionInside && $0.distanceMeters < 0.0004
                    && $0.normalDot <= -0.2 + 1e-8 && $0.normalY <= -0.2
            } && surfaces.allSatisfy { $0.report.status == .clear }
        }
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

        var readyForContactSearch: Bool {
            search.termination == .residualThresholdsReached
                && anchors.allSatisfy {
                    simd_distance($0.actual, $0.target) <= PianoHandContactSolver.contactDistanceScaleMeters
                        && simd_distance($0.actualFloat, $0.target) <= PianoHandContactSolver.contactDistanceScaleMeters
                }
                && hands.allSatisfy { $0.finalMinimumY > highestCapY && $0.finalFloatMinimumY > highestCapY }
                && surfaces.allSatisfy { $0.report.status == .clear }
        }
    }

    private struct Pad: Sendable {
        let part: Int
        let triangle: Int
        let barycentric: SIMD3<Double>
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
    private var skin: RecitalSkinSurface { performer.skin }
    private var binding: RecitalCompleteMotionDocument.Binding { performer.binding }
    private let piano: RecitalPianoContactSurface
    private let sourceOrder: [Int]
    private let shortNames: [String]
    private let indexes: [String: Int]
    private let rest: [PianoHandKinematics.Joint]
    private let pads: [String: Pad]
    private let reviewers: [PianoSurfaceContactReview]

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
        let neutral = try PianoHandKinematics(joints: rest, rotations: []).evaluate(values: [], points: [])
        let zeroMorphs = Dictionary(uniqueKeysWithValues: skin.parts.compactMap { part in
            part.morphGroupID.map { ($0, Dictionary(uniqueKeysWithValues: part.morphs.map { ($0.name, Float.zero) })) }
        })
        let restPose = RecitalSkinSurface.Pose(jointNames: skin.joints.map(\.name),
            jointTransforms: sourceOrder.map { binding.joints[$0].rest.nativeTransform.matrix }, morphWeights: zeroMorphs)
        let surfaces = try skin.deform(restPose)
        var pads: [String: Pad] = [:]
        for side in ["l", "r"] {
            let hand: RecitalSkinSurface.Hand = side == "l" ? .left : .right
            for digit in ["thumb", "index", "middle", "ring", "little"] {
                let tipName = "\(digit)_tip_\(side)", distalName = "\(digit)_3_\(side)"
                guard let tip = indexes[tipName], let distal = indexes[distalName] else { throw Failure.binding }
                let tipPoint = Self.position(neutral.worldMatrices[tip])
                var closest: (part: Int, vertex: Int, distance: Double)?
                for (partIndex, part) in skin.parts.enumerated() where part.hand == hand {
                    for vertex in part.positions.indices {
                        let influences = part.influences[
                            vertex * part.influencesPerVertex..<(vertex + 1) * part.influencesPerVertex]
                        guard influences.contains(where: { $0.joint == distal && $0.weight > 0.5 }) else { continue }
                        let distance = simd_distance(SIMD3<Double>(surfaces[partIndex].positions[vertex]), tipPoint)
                        if closest == nil || distance < closest!.distance { closest = (partIndex, vertex, distance) }
                    }
                }
                // The authored marker locates a real material vertex; it never substitutes for that skin.
                guard let closest, closest.distance < 0.000002 else { throw Failure.missingPad(tipName) }
                let surface = surfaces[closest.part]
                let palmar = simd_normalize(Self.direction([0, 0, -1], neutral.worldMatrices[distal]))
                var chosen: (triangle: Int, corner: Int, alignment: Double)?
                for triangle in 0..<surface.triangles.count / 3 {
                    let ids = (0..<3).map { Int(surface.triangles[triangle * 3 + $0]) }
                    guard let corner = ids.firstIndex(of: closest.vertex) else { continue }
                    var bary = SIMD3<Float>.zero
                    bary[corner] = 1
                    let contact = try surface.contact(triangle: triangle, barycentric: bary)
                    let alignment = simd_dot(SIMD3<Double>(contact.geometricNormal), palmar)
                    if chosen == nil || alignment > chosen!.alignment { chosen = (triangle, corner, alignment) }
                }
                guard let chosen, chosen.alignment > 0 else { throw Failure.missingPad(tipName) }
                var bary = SIMD3<Double>.zero
                bary[chosen.corner] = 1
                pads[tipName] = .init(part: closest.part, triangle: chosen.triangle, barycentric: bary)
            }
        }
        self.performer = performer
        self.piano = piano
        self.sourceOrder = sourceOrder
        self.shortNames = names
        self.indexes = indexes
        self.rest = rest
        self.pads = pads
        reviewers = try piano.keys.map { try .init(keyTriangles: $0.triangles) }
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
        let handMeshes: Set<String> = ["Performer_Hand_l_P0", "Performer_Hand_l_P1",
            "Performer_Hand_r_P0", "Performer_Hand_r_P1"]
        let channels = Set((0...2).flatMap { x in (0...2).flatMap { y in
            (0...2).map { "CMC_SourceDetail_\(x)\(y)\($0)" }
        } })
        let rows = binding.morphs.indices.filter { handMeshes.contains(binding.morphs[$0].mesh) }
        guard rows.count == handMeshes.count, Set(rows.map { binding.morphs[$0].mesh }) == handMeshes else {
            throw Failure.binding
        }
        var morphs = body.morphs
        for row in rows {
            guard binding.morphs[row].names.count == channels.count,
                  Set(binding.morphs[row].names) == channels else { throw Failure.binding }
            // ponytail: 作者CMC旋转向量场的27个明确通道在rest全为0；本轮固定中性形态，不伪称动态corrective。
            morphs[row] = Array(repeating: 0, count: channels.count)
        }
        return .init(time: body.time, joints: joints, morphs: morphs)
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
        let materials = try skin.materialPoints(morphWeights: morphWeights)
        let points = materials.flatMap { $0 }
        let joints = sourceOrder.enumerated().map { index, source -> PianoHandKinematics.Joint in
            let value = neutral.joints[source]
            return .init(parent: rest[index].parent, translation: SIMD3(value.position),
                rotation: simd_quatd(vector: SIMD4(value.rotation)), scale: SIMD3(value.scale))
        }
        let base = try PianoHandKinematics(joints: joints, rotations: [])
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
        let kinematics = try PianoHandKinematics(joints: joints, rotations: rotations)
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
            surfaces: try surfaceReviews(finalSurfaces, inverseKeys: inverseKeys))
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
            guard let pad = pads[name] else { throw Failure.binding }
            if let index = occupied[name] {
                let prior = contacts[index]
                guard prior.midi == note.midi else { throw Failure.conflictingContacts }
                contacts[index] = .init(ids: prior.ids + [note.id], hand: prior.hand, finger: prior.finger,
                    midi: prior.midi, part: prior.part, triangle: prior.triangle, barycentric: prior.barycentric)
            } else {
                occupied[name] = contacts.count
                contacts.append(.init(ids: [note.id], hand: side == "l" ? .left : .right,
                    finger: note.finger, midi: note.midi, part: pad.part, triangle: pad.triangle, barycentric: pad.barycentric))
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
        let materials = try skin.materialPoints(morphWeights: morphWeights)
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
        let kinematics = try PianoHandKinematics(joints: joints, rotations: rotations)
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
            let vertexIndices = (0..<3).map {
                partOffsets[contact.part] + Int(skin.parts[contact.part].triangles[contact.triangle * 3 + $0])
            }
            let pad = restPositions[vertexIndices[0]] * contact.barycentric.x
                + restPositions[vertexIndices[1]] * contact.barycentric.y
                + restPositions[vertexIndices[2]] * contact.barycentric.z
            return .init(hand: contact.hand, capIndex: contact.midi - 21, restPad: pad, footprint: footprint)
        }
        let preferences = try Self.tangentialPreferences(landings, caps: caps, triangles: posed.map(\.capTriangles))
        let demands = contacts.enumerated().map { index, contact in
            PianoHandContactSolver.Contact(vertices: (0..<3).map {
                materials[contact.part][Int(skin.parts[contact.part].triangles[contact.triangle * 3 + $0])]
            }, barycentric: contact.barycentric, cap: caps[contact.midi - 21],
               tangentialPreference: preferences[index])
        }
        func pose(_ values: [Double]) -> RecitalCompleteMotionDocument.Pose {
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
            return .init(time: time, joints: output, morphs: initial.morphs)
        }
        func skinPose(_ frame: RecitalCompleteMotionDocument.Pose, output: simd_float4x4) -> RecitalSkinSurface.Pose {
            .init(jointNames: skin.joints.map(\.name),
                jointTransforms: sourceOrder.map { frame.joints[$0].nativeTransform.matrix },
                morphWeights: morphWeights, modelToOutput: output)
        }
        let baseClearance = try clearanceGroups(materials: materials, surfaceCount: posed.count)
        let baseGroups = baseClearance.groups, baseGroupIndexes = baseClearance.indexes
        let initialValues = values
        var progress: [Progress] = []
        var previousReviews: [SurfaceReview] = []
        var candidate: Candidate?
        for pass in 1...maximumPasses {
            try Task.checkCancellation()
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
                    let influences = zip(ids, combinedWeights).flatMap { vertex, barycentric in
                        materials[part][vertex].influences.compactMap { influence -> PianoHandKinematics.Influence? in
                            let weight = influence.weight * barycentric
                            return weight == 0 ? nil : .init(joint: influence.joint,
                                localPosition: influence.localPosition, weight: weight)
                        }
                    }
                    let point = PianoHandKinematics.MaterialPoint(influences: influences)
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
                clearanceGeometry: clearanceGeometry, posedKeys: posed,
                tangentialPreferences: demands.map(\.tangentialPreference))
            let search = try PianoHandContactSolver.solve(kinematics: kinematics, initial: values,
                contacts: demands, clearanceGeometry: clearanceGeometry, modelToContact: modelMap,
                maximumIterations: 24)
            values = search.values
            let frame = pose(values)
            try binding.validate(frame)
            let posedSkin = skinPose(frame, output: modelToPiano)
            let surfaces = try skin.deform(posedSkin)
            let measurements = try contacts.map { contact in
                let skinContact = try surfaces[contact.part].contact(triangle: contact.triangle,
                    barycentric: SIMD3<Float>(contact.barycentric))
                let cap = posed[contact.midi - 21].cap
                let p = SIMD3<Double>(skinContact.position)
                let actualCap = try cap.closestContact(to: p)
                let projection = try cap.projectedMargin(at: p)
                let n = SIMD3<Double>(skinContact.geometricNormal)
                return ContactMeasurement(contact: contact, distanceMeters: actualCap.distanceMeters,
                    projectionInside: projection.projectionInside,
                    normalDot: simd_dot(n, actualCap.geometricNormal), normalY: n.y)
            }
            let reviews = try surfaceReviews(surfaces, inverseKeys: inverseKeys)
            progress.append(.init(pass: pass, clearanceGroupCount: clearanceGeometry.groups.count,
                materialPointCount: clearanceGeometry.points.count,
                iterations: search.iterations, termination: search.termination, values: search.values,
                objective: search.objective, maximumContactDistanceMeters: search.maximumContactDistanceMeters,
                maximumNormalViolation: search.maximumNormalViolation,
                minimumSearchMarginLowerBoundMeters: search.minimumSearchMarginLowerBoundMeters,
                maximumClearanceDeficitMeters: search.maximumClearanceDeficitMeters,
                steps: search.steps, contacts: measurements,
                violatingTriangles: reviews.reduce(0) { $0 + $1.report.metrics.violatingTriangles },
                unresolvedTriangles: reviews.reduce(0) { $0 + $1.report.metrics.unresolvedTriangles }))
            let result = Candidate(pose: frame, skinPose: posedSkin, search: search,
                kinematics: kinematics, initialValues: initialValues, lastSearchInput: lastSearchInput, progress: progress,
                contacts: measurements, surfaces: reviews, passes: pass)
            candidate = result
            if result.keyboardContactChecksPass { return result }
            previousReviews = reviews.filter { $0.report.status != .clear }
        }
        guard let candidate else { throw Failure.initialPose }
        return candidate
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
