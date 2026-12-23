import Accelerate
import Foundation
import simd

/// Searches one pose on the actual material geometry. A result is never a whole-surface,
/// self-collision, continuous-motion or complete-performance acceptance.
public enum PianoHandContactSolver {
    public typealias MaterialPoint = PianoHandKinematics.MaterialPoint
    public typealias KeyCap = PianoContactGeometry.KeyCap

    public static let contactDistanceScaleMeters = 0.0004
    public static let clearanceDeficitScaleMeters = 0.00005
    public static let minimumSearchClearanceMeters = 0.00002
    public static let maximumNormalDot = -0.2
    /// A nonlinear search trust region, not a performance velocity limit.
    public static let maximumMaterialStepMeters = 0.002
    public static let maximumAngularStepRadians = 0.25

    /// Soft landing preference in the canonical contact space; never a physical acceptance gate.
    public struct TangentialPreference: Sendable {
        public let locationXZ: SIMD2<Double>
        public let scaleMeters: Double

        public init(locationXZ: SIMD2<Double>, scaleMeters: Double) {
            self.locationXZ = locationXZ
            self.scaleMeters = scaleMeters
        }
    }

    public struct Contact: Sendable {
        /// Original material vertices of one calibrated palmar region; no convex hull or point proxy.
        public let vertices: [MaterialPoint]
        public let triangles: [SIMD3<Int>]
        /// A stable material anchor for the optional tangential preference only.
        public let referenceTriangle: Int
        public let barycentric: SIMD3<Double>
        public let cap: KeyCap
        public let tangentialPreference: TangentialPreference?

        public init(vertices: [MaterialPoint], triangles: [SIMD3<Int>] = [[0, 1, 2]],
                    referenceTriangle: Int = 0, barycentric: SIMD3<Double> = SIMD3(repeating: 1.0 / 3),
                    cap: KeyCap, tangentialPreference: TangentialPreference? = nil) {
            self.vertices = vertices
            self.triangles = triangles
            self.referenceTriangle = referenceTriangle
            self.barycentric = barycentric
            self.cap = cap
            self.tangentialPreference = tangentialPreference
        }
    }

    public struct ContactSample: Sendable {
        /// Index in the supplied region's original triangle order, distinct from the cap facet index.
        public let triangleIndex: Int
        public let capContact: PianoContactGeometry.KeyCapTriangleContact
        public let normal: SIMD3<Double>
        public let projectionInside: Bool
    }

    /// Shared region query for nonlinear search and actual native Float-skin verification.
    /// Equal distances retain the first supplied skin triangle. Zero distance is not nonpenetration.
    public static func measureContact(vertices: [SIMD3<Double>], triangles: [SIMD3<Int>],
                                      cap: KeyCap) throws -> ContactSample {
        guard validTriangles(vertexCount: vertices.count, triangles: triangles) else { throw Failure.invalidContact(0) }
        return try sampleContact(vertices: vertices[...], triangles: triangles, cap: cap)
    }


    public struct ContactEvidence: Sendable {
        public let closest: ContactSample
        public let support: ContactSample?
    }

    /// Keep the nearest pair for diagnostics and derivatives. A different
    /// real material point may bear on the key without changing that pair.
    public static func contactEvidence(vertices: [SIMD3<Double>], triangles: [SIMD3<Int>],
                                       cap: KeyCap) throws -> ContactEvidence {
        let closest = try measureContact(vertices: vertices, triangles: triangles, cap: cap)
        guard closest.capContact.distanceMeters <= contactDistanceScaleMeters else {
            return .init(closest: closest, support: nil)
        }
        if closest.projectionInside, closest.normal.y <= maximumNormalDot,
           simd_dot(closest.normal, closest.capContact.geometricNormal) <= maximumNormalDot,
           let directlyBelow = try cap.verticalContact(at: closest.capContact.skinPoint),
           directlyBelow.triangleIndex == closest.capContact.triangleIndex, directlyBelow.signedVerticalGapMeters >= 0 {
            return .init(closest: closest, support: closest)
        }
        var support: ContactSample?
        for (i, ids) in triangles.enumerated() {
            if i.isMultiple(of: 128) { try Task.checkCancellation() }
            let a = vertices[ids.x], b = vertices[ids.y], c = vertices[ids.z]
            let lo = simd_min(a, simd_min(b, c)), hi = simd_max(a, simd_max(b, c))
            guard hi.x >= cap.minimum.x, lo.x <= cap.maximum.x, hi.z >= cap.minimum.z, lo.z <= cap.maximum.z,
                  lo.y <= cap.maximum.y + contactDistanceScaleMeters else { continue }
            let normal = simd_normalize(simd_cross(b - a, c - a))
            let maximum = min(support?.capContact.distanceMeters ?? .infinity, contactDistanceScaleMeters)
            guard let witness = try cap.supportWitness(on: .init(a, b, c), normal: normal,
                    maximumDistance: maximum, maximumNormalDot: maximumNormalDot),
                  witness.distanceMeters < (support?.capContact.distanceMeters ?? .infinity) else { continue }
            support = .init(triangleIndex: i, capContact: witness, normal: normal, projectionInside: true)
        }
        return .init(closest: closest, support: support)
    }

    /// A coupled travel limit for two axes on the same joint, measured
    /// from the initial pose, not from the previous nonlinear iteration.
    public struct JointPairTravel: Sendable {
        public let axes: SIMD2<Int>
        public let radius: Double

        public init(axes: SIMD2<Int>, radius: Double) {
            self.axes = axes
            self.radius = radius
        }

        public static func extent(_ delta: SIMD2<Double>) -> Double { hypot(delta.x, delta.y) }

        func admissible(_ proposal: SIMD2<Double>, from origin: SIMD2<Double>) -> SIMD2<Double> {
            let delta = proposal - origin
            let norm = Self.extent(delta)
            guard norm > radius else { return proposal }
            var high = radius / norm
            let boundary = origin + high * delta
            if Self.extent(boundary - origin) <= radius { return boundary }
            var low = 0.0
            var result = origin
            // Check the value after writing the angles, not the unrounded step.
            for _ in 0...Double.significandBitCount {
                let middle = (low + high) * 0.5
                let candidate = origin + middle * delta
                if Self.extent(candidate - origin) <= radius {
                    low = middle
                    result = candidate
                } else { high = middle }
            }
            return result
        }
    }

    public struct ClearanceGroup: Hashable, Sendable {
        public let pointIndices: [Int]
        public let surfaceIndex: Int

        public init(pointIndices: [Int], surfaceIndex: Int) {
            self.pointIndices = pointIndices
            self.surfaceIndex = surfaceIndex
        }
    }

    public struct ClearanceGeometry: Sendable {
        /// Nonempty material points always participate in the nonlinear 2 mm trust region.
        public let points: [MaterialPoint]
        /// Groups and surfaces may both be empty to omit obstacle queries; this does not certify clearance.
        /// Static broad-phase membership. Every currently violated material point is differentiated.
        public let groups: [ClearanceGroup]
        public let surfaces: [PianoContactGeometry.ClosedSurface]

        public init(points: [MaterialPoint], groups: [ClearanceGroup], surfaces: [PianoContactGeometry.ClosedSurface]) {
            self.points = points
            self.groups = groups
            self.surfaces = surfaces
        }
    }

    public struct PointTarget: Sendable {
        public let point: MaterialPoint
        public let target: SIMD3<Double>

        public init(point: MaterialPoint, target: SIMD3<Double>) {
            self.point = point
            self.target = target
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case emptyProblem
        case invalidIterationBudget
        case invalidJointTravel
        case invalidModelToContact
        case invalidContact(Int)
        case invalidPointTarget(Int)
        case invalidClearanceGeometry
        case invalidClearanceGroup(Int)
        case degenerateContact(Int)
        case nonfiniteEvaluation
    }

    public enum Termination: Equatable, Sendable {
        /// Only the supplied finite-cap projection, point/normal and search-margin thresholds are met.
        case residualThresholdsReached
        case noEffectiveStep
        case iterationLimit
        case boundedStepIterationLimit
        case boundedStepOptimalityFailure
        /// The actual Accelerate status; no substitute factorization is attempted.
        case linearSolveFailure(info: Int)
        case constraintSolveFailure(status: Int)
        case constraintVerificationFailure
        case constraintResourceLimit
        case constraintDeadlineExceeded
        /// A complete endpoint reference is required before learning local separating rows.
        case initialSurfaceNotClear
    }

    public struct BlockStepTrace: Equatable, Sendable {
        public let parameterIndices: [Int]
        /// Actual regularization used for this structural block's recorded quadratic direction.
        public let damping: Double
        /// Zero means no advance (possibly the final shared-trial fallback), not satisfied constraints.
        public let acceptedFraction: Double
        /// Actual reductions in the accepted damping attempt, including a final reduction to zero.
        public let backtrackingReductions: Int
        /// Rejections across all damping attempts of this iteration; several blocks can fail one trial.
        public let materialStepRejections: Int
        /// Shared trials rejected by this block's CMC domain, across all damping attempts of this iteration.
        public let cmcDomainRejections: Int
        /// Sorted unique indices into the supplied kinematics.cmcDrivers.
        public let rejectedCMCDriverIndices: [Int]
        public let maximumRejectedMaterialPointIndex: Int?
        public let maximumRejectedMaterialStepMeters: Double?
    }

    public enum SafetyRowID: Equatable, Sendable {
        /// The assembled index includes contact/target prefixes; the material index does not.
        case clearance(assembledPointIndex: Int, materialPointIndex: Int, surfaceIndex: Int)
        case surface(PianoHandSurfaceConstraints.RowID)
    }

    public struct SafetyViolationTrace: Equatable, Sendable {
        public let id: SafetyRowID
        /// Nil means this ID was absent from the iteration's original rows, not a measured zero.
        public let previousNormalizedResidual: Double?
        /// The original comparison's value, including its zero fallback for an absent row.
        public let comparisonPreviousNormalizedResidual: Double
        public let trialNormalizedResidual: Double
        /// Restored with the original row scale. Clearance/key rows are minimum search
        /// margin minus signed distance; pair rows are the negative frozen separating gap.
        /// Neither quantity is a complete-surface penetration measurement.
        public let previousResidualMeters: Double?
        public let trialResidualMeters: Double

        init(id: SafetyRowID, previousNormalizedResidual: Double?, trialNormalizedResidual: Double) {
            self.id = id
            self.previousNormalizedResidual = previousNormalizedResidual
            comparisonPreviousNormalizedResidual = previousNormalizedResidual ?? 0
            self.trialNormalizedResidual = trialNormalizedResidual
            previousResidualMeters = previousNormalizedResidual.map { $0 * clearanceDeficitScaleMeters }
            trialResidualMeters = trialNormalizedResidual * clearanceDeficitScaleMeters
        }
    }

    /// A comparison actually reached by the Core retention gate, before complete native review.
    /// Material/CMC-rejected and unchanged blocks have no comparison record.
    /// Component predicates use the same captured scalars; their values do not assert
    /// that the unchanged short-circuit expression evaluated every operand.
    public struct BlockAcceptanceTrace: Equatable, Sendable {
        public let parameterIndices: [Int]
        public let physicalMeritBefore: Double
        public let physicalMeritAfter: Double
        public let physicalProgress: Double
        public let evaluatedFraction: Double
        /// Nil when the original branch uses zero physical merit and a pose preference.
        public let armijoUpperBound: Double?
        public let physicalMeritDecreased: Bool
        public let armijoSatisfied: Bool?
        public let createsSafetyViolation: Bool
        public let newSafetyViolations: [SafetyViolationTrace]
        /// The Core decision here, not acceptance by the later complete native surface gate.
        public let retained: Bool
    }

    public struct ConstraintTrialTrace: Equatable, Sendable {
        public let iteration: Int
        public let trial: Int
        public let proposedValues: [Double]
        public let evaluatedValues: [Double]?
        public let fractions: [Double]
        public let rejectedCMCDrivers: [Int]
        public let rejectedMaterialIndices: [Int]
        public let rejectedMaterialDistances: [Double]
        public let physicalMerits: [Double]?
        public let retainedBlocks: [Bool]
        public let accepted: Bool
        public let rejection: String?
        /// Only comparisons actually performed before the full native surface review.
        public var blockAcceptance: [BlockAcceptanceTrace] = []
        /// Corrections included in this trial's proposed values; their source trials retain their own original evidence.
        public var corrections: [ConstraintCorrectionTrace] = []
        /// Proposals queued for a later trial in the same shared budget, not already accepted or evaluated.
        public var correctionProposals: [ConstraintCorrectionTrace] = []
        public var correctionFailures: [String?] = []
        public var surfaceReview: PianoHandSurfaceConstraints.Trace? = nil
        public var surfaceAddedRows: [PianoHandSurfaceConstraints.RowID] = []
        public var surfaceBlocksBefore: [[Int]] = []
        public var surfaceBlocksAfter: [[Int]] = []
        public var surfaceDirections: [ConstraintStepTrace] = []
        public var surfaceRelinearizedMerits: [Double] = []
        /// A source correction's actual composed direction, scaled inside this same shared budget.
        public var correctionPaths: [ConstraintCorrectionPathTrace] = []
    }

    public struct ConstraintCorrectionPathTrace: Equatable, Sendable {
        public let parameterIndices: [Int]
        /// Actual material-rejected shared trial that supplied this original-start total step.
        public let sourceTrial: Int
        /// Its composed, box-bounded values minus the iteration's original values.
        public let totalStep: [Double]
        /// Applies to totalStep, not to the source correction QP certificate.
        public let fraction: Double
    }

    public struct ConstraintCorrectionTrace: Equatable, Sendable {
        public let parameterIndices: [Int]
        public let sourceTrial: Int
        public let correction: [Double]
        public let physicalRowCount: Int
        /// Dimensionless raw-row scale; only a proposal target, never an acceptance tolerance.
        public let maximumInwardProposalResidual: Double
        public let iterations: Int
        /// Projected correction verified against its own original unscaled QP rows.
        public let maximumLinearPhysicalBackwardError: Double
        /// Original correction QP, before box projection; no certificate for the composed nonlinear step.
        public let maximumNormalizedKKTResidual: Double
    }

    public struct ConstraintStepTrace: Equatable, Sendable {
        public let parameterIndices: [Int]
        public let physicalRowCount: Int
        public let physicalProgress: Double
        public let phaseOneIterations: Int
        public let preferenceIterations: Int
        public let preferenceAccepted: Bool
        /// Non-nil only for a separately verified convex combination after support exhaustion.
        /// The last source QP can still report support exhaustion in preferenceFailure.
        public let preferenceCombinationFraction: Double?
        /// Decrease in the original linear preference residual objective relative to the physical direction.
        public let preferenceCombinationObjectiveDecrease: Double?
        public let preferenceFailure: String?
        public let supportPlaneCount: Int
        public let maximumLinearMaterialStepMeters: Double
        /// Original safety bounds after box projection and material contraction.
        /// Includes fixed-progress terminal bounds when preferences are accepted;
        /// does not certify optimality or musical-time contact continuity.
        public let maximumLinearPhysicalBackwardError: Double
        /// Original source QP outputs, before box projection, contraction, or preference combination.
        /// This is not an optimality certificate for the modified or nonlinear direction.
        public let maximumNormalizedKKTResidual: Double
    }

    /// Diagnostics of accepted nonlinear search steps, not a performance motion track.
    public struct StepTrace: Equatable, Sendable {
        public let iteration: Int
        /// Linear subproblem direction, before nonlinear relaxation or separately recorded corrections.
        /// Constraint traces also record material contraction.
        public let quadraticStep: [Double]
        public let quadraticIterations: Int
        public let maximumNormalizedKKTResidual: Double
        public let values: [Double]
        public let blocks: [BlockStepTrace]
        /// One shared budget, at most 16 trials in the accepted damping attempt.
        public let sharedBacktrackingTrials: Int
        /// Cumulative across this iteration's damping attempts, not only the accepted quadratic direction.
        public let materialStepRejections: Int
        /// Shared trials containing at least one unsupported CMC driver, across all damping attempts.
        public let cmcDomainRejections: Int
        /// Sorted unique indices into the supplied kinematics.cmcDrivers.
        public let rejectedCMCDriverIndices: [Int]
        /// Strongest cumulative veto; index in ClearanceGeometry.points, with no contact/target prefix.
        public let maximumRejectedMaterialPointIndex: Int?
        public let maximumRejectedMaterialStepMeters: Double?
        public let objectiveBefore: Double
        public let objectiveAfter: Double
        public var constraintSteps: [ConstraintStepTrace] = []
        public var constraintFailures: [String?] = []
        public var constraintCorrections: [ConstraintCorrectionTrace] = []
        public var surfaceReview: PianoHandSurfaceConstraints.Trace? = nil
        public var correctionPaths: [ConstraintCorrectionPathTrace] = []
    }

    public struct Result: Sendable {
        public let values: [Double]
        public let iterations: Int
        public let termination: Termination
        public let maximumContactDistanceMeters: Double
        public let maximumPointTargetDistanceMeters: Double
        public let maximumNormalViolation: Double
        /// Signed margin to complete authored surfaces; not a Boolean-union penetration distance.
        /// Skipped safe groups contribute their current XYZ separation lower bound.
        /// Nil when no obstacle groups are supplied, including a material-only trust region.
        public let minimumSearchMarginLowerBoundMeters: Double?
        public let maximumClearanceDeficitMeters: Double
        public let objective: Double
        public let steps: [StepTrace]
        public var constraintTrials: [ConstraintTrialTrace] = []
        public var surfaceReview: PianoHandSurfaceConstraints.Trace? = nil
        public var surfaceFeatures: PianoHandSurfaceConstraints.Learned? = nil
    }

    /// Caps, targets, normals and metre thresholds use the canonical affine modelToContact output space.
    public static func solve(
        kinematics: PianoHandKinematics,
        initial: [Double],
        contacts: [Contact],
        clearanceGeometry: ClearanceGeometry? = nil,
        modelToContact: simd_double4x4 = matrix_identity_double4x4,
        pointTargets: [PointTarget] = [],
        maximumIterations: Int = 80,
        surfaceConstraints: PianoHandSurfaceConstraints? = nil,
        jointTravel: [JointPairTravel] = []
    ) throws -> Result {
        try Task.checkCancellation()
        guard maximumIterations >= 0 else { throw Failure.invalidIterationBudget }
        var occupied = Set<Int>()
        for travel in jointTravel {
            let a = travel.axes.x, b = travel.axes.y
            guard kinematics.rotations.indices.contains(a), kinematics.rotations.indices.contains(b),
                  kinematics.rotations[a].joint == kinematics.rotations[b].joint,
                  travel.radius.isFinite, travel.radius >= 0,
                  occupied.insert(a).inserted, occupied.insert(b).inserted else { throw Failure.invalidJointTravel }
        }
        try validate(modelToContact)
        let geometry = try clearanceGeometry.map { try validated($0) }
        guard !contacts.isEmpty || !pointTargets.isEmpty || geometry?.groups.isEmpty == false || surfaceConstraints != nil else {
            throw Failure.emptyProblem
        }
        var tangentialReferences: [TangentialReference?] = []
        for (index, contact) in contacts.enumerated() {
            guard validTriangles(vertexCount: contact.vertices.count, triangles: contact.triangles),
                  contact.triangles.indices.contains(contact.referenceTriangle), finite(contact.barycentric),
                  simd_reduce_min(contact.barycentric) >= 0,
                  abs(simd_reduce_add(contact.barycentric) - 1) <= 1e-10 else {
                throw Failure.invalidContact(index)
            }
            if let preference = contact.tangentialPreference {
                guard preference.locationXZ.x.isFinite, preference.locationXZ.y.isFinite,
                      preference.scaleMeters.isFinite, preference.scaleMeters > 0,
                      let reference = try? contact.cap.verticalContact(at:
                        [preference.locationXZ.x, 0, preference.locationXZ.y]) else {
                    throw Failure.invalidContact(index)
                }
                tangentialReferences.append(.init(point: reference.point, normal: reference.geometricNormal,
                                                  scaleMeters: preference.scaleMeters))
            } else {
                tangentialReferences.append(nil)
            }
        }
        for (index, target) in pointTargets.enumerated() where !finite(target.target) {
            throw Failure.invalidPointTarget(index)
        }
        let points = contacts.flatMap(\.vertices) + pointTargets.map(\.point) + (geometry?.points ?? [])
        var contactRanges: [Range<Int>] = []
        var contactOffset = 0
        for contact in contacts {
            contactRanges.append(contactOffset..<(contactOffset + contact.vertices.count))
            contactOffset += contact.vertices.count
        }
        let count = kinematics.rotations.count
        let squaredCount = count.multipliedReportingOverflow(by: count)
        guard !squaredCount.overflow else { throw Failure.nonfiniteEvaluation }
        var values = initial
        var current = try evaluate(kinematics, values: values, initial: initial, points: points,
                                   contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                                   clearanceGeometry: geometry, targets: pointTargets, modelToContact: modelToContact)
        var surfaceRuntime = surfaceConstraints.map(PianoHandSurfaceConstraints.Runtime.init)
        var surfaceSnapshot: PianoHandSurfaceConstraints.Snapshot?
        if let surfaceConstraints {
            guard let geometry else { throw Failure.invalidClearanceGeometry }
            try surfaceConstraints.validate(points: geometry.points, surfaceCount: geometry.surfaces.count)
            let snapshot = try surfaceConstraints.review(values: values)
            surfaceSnapshot = snapshot
            current.surfaceReview = snapshot.trace
            guard snapshot.trace.clear else { return result(values, current, 0, .initialSurfaceNotClear) }
            try surfaceRuntime?.refresh(reference: snapshot, corePositions: current.positions,
                offset: (contactRanges.last?.upperBound ?? 0) + pointTargets.count)
            try Task.checkCancellation()
            if surfaceRuntime?.definitions.isEmpty != true {
                current = try evaluate(kinematics, values: values, initial: initial, points: points,
                    contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                    clearanceGeometry: geometry, targets: pointTargets, modelToContact: modelToContact,
                    surfaceRuntime: surfaceRuntime)
            }
            current.surfaceReview = snapshot.trace
        }
        if current.thresholdsMet {
            var answer = result(values, current, 0, .residualThresholdsReached)
            answer.surfaceFeatures = surfaceRuntime?.learned
            return answer
        }
        if maximumIterations == 0 { return result(values, current, 0, .iterationLimit) }
        guard count > 0 else { return result(values, current, 0, .noEffectiveStep) }
        // Initial evaluation validates every influence before structural indices are inspected.
        let surfaceOffset = (contactRanges.last?.upperBound ?? 0) + pointTargets.count
        let dependencies = try SearchDependencies(kinematics: kinematics, points: points, contactRanges: contactRanges,
            surfaceSupports: surfaceSupports(surfaceRuntime, offset: surfaceOffset),
            additionalCouplings: surfaceCouplings(surfaceRuntime, offset: surfaceOffset))
        guard !dependencies.parameters.isEmpty else { return result(values, current, 0, .noEffectiveStep) }

        if !contacts.isEmpty || geometry?.groups.isEmpty == false || surfaceRuntime != nil || !jointTravel.isEmpty {
            return try solvePhysical(kinematics: kinematics, initial: initial, contacts: contacts,
                geometry: geometry, modelToContact: modelToContact, pointTargets: pointTargets,
                points: points, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                dependencies: dependencies, current: current, maximumIterations: maximumIterations,
                surfaceRuntime: surfaceRuntime, surfaceSnapshot: surfaceSnapshot, jointTravel: jointTravel)
        }
        // Pure point-anchor preparation retains its existing bounded least-squares path.
        // A rejected contact search never enters this branch.
        var damping = Array(repeating: 0.001, count: dependencies.parameters.count)
        var steps: [StepTrace] = []
        for iteration in 0..<maximumIterations {
            try Task.checkCancellation()
            var gradient = Array(repeating: 0.0, count: count)
            var normal = Array(repeating: 0.0, count: squaredCount.partialValue)
            for row in current.rows {
                for i in 0..<count {
                    gradient[i] += row.gradient[i] * row.value
                    for j in 0..<count {
                        normal[i * count + j] += row.gradient[i] * row.gradient[j]
                    }
                }
            }
            guard gradient.allSatisfy(\.isFinite), normal.allSatisfy(\.isFinite) else {
                throw Failure.nonfiniteEvaluation
            }
            let lower = values.indices.map {
                max(-maximumAngularStepRadians, kinematics.rotations[$0].range.lowerBound - values[$0])
            }
            let upper = values.indices.map {
                min(maximumAngularStepRadians, kinematics.rotations[$0].range.upperBound - values[$0])
            }
            let currentObjectives = current.blockObjectives(dependencies)
            var next: (values: [Double], state: State)?
            var materialStepRejections = 0
            var cmcDomainRejections = 0
            var rejectedCMCDrivers: Set<Int> = []
            var blockCMCDomainRejections = Array(repeating: 0, count: dependencies.parameters.count)
            var blockRejectedCMCDrivers = Array(repeating: Set<Int>(), count: dependencies.parameters.count)
            var maximumRejectedMaterial: (index: Int, distance: Double)?
            var blockMaterialRejections = Array(repeating: 0, count: dependencies.parameters.count)
            var blockMaximumRejected = Array<(index: Int, distance: Double)?>(repeating: nil, count: dependencies.parameters.count)
            for _ in 0..<8 {
                var damped = normal
                for i in 0..<count {
                    let regularization = dependencies.parameterBlocks[i].map { damping[$0] } ?? 0.001
                    damped[i * count + i] += regularization * max(1, normal[i * count + i])
                }
                guard damped.allSatisfy(\.isFinite) else { throw Failure.nonfiniteEvaluation }
                let quadratic: BoundedStep
                switch boundedStep(matrix: damped, gradient: gradient, lower: lower, upper: upper) {
                case .success(let solution):
                    quadratic = solution
                case .failure(.linearSolveFailure(let info)):
                    return result(values, current, iteration, .linearSolveFailure(info: info), steps)
                case .failure(.iterationLimit):
                    return result(values, current, iteration, .boundedStepIterationLimit, steps)
                case .failure(.optimalityNotResolved):
                    return result(values, current, iteration, .boundedStepOptimalityFailure, steps)
                case .failure(.invalidInput), .failure(.nonfinite):
                    throw Failure.nonfiniteEvaluation
                }
                if quadratic.step.allSatisfy({ $0 == 0 }) { break }
                // Each structural block relaxes the same verified quadratic direction, within its original box.
                var fractions = dependencies.parameters.map { parameters -> Double in
                    guard parameters.contains(where: { quadratic.step[$0] != 0 }) else { return 0 }
                    var fraction = 2.0
                    for i in parameters {
                        let value = quadratic.step[i]
                        if value > 0, fraction * value > upper[i] {
                            fraction = min(fraction, upper[i] / value)
                        } else if value < 0, fraction * value < lower[i] {
                            fraction = min(fraction, lower[i] / value)
                        }
                    }
                    while fraction > 1, parameters.contains(where: {
                        let value = fraction * quadratic.step[$0]
                        return value < lower[$0] || value > upper[$0]
                    }) { fraction = fraction.nextDown }
                    return fraction
                }
                var retained = fractions.map { $0 == 0 }
                var reductions = Array(repeating: 0, count: fractions.count)
                func reduce(_ block: Int, materialDistance: Double? = nil) {
                    guard fractions[block] > 0 else { return }
                    fractions[block] = reducedFraction(fractions[block], materialDistance: materialDistance)
                    reductions[block] += 1
                    retained[block] = false
                }
                for backtrack in 0..<16 {
                    try Task.checkCancellation()
                    // ponytail: 只在第16次开始前保留已证下降块；未决块归零后仍占用这唯一一次合成验收。
                    if backtrack == 15, retained.indices.contains(where: { retained[$0] && fractions[$0] > 0 }) {
                        for block in fractions.indices where !retained[block] {
                            if fractions[block] > 0 { reductions[block] += 1 }
                            fractions[block] = 0
                            retained[block] = true
                        }
                    }
                    var trialValues = values.indices.map { i in
                        guard let block = dependencies.parameterBlocks[i] else { return values[i] }
                        let domain = kinematics.rotations[i].range
                        // Only interpolation rounding is clamped; the direction already satisfies the same joint/angular box.
                        return min(domain.upperBound, max(domain.lowerBound,
                            values[i] + fractions[block] * quadratic.step[i]))
                    }
                    if trialValues == values { break }
                    do {
                        let domainViolations = try kinematics.cmcDomainViolations(values: trialValues)
                        var domainRejectedBlocks: Set<Int> = []
                        for violation in domainViolations {
                            guard let block = dependencies.cmcDriverBlocks[violation.driver] else {
                                // A fixed driver's pose cannot change after the fully validated initial evaluation.
                                throw PianoCMCCorrectiveField.Failure.outOfDomain(violation.canonicalRotationVector)
                            }
                            domainRejectedBlocks.insert(block)
                            rejectedCMCDrivers.insert(violation.driver)
                            blockRejectedCMCDrivers[block].insert(violation.driver)
                        }
                        if !domainRejectedBlocks.isEmpty {
                            cmcDomainRejections += 1
                            for block in domainRejectedBlocks {
                                blockCMCDomainRejections[block] += 1
                                retained[block] = false
                                for parameter in dependencies.parameters[block] { trialValues[parameter] = values[parameter] }
                            }
                            // ponytail: 域外块恢复当前合法值后仍完整求值；本次共享试探保留独立块的真实下降证据。
                            if trialValues == values {
                                for block in domainRejectedBlocks { reduce(block) }
                                continue
                            }
                        }
                        let trial = try evaluate(kinematics, values: trialValues, initial: initial, points: points,
                            contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                            clearanceGeometry: geometry, targets: pointTargets,
                            modelToContact: modelToContact, previousPositions: geometry == nil ? nil : current.positions,
                            dependencies: dependencies)
                        let trialObjectives = trial.blockObjectives(dependencies)
                        let rejectedBlocks = Set(trial.materialStepFailures.map(\.block)).union(domainRejectedBlocks)
                        if !trial.materialStepFailures.isEmpty {
                            materialStepRejections += 1
                            for failure in trial.materialStepFailures {
                                blockMaterialRejections[failure.block] += 1
                                if failure.distance > (blockMaximumRejected[failure.block]?.distance ?? 0) {
                                    blockMaximumRejected[failure.block] = (failure.index, failure.distance)
                                }
                                if failure.distance > (maximumRejectedMaterial?.distance ?? 0) {
                                    maximumRejectedMaterial = (failure.index, failure.distance)
                                }
                            }
                        }
                        for block in fractions.indices {
                            let parameters = dependencies.parameters[block]
                            if rejectedBlocks.contains(block) {
                                retained[block] = false
                            } else if parameters.allSatisfy({ trialValues[$0] == values[$0] }) {
                                fractions[block] = 0
                                retained[block] = true
                            } else {
                                let directionalChange = parameters.reduce(0.0) {
                                    $0 + gradient[$1] * (trialValues[$1] - values[$1])
                                }
                                retained[block] = sufficientDecrease(before: currentObjectives[block],
                                    after: trialObjectives[block], directionalChange: directionalChange)
                            }
                        }
                        let directionalChange = values.indices.reduce(0.0) {
                            $0 + gradient[$1] * (trialValues[$1] - values[$1])
                        }
                        // Constant rows remain in this original global gate, and global feasibility keeps its original priority.
                        if trial.thresholdsMet || (retained.allSatisfy { $0 }
                            && sufficientDecrease(before: current.objective, after: trial.objective,
                                                  directionalChange: directionalChange)) {
                            // Global threshold success still wins, but the trace must describe the complete legal pose evaluated.
                            for block in domainRejectedBlocks {
                                if fractions[block] > 0 { reductions[block] += 1 }
                                fractions[block] = 0
                            }
                            next = (trialValues, trial)
                            let blockTraces = fractions.indices.map { block in
                                BlockStepTrace(parameterIndices: dependencies.parameters[block], damping: damping[block],
                                    acceptedFraction: fractions[block], backtrackingReductions: reductions[block],
                                    materialStepRejections: blockMaterialRejections[block],
                                    cmcDomainRejections: blockCMCDomainRejections[block],
                                    rejectedCMCDriverIndices: blockRejectedCMCDrivers[block].sorted(),
                                    maximumRejectedMaterialPointIndex: blockMaximumRejected[block]?.index,
                                    maximumRejectedMaterialStepMeters: blockMaximumRejected[block]?.distance)
                            }
                            steps.append(.init(iteration: iteration + 1,
                                quadraticStep: quadratic.step, quadraticIterations: quadratic.iterations,
                                maximumNormalizedKKTResidual: quadratic.maximumNormalizedKKTResidual,
                                values: trialValues, blocks: blockTraces, sharedBacktrackingTrials: backtrack + 1,
                                materialStepRejections: materialStepRejections,
                                cmcDomainRejections: cmcDomainRejections,
                                rejectedCMCDriverIndices: rejectedCMCDrivers.sorted(),
                                maximumRejectedMaterialPointIndex: maximumRejectedMaterial?.index,
                                maximumRejectedMaterialStepMeters: maximumRejectedMaterial?.distance,
                                objectiveBefore: current.objective, objectiveAfter: trial.objective))
                            break
                        }
                        // A failed combined global gate is never replaced by the separately rounded block sums.
                        if retained.allSatisfy({ $0 }) { break }
                        for block in fractions.indices where !retained[block] {
                            reduce(block, materialDistance: trial.materialStepFailures.first { $0.block == block }?.distance)
                        }
                    } catch {
                        guard invalidTrial(error) else { throw error }
                        // An unattributed nonfinite/degenerate trial is not evidence that any block may be retained.
                        for block in fractions.indices { reduce(block) }
                    }
                }
                if next != nil { break }
                for block in damping.indices where dependencies.parameters[block].contains(where: { quadratic.step[$0] != 0 }) {
                    damping[block] *= 10
                }
            }
            guard let next else { return result(values, current, iteration, .noEffectiveStep, steps) }
            values = next.values
            current = next.state
            if current.thresholdsMet { return result(values, current, iteration + 1, .residualThresholdsReached, steps) }
            let trace = steps[steps.count - 1]
            for block in damping.indices {
                if trace.blocks[block].acceptedFraction > 0 {
                    damping[block] = max(1e-9, damping[block] * 0.3)
                } else if dependencies.parameters[block].contains(where: { trace.quadraticStep[$0] != 0 }) {
                    // A different block's accepted step is not evidence that this local model predicted descent.
                    damping[block] *= 10
                }
            }
        }
        return result(values, current, maximumIterations, .iterationLimit, steps)
    }

    /// A measured displacement proposes a shorter trial; it never certifies nonlinear feasibility.
    private static func reducedFraction(_ fraction: Double, materialDistance: Double?) -> Double {
        let binary = fraction > 1 ? 1 : fraction * 0.5
        guard let distance = materialDistance, distance.isFinite, distance > maximumMaterialStepMeters else {
            return binary
        }
        // Preserve the binary step when nonlinear growth would propose a much smaller move.
        // The 10% contraction at or below one avoids near-boundary/Float plateaus.
        let upper = fraction > 1 ? 1 : fraction * 0.9
        let measured = fraction * (maximumMaterialStepMeters / distance)
        return max(0, min(upper, min(fraction.nextDown, max(binary, measured))))
    }

    private struct PhysicalDirection {
        let step: [Double]
        let trace: ConstraintStepTrace
    }

    private static func constraintTermination(_ failure: PianoContactQP.Failure) -> Termination {
        switch failure {
        case .resourceLimit, .allocationFailure: .constraintResourceLimit
        case .deadlineExceeded: .constraintDeadlineExceeded
        case .libraryStatus(let status): .constraintSolveFailure(status: status)
        case .invalidInput, .nonfiniteResult, .unverifiedResult: .constraintVerificationFailure
        }
    }

    /// Upper end of the feasible segment from a verified material movement to a preference movement.
    /// Returning nil discards the proposal. The caller must recheck the actual J * combined direction.
    static func materialPreferenceFraction(
        physical: SIMD3<Double>, preference: SIMD3<Double>
    ) -> Double? {
        guard finite(physical), finite(preference) else { return nil }
        let radius = maximumMaterialStepMeters
        let length = simd_length(physical)
        guard length.isFinite, length <= radius else { return nil }
        let preferenceScale = max(abs(preference.x), max(abs(preference.y), abs(preference.z)))
        if preferenceScale <= radius, simd_length(preference) <= radius { return 1 }
        let difference = preference - physical
        guard finite(difference) else { return nil }
        let scale = max(abs(difference.x), max(abs(difference.y), abs(difference.z)))
        guard scale > 0 else { return 1 }
        // Solve in t = beta * scale / radius. All quadratic coefficients are O(1);
        // neither a huge preference vector nor a very short segment is squared unscaled.
        let origin = physical / radius
        let tangent = difference / scale
        let a = simd_dot(tangent, tangent)
        let h = simd_dot(origin, tangent)
        let c = -((radius - length) / radius) * (1 + length / radius)
        guard a.isFinite, a > 0, h.isFinite, c.isFinite, c <= 0 else { return nil }
        if c == 0, h >= 0 { return 0 }
        let discriminant = h * h - a * c
        guard discriminant.isFinite, discriminant >= 0 else { return nil }
        let root = sqrt(discriminant)
        let end: Double
        if h >= 0 {
            let denominator = root + h
            guard denominator > 0 else { return nil }
            end = -c / denominator
        } else {
            end = (root - h) / a
        }
        let fraction = (end * radius) / scale
        guard fraction.isFinite, fraction >= 0 else { return nil }
        return min(1, fraction)
    }

    private struct QPConstraintIdentity: Hashable {
        let coefficients: [Double]
        let lower: Double
        let upper: Double
    }

    /// Preserve the first of strictly equal QP rows. Physical rows, objective weights,
    /// source identities and structural dependencies remain with their original owners.
    /// Different bounds, near-equal coefficients and distinct zero rows are never merged.
    static func assembledQPConstraints(
        _ constraints: [PianoContactQP.Constraint], variableCount: Int
    ) throws -> Swift.Result<[PianoContactQP.Constraint], PianoContactQP.Failure> {
        try Task.checkCancellation()
        guard variableCount > 0 else { return .failure(.invalidInput) }
        guard variableCount <= PianoContactQP.maximumVariables else { return .failure(.resourceLimit) }
        var identities: Set<QPConstraintIdentity> = []
        var result: [PianoContactQP.Constraint] = []
        for (index, row) in constraints.enumerated() {
            if index % 1_024 == 0 { try Task.checkCancellation() }
            guard row.coefficients.count == variableCount, row.coefficients.allSatisfy(\.isFinite),
                  row.lower.isFinite, row.upper.isFinite, row.lower <= row.upper else {
                return .failure(.invalidInput)
            }
            let identity = QPConstraintIdentity(coefficients: row.coefficients, lower: row.lower, upper: row.upper)
            if identities.insert(identity).inserted {
                guard result.count < PianoContactQP.maximumConstraints else { return .failure(.resourceLimit) }
                result.append(row)
            }
        }
        return .success(result)
    }

    private static func physicalDirection(
        parameters: [Int], rows: [PhysicalRow], preferences: [Row],
        lower: [Double], upper: [Double], materialIndices: [Int],
        materialJacobians: [[SIMD3<Double>]]
    ) throws -> Swift.Result<PhysicalDirection, PianoContactQP.Failure> {
        let count = parameters.count
        guard count <= PianoContactQP.maximumVariables else { return .failure(.resourceLimit) }
        let physical = rows.map(\.row)
        let safetyIndices = physical.indices.filter { rows[$0].isSafetyConstraint }
        let allIndices = Array(physical.indices)
        let violations = physical.map { max(0, $0.value) }
        func bounds(_ variableCount: Int) -> [PianoContactQP.Constraint] {
            parameters.enumerated().map { local, global in
                var row = Array(repeating: 0.0, count: variableCount)
                row[local] = 1
                return .init(coefficients: row, lower: lower[global], upper: upper[global])
            }
        }
        func materialReview(_ step: [Double]) throws -> (distance: Double, index: Int?, movement: SIMD3<Double>) {
            var worst = (distance: 0.0, index: Optional<Int>.none, movement: SIMD3<Double>.zero)
            for (ordinal, index) in materialIndices.enumerated() {
                if ordinal % 1_024 == 0 { try Task.checkCancellation() }
                var movement = SIMD3<Double>.zero
                for (local, parameter) in parameters.enumerated() {
                    movement += materialJacobians[index][parameter] * step[local]
                }
                let distance = simd_length(movement)
                guard finite(movement), distance.isFinite else { throw Failure.nonfiniteEvaluation }
                if distance > worst.distance { worst = (distance, index, movement) }
            }
            return worst
        }
        func projectToStepBox(_ step: [Double]) -> [Double] {
            parameters.enumerated().map { local, global in min(upper[global], max(lower[global], step[local])) }
        }
        func linearPhysicsBackwardError(_ step: [Double], limits: [Double], indices: [Int]) -> Double {
            var maximum = 0.0
            for index in indices {
                let row = physical[index]
                var change = 0.0, absoluteProducts = 0.0
                for (local, parameter) in parameters.enumerated() {
                    let product = row.gradient[parameter] * step[local]
                    change += product
                    absoluteProducts += abs(product)
                }
                let error = PianoContactQP.primalBackwardError(actual: change,
                    absoluteProducts: absoluteProducts,
                    lower: -PianoContactQP.unbounded, upper: limits[index])
                guard error.isFinite else { return .infinity }
                maximum = max(maximum, error)
            }
            return maximum
        }
        let physicalLimits = physical.map { max(0, -$0.value) }
        var initialConstraints = safetyIndices.map { index in
            let row = physical[index]
            return PianoContactQP.Constraint(coefficients: parameters.map { row.gradient[$0] },
                lower: -PianoContactQP.unbounded, upper: physicalLimits[index])
        }
        initialConstraints += bounds(count)
        let phaseOneConstraints: [PianoContactQP.Constraint]
        switch try assembledQPConstraints(initialConstraints, variableCount: count) {
        case .failure(let failure): return .failure(failure)
        case .success(let assembled): phaseOneConstraints = assembled
        }
        var direction = Array(repeating: 0.0, count: count)
        var progress = 0.0, phaseOneIterations = 0, maximumKKT = 0.0
        if violations.contains(where: { $0 > 0 }) {
            var hessian = Array(repeating: 0.0, count: count * count)
            var gradient = Array(repeating: 0.0, count: count)
            for (index, row) in physical.enumerated() where violations[index] > 0 {
                for i in 0..<count {
                    let first = row.gradient[parameters[i]]
                    gradient[i] += first * violations[index]
                    for j in 0..<count { hessian[i * count + j] += first * row.gradient[parameters[j]] }
                }
            }
            for i in 0..<count { hessian[i * count + i] += 0.001 * max(1, hessian[i * count + i]) }
            switch try PianoContactQP.solve(matrix: hessian, gradient: gradient, constraints: phaseOneConstraints) {
            case .failure(let failure): return .failure(failure)
            case .success(let solution):
                direction = projectToStepBox(solution.values)
                phaseOneIterations = solution.iterations
                maximumKKT = max(solution.maximumPrimalBackwardError,
                    max(solution.maximumStationarityBackwardError, solution.maximumComplementarityBackwardError))
            }
        }
        // The parameter box is exact. Recheck modified directions against the
        // original safety bounds using the same numerical error model as the QP.
        // An exact-zero dot-product gate can freeze a block on roundoff; the
        // subsequent nonlinear physical gates have no such numerical allowance.
        let projectedError = linearPhysicsBackwardError(direction, limits: physicalLimits, indices: safetyIndices)
        guard projectedError <= PianoContactQP.primalBackwardErrorLimit else {
            return .failure(.unverifiedResult("physical rows after exact step-box projection: \(projectedError)"))
        }
        // Contact and point-target rows describe the unplayed terminal pose. Their positive
        // residuals share the original objective and may trade progress with one another.
        // Clearance/surface rows retain their original per-iterate safety constraints.
        // Radial contraction preserves those nonnegative-right-hand-side constraints.
        var material = try materialReview(direction)
        for _ in 0..<8 where material.distance > maximumMaterialStepMeters {
            let factor = (maximumMaterialStepMeters / material.distance).nextDown
            guard factor.isFinite, factor >= 0, factor < 1 else { return .failure(.nonfiniteResult) }
            direction = direction.map { $0 * factor }
            material = try materialReview(direction)
        }
        guard material.distance <= maximumMaterialStepMeters else { return .failure(.unverifiedResult("complete linear material norm \(material.distance)")) }
        let physicalBackwardError = linearPhysicsBackwardError(direction, limits: physicalLimits, indices: safetyIndices)
        guard physicalBackwardError <= PianoContactQP.primalBackwardErrorLimit else {
            return .failure(.unverifiedResult("physical rows after full-material contraction: \(physicalBackwardError)"))
        }
        var finalBackwardError = physicalBackwardError
        let physicalDirection = direction
        let physicalMaterial = material
        let realizedChanges = physical.map { row in
            zip(parameters, direction).reduce(0.0) { $0 + row.gradient[$1.0] * $1.1 }
        }
        let beforeMerit = violations.reduce(0) { $0 + $1 * $1 }
        let afterMerit = physical.indices.reduce(0.0) { sum, index in
            let violation = max(0, physical[index].value + realizedChanges[index])
            return sum + violation * violation
        }
        progress = beforeMerit > 0 ? max(0, 1 - afterMerit / beforeMerit) : 0
        let fixedProgressLimits = physical.enumerated().map { index, row in
            if !rows[index].isSafetyConstraint {
                // Every terminal hinge stays no worse than phase one, including a goal
                // that phase one temporarily worsened. The physical step remains feasible.
                return max(-row.value, realizedChanges[index])
            }
            return violations[index] > 0 ? min(0, realizedChanges[index]) : -row.value
        }
        var constraints = physical.enumerated().map { index, row in
            PianoContactQP.Constraint(coefficients: parameters.map { row.gradient[$0] },
                lower: -PianoContactQP.unbounded, upper: fixedProgressLimits[index])
        }
        constraints += bounds(count)
        var hessian = Array(repeating: 0.0, count: count * count)
        var gradient = Array(repeating: 0.0, count: count)
        for row in preferences {
            for i in 0..<count {
                let first = row.gradient[parameters[i]]
                gradient[i] += first * row.value
                for j in 0..<count { hessian[i * count + j] += first * row.gradient[parameters[j]] }
            }
        }
        for i in 0..<count { hessian[i * count + i] += 0.001 * max(1, hessian[i * count + i]) }
        var supports: [[Double]] = []
        func support(_ review: (distance: Double, index: Int?, movement: SIMD3<Double>)) -> [Double]? {
            guard let index = review.index, review.distance > 0 else { return nil }
            let normal = review.movement / review.distance
            return parameters.map { simd_dot(normal, materialJacobians[index][$0]) / maximumMaterialStepMeters }
        }
        if let plane = support(material) {
            supports.append(plane)
            constraints.append(.init(coefficients: plane, lower: -PianoContactQP.unbounded, upper: 1))
        }
        var preferenceAccepted = false, preferenceIterations = 0
        var preferenceFailure: String?
        var exhaustedPreference: (step: [Double], sourceKKT: Double)?
        var combinationFraction: Double?, combinationDecrease: Double?
        // A bounded separation phase optimizes preferences at the already attainable progress.
        // After exhaustion, only a fully certified useful segment can replace the physical direction.
        for attempt in 0..<8 {
            try Task.checkCancellation()
            let assembly = try assembledQPConstraints(constraints, variableCount: count)
            guard case .success(let preferenceConstraints) = assembly else {
                if case .failure(let failure) = assembly { preferenceFailure = String(describing: failure) }
                break
            }
            let answer = try PianoContactQP.solve(matrix: hessian, gradient: gradient, constraints: preferenceConstraints)
            guard case .success(let solution) = answer else {
                if case .failure(let reason) = answer { preferenceFailure = String(describing: reason) }
                break
            }
            preferenceIterations += solution.iterations
            let candidate = projectToStepBox(solution.values)
            let candidateError = linearPhysicsBackwardError(candidate, limits: fixedProgressLimits, indices: allIndices)
            guard candidateError <= PianoContactQP.primalBackwardErrorLimit else {
                preferenceFailure = "fixed physical progress after exact step-box projection: \(candidateError)"
                break
            }
            let trial = try materialReview(candidate)
            if trial.distance <= maximumMaterialStepMeters {
                direction = candidate
                material = trial
                finalBackwardError = candidateError
                preferenceAccepted = true
                maximumKKT = max(maximumKKT, max(solution.maximumPrimalBackwardError,
                    max(solution.maximumStationarityBackwardError, solution.maximumComplementarityBackwardError)))
                break
            }
            if attempt == 7 {
                exhaustedPreference = (candidate, max(solution.maximumPrimalBackwardError,
                    max(solution.maximumStationarityBackwardError, solution.maximumComplementarityBackwardError)))
            }
            guard let plane = support(trial) else { break }
            guard !supports.contains(plane) else {
                exhaustedPreference = (candidate, max(solution.maximumPrimalBackwardError,
                    max(solution.maximumStationarityBackwardError, solution.maximumComplementarityBackwardError)))
                preferenceFailure = "complete material support repeated"
                break
            }
            supports.append(plane)
            constraints.append(.init(coefficients: plane, lower: -PianoContactQP.unbounded, upper: 1))
        }
        if !preferenceAccepted {
            direction = physicalDirection
            material = physicalMaterial
            if preferenceFailure == nil { preferenceFailure = "complete material support iteration limit" }
            if let proposal = exhaustedPreference {
                var fraction = 1.0
                for (ordinal, index) in materialIndices.enumerated() {
                    if ordinal % 1_024 == 0 { try Task.checkCancellation() }
                    var first = SIMD3<Double>.zero, last = SIMD3<Double>.zero
                    for (local, parameter) in parameters.enumerated() {
                        first += materialJacobians[index][parameter] * physicalDirection[local]
                        last += materialJacobians[index][parameter] * proposal.step[local]
                    }
                    guard let end = materialPreferenceFraction(physical: first, preference: last) else {
                        fraction = 0
                        break
                    }
                    fraction = min(fraction, end)
                    if fraction == 0 { break }
                }
                // Stay on the feasible side of a computed root; no additional QP or FK trial.
                if fraction > 0, fraction < 1 { fraction = fraction.nextDown }
                if fraction > 0 {
                    let combined = zip(physicalDirection, proposal.step).map {
                        $0 == $1 ? $0 : (1 - fraction) * $0 + fraction * $1
                    }
                    let inBox = parameters.enumerated().allSatisfy {
                        combined[$0.offset].isFinite &&
                            lower[$0.element] <= combined[$0.offset] && combined[$0.offset] <= upper[$0.element]
                    }
                    if inBox, combined != physicalDirection, combined.contains(where: { $0 != 0 }) {
                        do {
                            let review = try materialReview(combined)
                            let error = linearPhysicsBackwardError(combined, limits: fixedProgressLimits, indices: allIndices)
                            func preferenceObjective(_ step: [Double]) -> Double {
                                var objective = 0.0
                                for row in preferences {
                                    var residual = row.value
                                    for (local, parameter) in parameters.enumerated() {
                                        residual += row.gradient[parameter] * step[local]
                                    }
                                    guard residual.isFinite else { return .infinity }
                                    objective += 0.5 * residual * residual
                                    guard objective.isFinite else { return .infinity }
                                }
                                return objective
                            }
                            let before = preferenceObjective(physicalDirection)
                            let after = preferenceObjective(combined)
                            if review.distance <= maximumMaterialStepMeters,
                               error <= PianoContactQP.primalBackwardErrorLimit,
                               before.isFinite, after.isFinite, after < before {
                                direction = combined
                                material = review
                                finalBackwardError = error
                                preferenceAccepted = true
                                combinationFraction = fraction
                                combinationDecrease = before - after
                                maximumKKT = max(maximumKKT, proposal.sourceKKT)
                            }
                        } catch Failure.nonfiniteEvaluation {
                            // An unrepresentable combination is rejected; the certified physical direction remains.
                            // Cancellation and all other errors still propagate.
                        }
                    }
                }
            }
        }
        return .success(.init(step: direction, trace: .init(parameterIndices: parameters,
            physicalRowCount: rows.count, physicalProgress: progress, phaseOneIterations: phaseOneIterations,
            preferenceIterations: preferenceIterations, preferenceAccepted: preferenceAccepted,
            preferenceCombinationFraction: combinationFraction,
            preferenceCombinationObjectiveDecrease: combinationDecrease,
            preferenceFailure: preferenceFailure,
            supportPlaneCount: supports.count, maximumLinearMaterialStepMeters: material.distance,
            maximumLinearPhysicalBackwardError: finalBackwardError,
            maximumNormalizedKKTResidual: maximumKKT)))
    }


    private struct PhysicalCorrection {
        let step: [Double]
        let trace: ConstraintCorrectionTrace
    }

    private static func secondOrderCorrection(
        parameters: [Int], rows: [PhysicalRow], originalRows: [PhysicalRowID: Double],
        originalValues: [Double], trialValues: [Double], lower: [Double], upper: [Double],
        sourceTrial: Int
    ) throws -> Swift.Result<PhysicalCorrection, PianoContactQP.Failure> {
        try Task.checkCancellation()
        let count = parameters.count
        guard count > 0 else { return .failure(.invalidInput) }
        guard count <= PianoContactQP.maximumVariables else { return .failure(.resourceLimit) }
        var matrix = Array(repeating: 0.0, count: count * count)
        for i in 0..<count { matrix[i * count + i] = 1 }
        let correctionLower = parameters.map { originalValues[$0] + lower[$0] - trialValues[$0] }
        let correctionUpper = parameters.map { originalValues[$0] + upper[$0] - trialValues[$0] }
        var constraints: [PianoContactQP.Constraint] = []
        for i in 0..<count {
            var coefficients = Array(repeating: 0.0, count: count)
            coefficients[i] = 1
            constraints.append(.init(coefficients: coefficients, lower: correctionLower[i], upper: correctionUpper[i]))
        }
        var maximumReserve = 0.0
        for physical in rows {
            let row = physical.row
            let previouslySafe = physical.isSafetyConstraint && (originalRows[physical.id] ?? 0) <= 0
            let reserve = previouslySafe ? max(0, row.value) : 0
            maximumReserve = max(maximumReserve, reserve)
            // The observed nonlinear residual supplies an O(step²) inward proposal target.
            // This is not physical tolerance: the unchanged nonlinear gate still requires no new violation.
            // Terminal goals preserve the current trial's hinge, including an allowed tradeoff
            // from the iteration origin. Only a newly violated safety row asks for inward repair.
            let ceiling = previouslySafe ? -reserve : max(0, row.value)
            constraints.append(.init(coefficients: parameters.map { row.gradient[$0] },
                lower: -PianoContactQP.unbounded, upper: ceiling - row.value))
        }
        guard maximumReserve > 0 else { return .failure(.invalidInput) }
        let correctionConstraints: [PianoContactQP.Constraint]
        switch try assembledQPConstraints(constraints, variableCount: count) {
        case .failure(let failure): return .failure(failure)
        case .success(let assembled): correctionConstraints = assembled
        }
        let solved = try PianoContactQP.solve(matrix: matrix, gradient: Array(repeating: 0, count: count),
                                               constraints: correctionConstraints)
        switch solved {
        case .failure(let failure): return .failure(failure)
        case .success(let solution):
            let correction = (0..<count).map {
                min(correctionUpper[$0], max(correctionLower[$0], solution.values[$0]))
            }
            var error = 0.0
            for row in constraints {
                var actual = 0.0, products = 0.0
                for (coefficient, value) in zip(row.coefficients, correction) {
                    actual += coefficient * value
                    products += abs(coefficient * value)
                }
                error = max(error, PianoContactQP.primalBackwardError(actual: actual,
                    absoluteProducts: products, lower: row.lower, upper: row.upper))
            }
            guard error <= PianoContactQP.primalBackwardErrorLimit else {
                return .failure(.unverifiedResult("second-order correction after exact original-step box projection"))
            }
            return .success(.init(step: correction, trace: .init(parameterIndices: parameters,
                sourceTrial: sourceTrial, correction: correction, physicalRowCount: rows.count,
                maximumInwardProposalResidual: maximumReserve, iterations: solution.iterations,
                maximumLinearPhysicalBackwardError: error,
                maximumNormalizedKKTResidual: max(solution.maximumPrimalBackwardError,
                    max(solution.maximumStationarityBackwardError, solution.maximumComplementarityBackwardError)))))
        }
    }

    private static func surfaceSupports(_ runtime: PianoHandSurfaceConstraints.Runtime?, offset: Int) -> [[Int]] {
        guard let runtime else { return [] }
        return runtime.definitions.map { row in row.vertices.map { offset + runtime.geometry.pointIndices[$0] } }
    }
    private static func surfaceCouplings(_ runtime: PianoHandSurfaceConstraints.Runtime?, offset: Int) -> [[Int]] {
        guard let runtime else { return [] }
        let geometry = runtime.geometry
        let pairs = runtime.learned.pairs.map { pair -> [Int] in
            let a = geometry.triangles[pair.first], b = geometry.triangles[pair.second]
            return [a.x, a.y, a.z, b.x, b.y, b.z].map { offset + geometry.pointIndices[$0] }
        }
        return pairs + runtime.learned.keys.map { $0.support.vertices.map { offset + geometry.pointIndices[$0] } }
    }

    private static func solvePhysical(
        kinematics: PianoHandKinematics, initial: [Double], contacts: [Contact],
        geometry: PreparedClearanceGeometry?, modelToContact: simd_double4x4, pointTargets: [PointTarget],
        points: [MaterialPoint], contactRanges: [Range<Int>], tangentialReferences: [TangentialReference?],
        dependencies initialDependencies: SearchDependencies, current initialState: State, maximumIterations: Int,
        surfaceRuntime initialSurfaceRuntime: PianoHandSurfaceConstraints.Runtime?,
        surfaceSnapshot initialSurfaceSnapshot: PianoHandSurfaceConstraints.Snapshot?,
        jointTravel: [JointPairTravel]
    ) throws -> Result {
        var values = initial, current = initialState
        var dependencies = initialDependencies, surfaceRuntime = initialSurfaceRuntime
        var surfaceSnapshot = initialSurfaceSnapshot
        var steps: [StepTrace] = [], trials: [ConstraintTrialTrace] = []
        func finish(_ iterations: Int, _ termination: Termination) -> Result {
            var answer = result(values, current, iterations, termination, steps)
            answer.constraintTrials = trials
            answer.surfaceFeatures = surfaceRuntime?.learned
            return answer
        }
        let count = initial.count
        var blockCount = dependencies.parameters.count
        let clearanceOffset = (contactRanges.last?.upperBound ?? 0) + pointTargets.count
        var materialIndices = (0..<blockCount).map { block in
            (geometry?.points.indices ?? 0..<0).filter { dependencies.pointBlocks[clearanceOffset + $0] == block }
        }
        for iteration in 0..<maximumIterations {
            try Task.checkCancellation()
            if let snapshot = surfaceSnapshot {
                try surfaceRuntime?.refresh(reference: snapshot, corePositions: current.positions, offset: clearanceOffset)
                dependencies = try SearchDependencies(kinematics: kinematics, points: points, contactRanges: contactRanges,
                    surfaceSupports: surfaceSupports(surfaceRuntime, offset: clearanceOffset),
                    additionalCouplings: surfaceCouplings(surfaceRuntime, offset: clearanceOffset))
                blockCount = dependencies.parameters.count
                materialIndices = (0..<blockCount).map { block in
                    (geometry?.points.indices ?? 0..<0).filter { dependencies.pointBlocks[clearanceOffset + $0] == block }
                }
                current = try evaluate(kinematics, values: values, initial: initial, points: points,
                    contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                    clearanceGeometry: geometry, targets: pointTargets, modelToContact: modelToContact,
                    dependencies: dependencies, surfaceRuntime: surfaceRuntime)
                current.surfaceReview = snapshot.trace
            }
            let lower = values.indices.map {
                max(-maximumAngularStepRadians, kinematics.rotations[$0].range.lowerBound - values[$0])
            }
            let upper = values.indices.map {
                min(maximumAngularStepRadians, kinematics.rotations[$0].range.upperBound - values[$0])
            }
            var materialJacobians: [[SIMD3<Double>]] = []
            if let geometry {
                let evaluation = try kinematics.evaluate(values: values, points: geometry.points)
                materialJacobians = try evaluation.pointJacobians.map { derivatives in
                    try derivatives.map {
                        let mapped = modelToContact * SIMD4($0, 0)
                        let result = SIMD3(mapped.x, mapped.y, mapped.z)
                        guard finite(result) else { throw Failure.nonfiniteEvaluation }
                        return result
                    }
                }
            }
            var direction = Array(repeating: 0.0, count: count)
            var constraintTraces: [ConstraintStepTrace] = []
            var progress = Array(repeating: 0.0, count: blockCount)
            var failure: PianoContactQP.Failure?
            var blockFailures = Array<String?>(repeating: nil, count: blockCount)
            for block in 0..<blockCount {
                let parameters = dependencies.parameters[block]
                let answer = try physicalDirection(parameters: parameters,
                    rows: current.physicalRows.filter { dependencies.block($0.row.dependency) == block },
                    preferences: current.preferences.filter { dependencies.block($0.dependency) == block },
                    lower: lower, upper: upper, materialIndices: materialIndices[block],
                    materialJacobians: materialJacobians)
                switch answer {
                case .failure(let reason):
                    failure = reason
                    blockFailures[block] = String(describing: reason)
                case .success(let candidate):
                    for (local, parameter) in parameters.enumerated() { direction[parameter] = candidate.step[local] }
                    progress[block] = candidate.trace.physicalProgress
                    constraintTraces.append(candidate.trace)
                }
            }
            guard direction.contains(where: { $0 != 0 }) else {
                return finish(iteration, failure.map(constraintTermination) ?? .noEffectiveStep)
            }
            var oldRows = Dictionary(uniqueKeysWithValues: current.physicalRows.map { ($0.id, $0.row.value) })
            func merit(_ state: State, _ block: Int) -> Double {
                state.physicalRows.reduce(0) { sum, physical in
                    guard dependencies.block(physical.row.dependency) == block else { return sum }
                    let violation = max(0, physical.row.value)
                    return sum + 0.5 * violation * violation
                }
            }
            func preference(_ state: State, _ block: Int) -> Double {
                state.preferences.reduce(0) { sum, row in
                    dependencies.block(row.dependency) == block ? sum + 0.5 * row.value * row.value : sum
                }
            }
            var before = (0..<blockCount).map { merit(current, $0) }
            func initialFraction(_ parameters: [Int]) -> Double {
                guard parameters.contains(where: { direction[$0] != 0 }) else { return 0 }
                var fraction = 2.0
                for parameter in parameters {
                    let delta = direction[parameter]
                    if delta > 0, fraction * delta > upper[parameter] {
                        fraction = min(fraction, upper[parameter] / delta)
                    } else if delta < 0, fraction * delta < lower[parameter] {
                        fraction = min(fraction, lower[parameter] / delta)
                    }
                }
                for _ in 0..<8 where fraction > 0 && parameters.contains(where: {
                    fraction * direction[$0] < lower[$0] || fraction * direction[$0] > upper[$0]
                }) { fraction = fraction.nextDown }
                return parameters.contains(where: {
                    fraction * direction[$0] < lower[$0] || fraction * direction[$0] > upper[$0]
                }) ? 0 : fraction
            }
            var fractions = dependencies.parameters.map(initialFraction)
            var retained = fractions.map { $0 == 0 }, reductions = Array(repeating: 0, count: blockCount)
            var correctionUsed = Array(repeating: false, count: blockCount)
            var activeCorrections = Array<PhysicalCorrection?>(repeating: nil, count: blockCount)
            var correctionOffsets = Array(repeating: 0.0, count: count)
            var correctedPathSteps = Array(repeating: 0.0, count: count)
            var correctedPathFractions = Array(repeating: 1.0, count: blockCount)
            var correctedPathSources = Array<Int?>(repeating: nil, count: blockCount)
            var blockMaterialRejections = Array(repeating: 0, count: blockCount)
            var blockCMCRejections = Array(repeating: 0, count: blockCount)
            var blockCMCDrivers = Array(repeating: Set<Int>(), count: blockCount)
            var blockMaximumRejected = Array<(index: Int, distance: Double)?>(repeating: nil, count: blockCount)
            var materialRejections = 0, cmcRejections = 0
            var rejectedDrivers = Set<Int>()
            var maximumRejected: (index: Int, distance: Double)?
            var next: (values: [Double], state: State)?
            var nextSurfaceSnapshot: PianoHandSurfaceConstraints.Snapshot?
            func reduce(_ block: Int, materialDistance: Double? = nil) {
                guard fractions[block] > 0 else { return }
                let previousFraction = fractions[block]
                fractions[block] = reducedFraction(previousFraction, materialDistance: materialDistance)
                reductions[block] += 1
                retained[block] = false
                if correctedPathSources[block] != nil {
                    correctedPathFractions[block] *= fractions[block] / previousFraction
                } else {
                    activeCorrections[block] = nil
                    for parameter in dependencies.parameters[block] { correctionOffsets[parameter] = 0 }
                }
            }
            for backtrack in 0..<16 {
                try Task.checkCancellation()
                if backtrack == 15, retained.indices.contains(where: { retained[$0] && fractions[$0] > 0 }) {
                    for block in fractions.indices where !retained[block] {
                        if fractions[block] > 0 { reductions[block] += 1 }
                        fractions[block] = 0
                        activeCorrections[block] = nil
                        correctedPathSources[block] = nil
                        correctedPathFractions[block] = 1
                        for parameter in dependencies.parameters[block] { correctionOffsets[parameter] = 0 }
                        retained[block] = true
                    }
                }
                var trialValues = values.indices.map { parameter in
                    guard let block = dependencies.parameterBlocks[parameter] else { return values[parameter] }
                    let domain = kinematics.rotations[parameter].range
                    let composed: Double
                    if correctedPathSources[block] != nil {
                        composed = values[parameter] + correctedPathFractions[block] * correctedPathSteps[parameter]
                    } else {
                        composed = values[parameter] + fractions[block] * direction[parameter] + correctionOffsets[parameter]
                    }
                    var proposed = min(domain.upperBound, max(domain.lowerBound, composed))
                    if activeCorrections[block] != nil {
                        if proposed - values[parameter] > maximumAngularStepRadians { proposed = proposed.nextDown }
                        if proposed - values[parameter] < -maximumAngularStepRadians { proposed = proposed.nextUp }
                    }
                    return proposed
                }
                for travel in jointTravel {
                    let a = travel.axes.x, b = travel.axes.y
                    let from = SIMD2(initial[a], initial[b])
                    let next = travel.admissible(SIMD2(trialValues[a], trialValues[b]), from: from)
                    trialValues[a] = next.x
                    trialValues[b] = next.y
                }
                if trialValues == values { break }
                let proposedValues = trialValues
                let appliedCorrections = activeCorrections.compactMap { $0?.trace }
                let appliedCorrectionPaths = (0..<blockCount).compactMap { block -> ConstraintCorrectionPathTrace? in
                    guard let source = correctedPathSources[block] else { return nil }
                    return .init(parameterIndices: dependencies.parameters[block], sourceTrial: source,
                        totalStep: dependencies.parameters[block].map { correctedPathSteps[$0] },
                        fraction: correctedPathFractions[block])
                }
                var trialRejectedDrivers = Set<Int>()
                var blockAcceptance: [BlockAcceptanceTrace] = []
                do {
                    var domainRejected = Set<Int>()
                    for violation in try kinematics.cmcDomainViolations(values: trialValues) {
                        guard let block = dependencies.cmcDriverBlocks[violation.driver] else {
                            throw PianoCMCCorrectiveField.Failure.outOfDomain(violation.canonicalRotationVector)
                        }
                        domainRejected.insert(block)
                        rejectedDrivers.insert(violation.driver)
                        trialRejectedDrivers.insert(violation.driver)
                        blockCMCDrivers[block].insert(violation.driver)
                    }
                    if !domainRejected.isEmpty {
                        cmcRejections += 1
                        for block in domainRejected {
                            blockCMCRejections[block] += 1
                            retained[block] = false
                            for parameter in dependencies.parameters[block] { trialValues[parameter] = values[parameter] }
                        }
                        if trialValues == values {
                            trials.append(.init(iteration: iteration + 1, trial: backtrack + 1,
                                proposedValues: proposedValues, evaluatedValues: nil, fractions: fractions,
                                rejectedCMCDrivers: trialRejectedDrivers.sorted(), rejectedMaterialIndices: [],
                                rejectedMaterialDistances: [], physicalMerits: nil, retainedBlocks: retained,
                                accepted: false, rejection: "CMC domain"))
                            trials[trials.count - 1].corrections = appliedCorrections
                            trials[trials.count - 1].correctionPaths = appliedCorrectionPaths
                            for block in domainRejected { reduce(block) }
                            continue
                        }
                    }
                    var trial = try evaluate(kinematics, values: trialValues, initial: initial, points: points,
                        contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                        clearanceGeometry: geometry, targets: pointTargets, modelToContact: modelToContact,
                        previousPositions: geometry == nil ? nil : current.positions, dependencies: dependencies,
                        surfaceRuntime: surfaceRuntime)
                    let rejected = Set(trial.materialStepFailures.map(\.block)).union(domainRejected)
                    var materialDistances = Dictionary(uniqueKeysWithValues: trial.materialStepFailures.map { ($0.block, $0.distance) })
                    func retainCorrectionPath(_ block: Int) {
                        guard activeCorrections[block] != nil, correctedPathSources[block] == nil,
                              !domainRejected.contains(block),
                              dependencies.parameters[block].allSatisfy({
                                  let delta = trialValues[$0] - values[$0]
                                  return delta.isFinite && delta >= lower[$0] && delta <= upper[$0]
                              }) else { return }
                        // Both Core and actual Float material rejection retain this same composed endpoint.
                        // The next shared trial rechecks its total step from the original material reference.
                        correctedPathSources[block] = backtrack + 1
                        correctedPathFractions[block] = 1
                        for parameter in dependencies.parameters[block] {
                            correctedPathSteps[parameter] = trialValues[parameter] - values[parameter]
                        }
                    }
                    if !trial.materialStepFailures.isEmpty { materialRejections += 1 }
                    for veto in trial.materialStepFailures {
                        blockMaterialRejections[veto.block] += 1
                        if veto.distance > (blockMaximumRejected[veto.block]?.distance ?? 0) {
                            blockMaximumRejected[veto.block] = (veto.index, veto.distance)
                        }
                        if veto.distance > (maximumRejected?.distance ?? 0) {
                            maximumRejected = (veto.index, veto.distance)
                        }
                        retainCorrectionPath(veto.block)
                    }
                    for block in 0..<blockCount {
                        if rejected.contains(block) { retained[block] = false; continue }
                        if dependencies.parameters[block].allSatisfy({ trialValues[$0] == values[$0] }) {
                            fractions[block] = 0; retained[block] = true; continue
                        }
                        let createsViolation = trial.physicalRows.contains {
                            $0.isSafetyConstraint && dependencies.block($0.row.dependency) == block && $0.row.value > 0
                                && (oldRows[$0.id] ?? 0) <= 0
                        }
                        let after = merit(trial, block)
                        if before[block] > 0 {
                            retained[block] = !createsViolation && after < before[block]
                                && after <= before[block] * (1 - 1e-4 * fractions[block] * progress[block])
                        } else {
                            retained[block] = after == 0 && !createsViolation
                                && preference(trial, block) < preference(current, block)
                        }
                        let violations: [SafetyViolationTrace] = createsViolation
                            ? trial.physicalRows.compactMap { physical in
                                guard physical.isSafetyConstraint,
                                      dependencies.block(physical.row.dependency) == block,
                                      physical.row.value > 0, (oldRows[physical.id] ?? 0) <= 0 else { return nil }
                                let id: SafetyRowID
                                switch physical.id {
                                case .clearance(let point, let surface):
                                    id = .clearance(assembledPointIndex: point,
                                        materialPointIndex: point - clearanceOffset, surfaceIndex: surface)
                                case .surface(let row):
                                    id = .surface(row)
                                case .contact, .target:
                                    return nil
                                }
                                return .init(id: id, previousNormalizedResidual: oldRows[physical.id],
                                    trialNormalizedResidual: physical.row.value)
                            } : []
                        let armijoUpperBound: Double? = before[block] > 0
                            ? before[block] * (1 - 1e-4 * fractions[block] * progress[block]) : nil
                        blockAcceptance.append(.init(parameterIndices: dependencies.parameters[block],
                            physicalMeritBefore: before[block], physicalMeritAfter: after,
                            physicalProgress: progress[block], evaluatedFraction: fractions[block],
                            armijoUpperBound: armijoUpperBound, physicalMeritDecreased: after < before[block],
                            armijoSatisfied: armijoUpperBound.map { after <= $0 },
                            createsSafetyViolation: createsViolation, newSafetyViolations: violations,
                            retained: retained[block]))
                    }
                    var accepted = trial.thresholdsMet
                        || (trial.materialStepFailures.isEmpty && retained.allSatisfy({ $0 }))
                    var trialSurfaceSnapshot: PianoHandSurfaceConstraints.Snapshot?
                    if accepted, let runtime = surfaceRuntime {
                        let snapshot = try runtime.geometry.review(values: trialValues, previous: surfaceSnapshot)
                        trialSurfaceSnapshot = snapshot
                        trial.surfaceReview = snapshot.trace
                        accepted = snapshot.trace.clear
                        if !accepted {
                            if trial.materialStepFailures.isEmpty && !snapshot.trace.materialStepViolations.isEmpty {
                                materialRejections += 1
                            }
                            for failure in snapshot.trace.materialStepViolations {
                                let index = runtime.geometry.pointIndices[failure.vertex]
                                if failure.distanceMeters > (maximumRejected?.distance ?? 0) {
                                    maximumRejected = (index, failure.distanceMeters)
                                }
                                guard let block = dependencies.pointBlocks[clearanceOffset + index] else { continue }
                                if materialDistances[block] == nil { blockMaterialRejections[block] += 1 }
                                if failure.distanceMeters > (blockMaximumRejected[block]?.distance ?? 0) {
                                    blockMaximumRejected[block] = (index, failure.distanceMeters)
                                }
                                materialDistances[block] = max(materialDistances[block] ?? 0, failure.distanceMeters)
                                retainCorrectionPath(block)
                            }
                            let badVertices = runtime.affectedVertices(snapshot.trace)
                            let badBlocks = Set(badVertices.compactMap {
                                dependencies.pointBlocks[clearanceOffset + runtime.geometry.pointIndices[$0]]
                            })
                            for block in badBlocks { retained[block] = false }
                            // The failing actual endpoint consumes this existing trial slot.
                            // Newly discovered supports are evaluated at both actual q values before a new direction.
                            let changed = surfaceRuntime!.learn(snapshot.trace)
                            if !changed.isEmpty, let reference = surfaceSnapshot {
                                let oldDefinitions = Set(runtime.definitions.map(\.id))
                                try surfaceRuntime?.refresh(reference: reference, corePositions: current.positions, offset: clearanceOffset)
                                let added = surfaceRuntime!.definitions.map(\.id).filter { !oldDefinitions.contains($0) }
                                let oldDependencies = dependencies
                                let oldFractions = fractions, oldRetained = retained
                                let oldProgress = progress, oldFailures = blockFailures
                                let oldCorrectionUsed = correctionUsed, oldCorrections = activeCorrections
                                let oldPathSteps = correctedPathSteps, oldPathFractions = correctedPathFractions
                                let oldPathSources = correctedPathSources
                                let oldReductions = reductions, oldMaterialRejections = blockMaterialRejections
                                let oldCMCRejections = blockCMCRejections, oldCMCDrivers = blockCMCDrivers
                                let oldMaximumRejected = blockMaximumRejected
                                let changedParameters = try Set(changed.flatMap {
                                    try kinematics.parameterDependencies(of: points[clearanceOffset + runtime.geometry.pointIndices[$0]])
                                })
                                dependencies = try SearchDependencies(kinematics: kinematics, points: points, contactRanges: contactRanges,
                                    surfaceSupports: surfaceSupports(surfaceRuntime, offset: clearanceOffset),
                                    additionalCouplings: surfaceCouplings(surfaceRuntime, offset: clearanceOffset))
                                blockCount = dependencies.parameters.count
                                materialIndices = (0..<blockCount).map { block in
                                    (geometry?.points.indices ?? 0..<0).filter { dependencies.pointBlocks[clearanceOffset + $0] == block }
                                }
                                current = try evaluate(kinematics, values: values, initial: initial, points: points,
                                    contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                                    clearanceGeometry: geometry, targets: pointTargets, modelToContact: modelToContact,
                                    dependencies: dependencies, surfaceRuntime: surfaceRuntime)
                                current.surfaceReview = reference.trace
                                let observed = try evaluate(kinematics, values: trialValues, initial: initial, points: points,
                                    contacts: contacts, contactRanges: contactRanges, tangentialReferences: tangentialReferences,
                                    clearanceGeometry: geometry, targets: pointTargets, modelToContact: modelToContact,
                                    previousPositions: geometry == nil ? nil : current.positions, dependencies: dependencies,
                                    surfaceRuntime: surfaceRuntime)
                                oldRows = Dictionary(uniqueKeysWithValues: current.physicalRows.map { ($0.id, $0.row.value) })
                                before = (0..<blockCount).map { merit(current, $0) }
                                fractions = Array(repeating: 0, count: blockCount); retained = Array(repeating: false, count: blockCount)
                                progress = Array(repeating: 0, count: blockCount); blockFailures = Array(repeating: nil, count: blockCount)
                                correctionUsed = Array(repeating: false, count: blockCount); activeCorrections = Array(repeating: nil, count: blockCount)
                                // A saved path was verified against its previous rows and block dependencies.
                                // Only an unchanged independent block may retain it after learning new supports.
                                correctedPathSteps = Array(repeating: 0, count: count)
                                correctedPathFractions = Array(repeating: 1, count: blockCount)
                                correctedPathSources = Array(repeating: nil, count: blockCount)
                                reductions = Array(repeating: 0, count: blockCount); blockMaterialRejections = Array(repeating: 0, count: blockCount)
                                blockCMCRejections = Array(repeating: 0, count: blockCount); blockCMCDrivers = Array(repeating: [], count: blockCount)
                                blockMaximumRejected = Array(repeating: nil, count: blockCount)
                                var replanned: [ConstraintStepTrace] = []
                                for block in 0..<blockCount {
                                    let parameters = dependencies.parameters[block]
                                    let previous = oldDependencies.parameters.firstIndex(of: parameters)
                                    let unaffected = previous != nil && Set(parameters).isDisjoint(with: changedParameters)
                                    if let previous, unaffected {
                                        fractions[block] = oldFractions[previous]; retained[block] = oldRetained[previous]
                                        progress[block] = oldProgress[previous]; blockFailures[block] = oldFailures[previous]
                                        correctionUsed[block] = oldCorrectionUsed[previous]; activeCorrections[block] = oldCorrections[previous]
                                        correctedPathFractions[block] = oldPathFractions[previous]
                                        correctedPathSources[block] = oldPathSources[previous]
                                        for parameter in parameters { correctedPathSteps[parameter] = oldPathSteps[parameter] }
                                        reductions[block] = oldReductions[previous]; blockMaterialRejections[block] = oldMaterialRejections[previous]
                                        blockCMCRejections[block] = oldCMCRejections[previous]; blockCMCDrivers[block] = oldCMCDrivers[previous]
                                        blockMaximumRejected[block] = oldMaximumRejected[previous]
                                        continue
                                    }
                                    let overlaps = oldDependencies.parameters.indices.filter { !Set(oldDependencies.parameters[$0]).isDisjoint(with: Set(parameters)) }
                                    // Newly coupled supports do not restore a consumed correction allowance.
                                    correctionUsed[block] = overlaps.contains { oldCorrectionUsed[$0] }
                                    reductions[block] = overlaps.reduce(0) { $0 + oldReductions[$1] }
                                    blockMaterialRejections[block] = overlaps.reduce(0) { $0 + oldMaterialRejections[$1] }
                                    blockCMCRejections[block] = overlaps.reduce(0) { $0 + oldCMCRejections[$1] }
                                    blockCMCDrivers[block] = Set(overlaps.flatMap { oldCMCDrivers[$0] })
                                    blockMaximumRejected[block] = overlaps.compactMap { oldMaximumRejected[$0] }.max { $0.distance < $1.distance }
                                    for parameter in parameters { direction[parameter] = 0; correctionOffsets[parameter] = 0 }
                                    if backtrack < 15 {
                                        let answer = try physicalDirection(parameters: parameters,
                                            rows: current.physicalRows.filter { dependencies.block($0.row.dependency) == block },
                                            preferences: current.preferences.filter { dependencies.block($0.dependency) == block },
                                            lower: lower, upper: upper, materialIndices: materialIndices[block],
                                            materialJacobians: materialJacobians)
                                        switch answer {
                                        case .failure(let reason): blockFailures[block] = String(describing: reason)
                                        case .success(let candidate):
                                            for (i, parameter) in parameters.enumerated() { direction[parameter] = candidate.step[i] }
                                            progress[block] = candidate.trace.physicalProgress
                                            replanned.append(candidate.trace);constraintTraces.append(candidate.trace)
                                        }
                                    }
                                    fractions[block] = initialFraction(parameters)
                                    retained[block] = fractions[block] == 0
                                }
                                trials.append(.init(iteration: iteration + 1, trial: backtrack + 1,
                                    proposedValues: proposedValues, evaluatedValues: trialValues, fractions: oldFractions,
                                    rejectedCMCDrivers: trialRejectedDrivers.sorted(),
                                    rejectedMaterialIndices: trial.materialStepFailures.map(\.index),
                                    rejectedMaterialDistances: trial.materialStepFailures.map(\.distance),
                                    physicalMerits: nil, retainedBlocks: oldRetained, accepted: false,
                                    rejection: "complete original surface; constraints learned in this shared trial budget"))
                                trials[trials.count - 1].blockAcceptance = blockAcceptance
                                trials[trials.count - 1].corrections = appliedCorrections
                                trials[trials.count - 1].correctionPaths = appliedCorrectionPaths
                                trials[trials.count - 1].surfaceReview = snapshot.trace
                                trials[trials.count - 1].surfaceAddedRows = added
                                trials[trials.count - 1].surfaceBlocksBefore = oldDependencies.parameters
                                trials[trials.count - 1].surfaceBlocksAfter = dependencies.parameters
                                trials[trials.count - 1].surfaceDirections = replanned
                                // Recomputed trial rows carry both current and trial material evaluations, never a fabricated zero.
                                trials[trials.count - 1].surfaceRelinearizedMerits = (0..<blockCount).map { merit(observed, $0) }
                                continue
                            }
                        }
                    }
                    var proposedCorrections = Array<PhysicalCorrection?>(repeating: nil, count: blockCount)
                    var correctionFailures = Array<String?>(repeating: nil, count: blockCount)
                    // One correction QP per structural block/iteration; its full FK consumes the next
                    // existing trial slot. The final slot remains available to preserve independent blocks.
                    if !accepted, backtrack < 14 {
                        for block in 0..<blockCount where !retained[block] && !rejected.contains(block) && !correctionUsed[block] {
                            let after = merit(trial, block)
                            let createsViolation = trial.physicalRows.contains {
                                $0.isSafetyConstraint && dependencies.block($0.row.dependency) == block && $0.row.value > 0 && (oldRows[$0.id] ?? 0) <= 0
                            }
                            guard before[block] > 0, createsViolation, after < before[block],
                                  after <= before[block] * (1 - 1e-4 * fractions[block] * progress[block]) else { continue }
                            correctionUsed[block] = true
                            switch try secondOrderCorrection(parameters: dependencies.parameters[block],
                                rows: trial.physicalRows.filter { dependencies.block($0.row.dependency) == block },
                                originalRows: oldRows, originalValues: values, trialValues: trialValues,
                                lower: lower, upper: upper, sourceTrial: backtrack + 1) {
                            case .failure(let failure): correctionFailures[block] = String(describing: failure)
                            case .success(let correction): proposedCorrections[block] = correction
                            }
                        }
                    }
                    trials.append(.init(iteration: iteration + 1, trial: backtrack + 1,
                        proposedValues: proposedValues, evaluatedValues: trialValues, fractions: fractions,
                        rejectedCMCDrivers: trialRejectedDrivers.sorted(),
                        rejectedMaterialIndices: trial.materialStepFailures.map(\.index),
                        rejectedMaterialDistances: trial.materialStepFailures.map(\.distance),
                        physicalMerits: (0..<blockCount).map { merit(trial, $0) },
                        retainedBlocks: retained, accepted: accepted,
                        rejection: accepted ? nil : "material, new physical violation, or insufficient physical progress"))
                    trials[trials.count - 1].blockAcceptance = blockAcceptance
                    trials[trials.count - 1].corrections = appliedCorrections
                    trials[trials.count - 1].correctionPaths = appliedCorrectionPaths
                    trials[trials.count - 1].correctionProposals = proposedCorrections.compactMap { $0?.trace }
                    trials[trials.count - 1].correctionFailures = correctionFailures
                    trials[trials.count - 1].surfaceReview = trialSurfaceSnapshot?.trace
                    trials[trials.count - 1].surfaceBlocksBefore = dependencies.parameters
                    if accepted {
                        for block in domainRejected {
                            if fractions[block] > 0 { reductions[block] += 1 }
                            fractions[block] = 0
                        }
                        next = (trialValues, trial)
                        nextSurfaceSnapshot = trialSurfaceSnapshot
                        let blockTraces = (0..<blockCount).map { block in
                            BlockStepTrace(parameterIndices: dependencies.parameters[block], damping: 0.001,
                                acceptedFraction: fractions[block], backtrackingReductions: reductions[block],
                                materialStepRejections: blockMaterialRejections[block],
                                cmcDomainRejections: blockCMCRejections[block],
                                rejectedCMCDriverIndices: blockCMCDrivers[block].sorted(),
                                maximumRejectedMaterialPointIndex: blockMaximumRejected[block]?.index,
                                maximumRejectedMaterialStepMeters: blockMaximumRejected[block]?.distance)
                        }
                        steps.append(.init(iteration: iteration + 1, quadraticStep: direction,
                            quadraticIterations: constraintTraces.reduce(0) { $0 + $1.phaseOneIterations + $1.preferenceIterations },
                            maximumNormalizedKKTResidual: constraintTraces.map(\.maximumNormalizedKKTResidual).max() ?? 0,
                            values: trialValues, blocks: blockTraces, sharedBacktrackingTrials: backtrack + 1,
                            materialStepRejections: materialRejections, cmcDomainRejections: cmcRejections,
                            rejectedCMCDriverIndices: rejectedDrivers.sorted(),
                            maximumRejectedMaterialPointIndex: maximumRejected?.index,
                            maximumRejectedMaterialStepMeters: maximumRejected?.distance,
                            objectiveBefore: current.objective, objectiveAfter: trial.objective,
                            constraintSteps: constraintTraces, constraintFailures: blockFailures,
                            constraintCorrections: appliedCorrections.filter { trace in
                                trace.parameterIndices.contains { trialValues[$0] != values[$0] }
                            },
                            correctionPaths: appliedCorrectionPaths.filter { trace in
                                trace.parameterIndices.contains { trialValues[$0] != values[$0] }
                            }))
                        steps[steps.count - 1].surfaceReview = trial.surfaceReview
                        break
                    }
                    for block in 0..<blockCount where !retained[block] {
                        if let correction = proposedCorrections[block] {
                            activeCorrections[block] = correction
                            for (local, parameter) in dependencies.parameters[block].enumerated() {
                                correctionOffsets[parameter] = correction.step[local]
                            }
                        } else { reduce(block, materialDistance: materialDistances[block]) }
                    }
                } catch {
                    guard invalidTrial(error) else { throw error }
                    trials.append(.init(iteration: iteration + 1, trial: backtrack + 1,
                        proposedValues: proposedValues, evaluatedValues: trialValues, fractions: fractions,
                        rejectedCMCDrivers: trialRejectedDrivers.sorted(), rejectedMaterialIndices: [],
                        rejectedMaterialDistances: [], physicalMerits: nil, retainedBlocks: retained,
                        accepted: false, rejection: String(describing: error)))
                    trials[trials.count - 1].blockAcceptance = blockAcceptance
                    trials[trials.count - 1].corrections = appliedCorrections
                    trials[trials.count - 1].correctionPaths = appliedCorrectionPaths
                    for block in 0..<blockCount { reduce(block) }
                }
            }
            guard let next else { return finish(iteration, .noEffectiveStep) }
            values = next.values
            current = next.state
            surfaceSnapshot = nextSurfaceSnapshot
            if current.thresholdsMet { return finish(iteration + 1, .residualThresholdsReached) }
        }
        return finish(maximumIterations, .iterationLimit)
    }

    private enum RowDependency {
        case point(Int), contact(Int), parameter(Int), surface(Int)
    }

    private struct TangentialReference {
        let point: SIMD3<Double>
        let normal: SIMD3<Double>
        let scaleMeters: Double
    }

    private struct Row {
        let value: Double
        let gradient: [Double]
        let dependency: RowDependency
    }

    private enum PhysicalRowID: Hashable {
        case contact(Int, Int)
        case clearance(Int, Int)
        case target(Int)
        case surface(PianoHandSurfaceConstraints.RowID)
    }

    private struct PhysicalRow {
        let id: PhysicalRowID
        let row: Row
        /// Numerical iterates are not musical frames. Every final contact/target threshold
        /// remains mandatory; clearance and learned surfaces are per-iterate safety constraints.
        var isSafetyConstraint: Bool {
            switch id {
            case .contact, .target: return false
            case .clearance, .surface: return true
            }
        }
    }

    /// Structural support is pose-independent; zero Jacobians and inactive penalties never remove an edge.
    private struct SearchDependencies {
        let parameters: [[Int]]
        let parameterBlocks: [Int?]
        let pointBlocks: [Int?]
        let contactBlocks: [Int?]
        let cmcDriverBlocks: [Int?]
        let surfaceBlocks: [Int?]

        init(kinematics: PianoHandKinematics, points: [MaterialPoint], contactRanges: [Range<Int>],
             surfaceSupports: [[Int]] = [], additionalCouplings: [[Int]] = []) throws {
            let rotations = kinematics.rotations
            var roots = Array(rotations.indices)
            func root(_ index: Int) -> Int {
                var current = index
                while roots[current] != current { current = roots[current] }
                var previous = index
                while roots[previous] != previous {
                    let next = roots[previous]
                    roots[previous] = current
                    previous = next
                }
                return current
            }
            func join(_ first: Int, _ second: Int) {
                let a = root(first), b = root(second)
                roots[max(a, b)] = min(a, b)
            }
            var driverRepresentatives: [Int?] = []
            for driver in kinematics.cmcDrivers {
                try Task.checkCancellation()
                let parameters = rotations.indices.filter {
                    rotations[$0].joint == driver.joint && rotations[$0].range.lowerBound < rotations[$0].range.upperBound
                }
                if let first = parameters.first {
                    // The supported field domain constrains the ordered local rotation, even without a skin influence.
                    for parameter in parameters.dropFirst() { join(first, parameter) }
                }
                driverRepresentatives.append(parameters.first)
            }
            var pointRepresentatives: [Int?] = []
            for (index, point) in points.enumerated() {
                if index % 1024 == 0 { try Task.checkCancellation() }
                var representative: Int?
                for parameter in try kinematics.parameterDependencies(of: point) {
                    if let representative { join(representative, parameter) }
                    else { representative = parameter }
                }
                pointRepresentatives.append(representative)
            }
            var contactRepresentatives: [Int?] = []
            for vertices in contactRanges {
                var representative: Int?
                // Any region facet may become closest. Inactive facets and the soft anchor retain structural support.
                for vertex in vertices {
                    if let parameter = pointRepresentatives[vertex] {
                        if let representative { join(representative, parameter) }
                        else { representative = parameter }
                    }
                }
                contactRepresentatives.append(representative)
            }
            var surfaceRepresentatives: [Int?] = []
            for (index, vertices) in (surfaceSupports + additionalCouplings).enumerated() {
                var representative: Int?
                for vertex in vertices {
                    guard points.indices.contains(vertex) else { throw Failure.invalidClearanceGeometry }
                    if let parameter = pointRepresentatives[vertex] {
                        if let representative { join(representative, parameter) } else { representative = parameter }
                    }
                }
                if index < surfaceSupports.count { surfaceRepresentatives.append(representative) }
            }
            var blocks: [[Int]] = [], rootBlocks: [Int: Int] = [:]
            var parameterBlocks = Array<Int?>(repeating: nil, count: rotations.count)
            for (index, rotation) in rotations.enumerated() where rotation.range.lowerBound < rotation.range.upperBound {
                let ancestor = root(index)
                let block: Int
                if let existing = rootBlocks[ancestor] { block = existing }
                else {
                    block = blocks.count
                    rootBlocks[ancestor] = block
                    blocks.append([])
                }
                blocks[block].append(index)
                parameterBlocks[index] = block
            }
            parameters = blocks
            self.parameterBlocks = parameterBlocks
            pointBlocks = pointRepresentatives.map { $0.flatMap { rootBlocks[root($0)] } }
            contactBlocks = contactRepresentatives.map { $0.flatMap { rootBlocks[root($0)] } }
            cmcDriverBlocks = driverRepresentatives.map { $0.flatMap { rootBlocks[root($0)] } }
            surfaceBlocks = surfaceRepresentatives.map { $0.flatMap { rootBlocks[root($0)] } }
        }

        func block(_ dependency: RowDependency) -> Int? {
            switch dependency {
            case .point(let index): pointBlocks[index]
            case .contact(let index): contactBlocks[index]
            case .parameter(let index): parameterBlocks[index]
            case .surface(let index): surfaceBlocks[index]
            }
        }
    }

    private struct State {
        let positions: [SIMD3<Double>]
        let rows: [Row]
        let preferences: [Row]
        let physicalRows: [PhysicalRow]
        let contactDistance: Double
        let contactProjectionsInside: Bool
        let targetDistance: Double
        let normalViolation: Double
        let minimumMargin: Double?
        let clearanceDeficit: Double
        let objective: Double
        /// Such a trial contains only the other independent blocks' rows and cannot be accepted.
        let materialStepFailures: [MaterialStepFailure]
        var maximumSurfaceRowViolation = 0.0
        var surfaceReview: PianoHandSurfaceConstraints.Trace? = nil

        var thresholdsMet: Bool {
            materialStepFailures.isEmpty && contactProjectionsInside && contactDistance <= contactDistanceScaleMeters
                && targetDistance <= contactDistanceScaleMeters
                && normalViolation == 0 && clearanceDeficit == 0 && maximumSurfaceRowViolation == 0
                && surfaceReview?.clear != false
        }

        func blockObjectives(_ dependencies: SearchDependencies) -> [Double] {
            var objectives = Array(repeating: 0.0, count: dependencies.parameters.count)
            for row in rows {
                if let block = dependencies.block(row.dependency) {
                    objectives[block] += 0.5 * row.value * row.value
                }
            }
            return objectives
        }
    }

    private struct MaterialStepFailure {
        let block: Int
        let index: Int
        let distance: Double
    }

    private struct MaterialRow {
        let pointIndex: Int
        let surfaceIndex: Int
        let value: Double
        let gradient: SIMD3<Double>
    }

    private struct PreparedClearanceGeometry {
        let points: [MaterialPoint]
        let surfaces: [PianoContactGeometry.ClosedSurface]
        let memberships: [[Int]]
        let groups: [(surfaceIndex: Int, membership: Int)]
    }

    private static func validated(_ geometry: ClearanceGeometry) throws -> PreparedClearanceGeometry {
        guard !geometry.points.isEmpty, geometry.groups.isEmpty == geometry.surfaces.isEmpty else {
            throw Failure.invalidClearanceGeometry
        }
        var unique = Set<ClearanceGroup>()
        var memberships: [[Int]] = [], membershipIndexes: [[Int]: Int] = [:]
        var groups: [(surfaceIndex: Int, membership: Int)] = []
        for (index, group) in geometry.groups.enumerated() {
            guard geometry.surfaces.indices.contains(group.surfaceIndex), !group.pointIndices.isEmpty else {
                throw Failure.invalidClearanceGroup(index)
            }
            let membership: Int
            if let existing = membershipIndexes[group.pointIndices] {
                membership = existing
            } else {
                guard group.pointIndices.allSatisfy({ geometry.points.indices.contains($0) }) else {
                    throw Failure.invalidClearanceGroup(index)
                }
                let canonical = Set(group.pointIndices).sorted()
                if let existing = membershipIndexes[canonical] {
                    membership = existing
                } else {
                    membership = memberships.count
                    memberships.append(canonical)
                    membershipIndexes[canonical] = membership
                }
                membershipIndexes[group.pointIndices] = membership
            }
            let canonical = ClearanceGroup(pointIndices: memberships[membership], surfaceIndex: group.surfaceIndex)
            if unique.insert(canonical).inserted { groups.append((group.surfaceIndex, membership)) }
        }
        // Groups only accelerate queries. The same material/key constraint is counted once,
        // including when two different groups overlap. Keep memory bounded to one key's IDs.
        var retainedGroups = groups.map { Optional($0) }
        for surfaceIndex in geometry.surfaces.indices {
            var seen = Set<Int>()
            for (index, group) in groups.enumerated() where group.surfaceIndex == surfaceIndex {
                let members = memberships[group.membership]
                let retained = members.filter { seen.insert($0).inserted }
                guard retained.count != members.count else { continue }
                guard !retained.isEmpty else {
                    retainedGroups[index] = nil
                    continue
                }
                let membership: Int
                if let existing = membershipIndexes[retained] {
                    membership = existing
                } else {
                    membership = memberships.count
                    memberships.append(retained)
                    membershipIndexes[retained] = membership
                }
                retainedGroups[index] = (surfaceIndex, membership)
            }
        }
        return .init(points: geometry.points, surfaces: geometry.surfaces, memberships: memberships,
            groups: retainedGroups.compactMap { $0 })
    }

    private static func validate(_ matrix: simd_double4x4) throws {
        let linear = simd_double3x3(SIMD3(matrix[0].x, matrix[0].y, matrix[0].z),
                                  SIMD3(matrix[1].x, matrix[1].y, matrix[1].z),
                                  SIMD3(matrix[2].x, matrix[2].y, matrix[2].z))
        let determinant = simd_determinant(linear)
        guard finite(linear[0]), finite(linear[1]), finite(linear[2]),
              finite(SIMD3(matrix[3].x, matrix[3].y, matrix[3].z)),
              matrix[0].w == 0, matrix[1].w == 0, matrix[2].w == 0, matrix[3].w == 1,
              determinant.isFinite, determinant != 0 else { throw Failure.invalidModelToContact }
    }

    private static func validTriangles(vertexCount: Int, triangles: [SIMD3<Int>]) -> Bool {
        vertexCount >= 3 && !triangles.isEmpty && triangles.allSatisfy { triangle in
            (0..<3).allSatisfy { (0..<vertexCount).contains(triangle[$0]) }
                && triangle.x != triangle.y && triangle.y != triangle.z && triangle.z != triangle.x
        }
    }

    private static func sampleContact(vertices: ArraySlice<SIMD3<Double>>, triangles: [SIMD3<Int>],
                                      cap: KeyCap) throws -> ContactSample {
        guard vertices.allSatisfy(finite) else { throw Failure.nonfiniteEvaluation }
        let start = vertices.startIndex
        var chosen: (index: Int, contact: PianoContactGeometry.KeyCapTriangleContact)?
        for (index, ids) in triangles.enumerated() {
            if index % 128 == 0 { try Task.checkCancellation() }
            let triangle = PianoContactGeometry.Triangle(vertices[start + ids.x], vertices[start + ids.y], vertices[start + ids.z])
            let candidate = try cap.closestContact(to: triangle)
            if chosen == nil || candidate.distanceMeters < chosen!.contact.distanceMeters {
                chosen = (index, candidate)
            }
        }
        guard let chosen else { throw Failure.invalidContact(0) }
        let ids = triangles[chosen.index]
        let cross = simd_cross(vertices[start + ids.y] - vertices[start + ids.x],
                               vertices[start + ids.z] - vertices[start + ids.x])
        let length = simd_length(cross)
        guard length.isFinite, length > 0 else { throw PianoContactGeometry.GeometryError.degenerateTriangle }
        let projection = try cap.projectedMargin(at: chosen.contact.skinPoint)
        return .init(triangleIndex: chosen.index, capContact: chosen.contact, normal: cross / length,
                     projectionInside: projection.projectionInside)
    }

    private static func evaluate(
        _ kinematics: PianoHandKinematics, values: [Double], initial: [Double], points: [MaterialPoint],
        contacts: [Contact], contactRanges: [Range<Int>], tangentialReferences: [TangentialReference?],
        clearanceGeometry: PreparedClearanceGeometry?, targets: [PointTarget],
        modelToContact: simd_double4x4, previousPositions: [SIMD3<Double>]? = nil,
        dependencies: SearchDependencies? = nil,
        surfaceRuntime: PianoHandSurfaceConstraints.Runtime? = nil
    ) throws -> State {
        let targetOffset = contactRanges.last?.upperBound ?? 0
        let clearanceOffset = targetOffset + targets.count
        // ponytail: LBS先按原合同累计并取xyz，再施加唯一仿射输出；非单位累计w不能再次缩放平移。
        let positions = try kinematics.positions(values: values, points: points).map { point in
            let mapped = modelToContact * SIMD4(point, 1)
            let value = SIMD3(mapped.x, mapped.y, mapped.z)
            guard finite(value) else { throw Failure.nonfiniteEvaluation }
            return value
        }
        var materialStepFailures: [MaterialStepFailure] = []
        if let previousPositions {
            guard previousPositions.count == positions.count, let dependencies else {
                throw Failure.nonfiniteEvaluation
            }
            var largest = Array<MaterialStepFailure?>(repeating: nil, count: dependencies.parameters.count)
            for index in clearanceOffset..<positions.count {
                let distance = simd_distance(previousPositions[index], positions[index])
                guard distance.isFinite else { throw Failure.nonfiniteEvaluation }
                if distance > maximumMaterialStepMeters {
                    guard let block = dependencies.pointBlocks[index] else { throw Failure.nonfiniteEvaluation }
                    if distance > (largest[block]?.distance ?? 0) {
                        largest[block] = .init(block: block, index: index - clearanceOffset, distance: distance)
                    }
                }
            }
            materialStepFailures = largest.compactMap { $0 }
        }
        let rejectedBlocks = Set(materialStepFailures.map(\.block))
        func isEvaluated(_ dependency: RowDependency) -> Bool {
            guard let block = dependencies?.block(dependency) else { return true }
            return !rejectedBlocks.contains(block)
        }
        let count = values.count
        let usesPhysicalConstraints = !contacts.isEmpty || clearanceGeometry?.groups.isEmpty == false || surfaceRuntime != nil
        let queryMargin = minimumSearchClearanceMeters + (usesPhysicalConstraints ? maximumMaterialStepMeters : 0)
        var materialRows: [MaterialRow] = []
        var minimumMargin: Double?, clearanceDeficit = 0.0
        if let geometry = clearanceGeometry {
            let bounds = geometry.memberships.map { members in
                var minimum = positions[clearanceOffset + members[0]], maximum = minimum
                for member in members.dropFirst() {
                    minimum = simd_min(minimum, positions[clearanceOffset + member])
                    maximum = simd_max(maximum, positions[clearanceOffset + member])
                }
                return (minimum: minimum, maximum: maximum)
            }
            for group in geometry.groups {
                try Task.checkCancellation()
                let surface = geometry.surfaces[group.surfaceIndex], range = bounds[group.membership]
                let groupLowerBound = try outsideLowerBound(minimum: range.minimum, maximum: range.maximum, surface: surface)
                // The complete 2 mm material step bound proves that more distant groups
                // cannot become newly active during this trial. Nearby safe rows remain explicit.
                if groupLowerBound >= queryMargin {
                    minimumMargin = minimumMargin.map { min($0, groupLowerBound) } ?? groupLowerBound
                    continue
                }
                for member in geometry.memberships[group.membership] {
                    let index = clearanceOffset + member, point = positions[index]
                    guard isEvaluated(.point(index)) else { continue }
                    let pointLowerBound = try outsideLowerBound(minimum: point, maximum: point, surface: surface)
                    if pointLowerBound >= queryMargin {
                        minimumMargin = minimumMargin.map { min($0, pointLowerBound) } ?? pointLowerBound
                        continue
                    }
                    let distance = try surface.signedDistance(to: point)
                    let margin = distance.signedDistanceMeters
                    let gradient = distance.gradient
                    guard margin.isFinite, finite(gradient) else { throw Failure.nonfiniteEvaluation }
                    minimumMargin = minimumMargin.map { min($0, margin) } ?? margin
                    let deficit = max(0, minimumSearchClearanceMeters - margin)
                    clearanceDeficit = max(clearanceDeficit, deficit)
                    // ponytail: 单一最差点的导数会漏掉同时活动的材料约束，导致可行抬升也被回溯拒绝。
                    if usesPhysicalConstraints || deficit > 0 {
                        materialRows.append(.init(pointIndex: index, surfaceIndex: group.surfaceIndex,
                            value: (minimumSearchClearanceMeters - margin) / clearanceDeficitScaleMeters,
                            gradient: -gradient / clearanceDeficitScaleMeters))
                    }
                }
            }
        }
        // ponytail: 超步长块只屏蔽自身；同次FK仍供其它独立块判断，不能用提前抛出浪费它们的回溯机会。
        var selected = Set<Int>()
        var contactSamples = Array<ContactSample?>(repeating: nil, count: contacts.count)
        for index in contacts.indices where isEvaluated(.contact(index)) {
            let contact = contacts[index], range = contactRanges[index]
            let sample: ContactSample
            do {
                sample = try sampleContact(vertices: positions[range], triangles: contact.triangles, cap: contact.cap)
            } catch PianoContactGeometry.GeometryError.degenerateTriangle {
                throw Failure.degenerateContact(index)
            }
            contactSamples[index] = sample
            let ids = contact.triangles[sample.triangleIndex]
            for corner in 0..<3 { selected.insert(range.lowerBound + ids[corner]) }
            if tangentialReferences[index] != nil {
                let referenceIDs = contact.triangles[contact.referenceTriangle]
                for corner in 0..<3 { selected.insert(range.lowerBound + referenceIDs[corner]) }
            }
        }
        for index in targets.indices where isEvaluated(.point(targetOffset + index)) {
            selected.insert(targetOffset + index)
        }
        selected.formUnion(materialRows.map(\.pointIndex))
        if let runtime = surfaceRuntime {
            for (index, row) in runtime.definitions.enumerated() where isEvaluated(.surface(index)) {
                selected.formUnion(row.vertices.map { clearanceOffset + runtime.geometry.pointIndices[$0] })
            }
        }
        let selectedIndices = selected.sorted()
        var jacobians: [Int: [SIMD3<Double>]] = [:]
        if !selectedIndices.isEmpty {
            let geometry = try kinematics.evaluate(values: values, points: selectedIndices.map { points[$0] })
            for (index, derivatives) in zip(selectedIndices, geometry.pointJacobians) {
                jacobians[index] = try derivatives.map { derivative in
                    let mapped = modelToContact * SIMD4(derivative, 0)
                    let value = SIMD3(mapped.x, mapped.y, mapped.z)
                    guard finite(value) else { throw Failure.nonfiniteEvaluation }
                    return value
                }
            }
        }
        var rows: [Row] = [], preferences: [Row] = [], physicalRows: [PhysicalRow] = []
        var physicalIDs = Set<PhysicalRowID>()
        var contactDistance = 0.0, targetDistance = 0.0, normalViolation = 0.0
        var contactProjectionsInside = true
        func append(_ value: Double, _ gradient: [Double], _ dependency: RowDependency) throws {
            guard value.isFinite, gradient.count == count, gradient.allSatisfy(\.isFinite) else {
                throw Failure.nonfiniteEvaluation
            }
            rows.append(.init(value: value, gradient: gradient, dependency: dependency))
        }
        func appendPhysical(_ id: PhysicalRowID, _ value: Double, _ gradient: [Double], _ dependency: RowDependency) throws {
            guard value.isFinite, gradient.count == count, gradient.allSatisfy(\.isFinite) else {
                throw Failure.nonfiniteEvaluation
            }
            if physicalIDs.insert(id).inserted {
                physicalRows.append(.init(id: id, row: .init(value: value, gradient: gradient, dependency: dependency)))
            }
        }
        func appendPreference(_ value: Double, _ gradient: [Double], _ dependency: RowDependency) throws {
            try append(value, gradient, dependency)
            preferences.append(.init(value: value, gradient: gradient, dependency: dependency))
        }
        for (index, contact) in contacts.enumerated() where isEvaluated(.contact(index)) {
            let offset = contactRanges[index].lowerBound
            let sample = contactSamples[index]!
            let ids = contact.triangles[sample.triangleIndex] &+ SIMD3(repeating: offset)
            let a = positions[ids.x], b = positions[ids.y], c = positions[ids.z]
            let first = b - a, second = c - a
            let cross = simd_cross(first, second), length = simd_length(cross)
            guard finite(cross), length.isFinite, length > 0 else { throw Failure.degenerateContact(index) }
            let normal = sample.normal
            let nearest = sample.capContact, weights = nearest.skinBarycentric
            let point = nearest.skinPoint
            contactProjectionsInside = contactProjectionsInside && sample.projectionInside
            let distanceGradient = nearest.distanceMeters > 0
                ? (point - nearest.point) / nearest.distanceMeters : nearest.geometricNormal
            contactDistance = max(contactDistance, nearest.distanceMeters)
            var distanceRow = Array(repeating: 0.0, count: count)
            var normalRow = Array(repeating: 0.0, count: count)
            var upwardRow = Array(repeating: 0.0, count: count)
            var projectionRow = Array(repeating: 0.0, count: count)
            let projection = try contact.cap.projectedMargin(at: point)
            let reference = tangentialReferences[index]
            let referenceIDs = contact.triangles[contact.referenceTriangle] &+ SIMD3(repeating: offset)
            let referenceWeights = contact.barycentric
            let referencePoint = positions[referenceIDs.x] * referenceWeights.x
                + positions[referenceIDs.y] * referenceWeights.y + positions[referenceIDs.z] * referenceWeights.z
            var tangentRows = Array(repeating: Array(repeating: 0.0, count: count),
                                    count: reference == nil ? 0 : 3)
            let oppositionViolation = max(0, simd_dot(normal, nearest.geometricNormal) - maximumNormalDot)
            let upwardViolation = max(0, normal.y - maximumNormalDot)
            normalViolation = max(normalViolation, max(oppositionViolation, upwardViolation))
            for parameter in 0..<count {
                let da = jacobians[ids.x]![parameter]
                let db = jacobians[ids.y]![parameter]
                let dc = jacobians[ids.z]![parameter]
                let derivative = da * weights.x + db * weights.y + dc * weights.z
                distanceRow[parameter] = simd_dot(distanceGradient, derivative) / contactDistanceScaleMeters
                projectionRow[parameter] = -simd_dot(projection.gradient, derivative) / contactDistanceScaleMeters
                if let reference {
                    // The nearest barycentric location may slide. The soft landing anchor remains fixed material.
                    let anchorDerivative = jacobians[referenceIDs.x]![parameter] * referenceWeights.x
                        + jacobians[referenceIDs.y]![parameter] * referenceWeights.y
                        + jacobians[referenceIDs.z]![parameter] * referenceWeights.z
                    let tangent = (anchorDerivative - reference.normal * simd_dot(reference.normal, anchorDerivative))
                        / reference.scaleMeters
                    for axis in 0..<3 { tangentRows[axis][parameter] = tangent[axis] }
                }
                let crossDerivative = simd_cross(db - da, second) + simd_cross(first, dc - da)
                let normalDerivative = (crossDerivative - normal * simd_dot(normal, crossDerivative)) / length
                normalRow[parameter] = simd_dot(normalDerivative, nearest.geometricNormal) / 0.2
                upwardRow[parameter] = normalDerivative.y / 0.2
            }
            try append(nearest.distanceMeters / contactDistanceScaleMeters, distanceRow, .contact(index))
            try append(oppositionViolation / 0.2,
                oppositionViolation > 0 ? normalRow : Array(repeating: 0, count: count), .contact(index))
            try append(upwardViolation / 0.2,
                upwardViolation > 0 ? upwardRow : Array(repeating: 0, count: count), .contact(index))
            try appendPhysical(.contact(index, 0), nearest.distanceMeters / contactDistanceScaleMeters - 1,
                distanceRow, .contact(index))
            try appendPhysical(.contact(index, 1),
                (simd_dot(normal, nearest.geometricNormal) - maximumNormalDot) / 0.2, normalRow, .contact(index))
            try appendPhysical(.contact(index, 2), (normal.y - maximumNormalDot) / 0.2, upwardRow, .contact(index))
            try appendPhysical(.contact(index, 3), -projection.signedMarginMeters / contactDistanceScaleMeters,
                projectionRow, .contact(index))
            if let reference {
                let delta = referencePoint - reference.point
                let tangent = (delta - reference.normal * simd_dot(reference.normal, delta)) / reference.scaleMeters
                for axis in 0..<3 { try appendPreference(tangent[axis], tangentRows[axis], .contact(index)) }
            }
        }
        for row in materialRows {
            let derivative = jacobians[row.pointIndex]!.map { simd_dot(row.gradient, $0) }
            if row.value > 0 { try append(row.value, derivative, .point(row.pointIndex)) }
            try appendPhysical(.clearance(row.pointIndex, row.surfaceIndex), row.value, derivative, .point(row.pointIndex))
        }
        var maximumSurfaceRowViolation = 0.0
        if let runtime = surfaceRuntime {
            guard let clearanceGeometry else { throw Failure.invalidClearanceGeometry }
            for (index, row) in runtime.definitions.enumerated() where isEvaluated(.surface(index)) {
                try Task.checkCancellation()
                let evaluated = try runtime.evaluate(row, positions: positions, jacobians: jacobians,
                    offset: clearanceOffset, surfaces: clearanceGeometry.surfaces, parameterCount: count)
                maximumSurfaceRowViolation = max(maximumSurfaceRowViolation, evaluated.value)
                try appendPhysical(.surface(row.id), evaluated.value, evaluated.gradient, .surface(index))
            }
        }
        for (index, target) in targets.enumerated() where isEvaluated(.point(targetOffset + index)) {
            let pointIndex = targetOffset + index
            let delta = positions[pointIndex] - target.target
            let distance = simd_length(delta)
            guard distance.isFinite else { throw Failure.nonfiniteEvaluation }
            targetDistance = max(targetDistance, distance)
            let direction = distance > 0 ? delta / distance : SIMD3<Double>.zero
            try appendPhysical(.target(index), distance / contactDistanceScaleMeters - 1,
                jacobians[pointIndex]!.map { simd_dot(direction, $0) / contactDistanceScaleMeters }, .point(pointIndex))
            for axis in 0..<3 {
                try append(delta[axis] / contactDistanceScaleMeters,
                           jacobians[pointIndex]!.map { $0[axis] / contactDistanceScaleMeters }, .point(pointIndex))
            }
        }
        // A weak pose preference is excluded from all physical/search threshold metrics.
        for index in values.indices where isEvaluated(.parameter(index)) {
            var row = Array(repeating: 0.0, count: count)
            row[index] = 0.001
            try appendPreference((values[index] - initial[index]) * 0.001, row, .parameter(index))
        }
        let objective = rows.reduce(0.0) { $0 + 0.5 * $1.value * $1.value }
        guard objective.isFinite else { throw Failure.nonfiniteEvaluation }
        return .init(positions: positions, rows: rows, preferences: preferences, physicalRows: physicalRows,
                     contactDistance: contactDistance,
                     contactProjectionsInside: contactProjectionsInside, targetDistance: targetDistance,
                     normalViolation: normalViolation, minimumMargin: minimumMargin,
                     clearanceDeficit: clearanceDeficit, objective: objective,
                     materialStepFailures: materialStepFailures, maximumSurfaceRowViolation: maximumSurfaceRowViolation)
    }

    struct BoundedStep {
        let step: [Double]
        let iterations: Int
        let maximumNormalizedKKTResidual: Double
    }

    enum BoundedStepFailure: Error, Equatable {
        case invalidInput
        case nonfinite
        case linearSolveFailure(info: Int)
        case iterationLimit
        case optimalityNotResolved
    }

    /// The regularized normal matrix from this hand solver; not a general quadratic-programming API.
    static func boundedStep(matrix: [Double], gradient: [Double], lower: [Double], upper: [Double],
                            maximumIterations: Int? = nil) -> Swift.Result<BoundedStep, BoundedStepFailure> {
        let count = gradient.count
        let squared = count.multipliedReportingOverflow(by: count)
        let budgetSize = count.multipliedReportingOverflow(by: 8)
        guard !squared.overflow, !budgetSize.overflow, matrix.count == squared.partialValue,
              lower.count == count, upper.count == count, (maximumIterations ?? 0) >= 0 else {
            return .failure(.invalidInput)
        }
        guard matrix.allSatisfy({ $0.isFinite }), gradient.allSatisfy({ $0.isFinite }),
              lower.allSatisfy({ $0.isFinite }), upper.allSatisfy({ $0.isFinite }) else {
            return .failure(.nonfinite)
        }
        for i in 0..<count {
            guard lower[i] <= 0, upper[i] >= 0, lower[i] <= upper[i] else { return .failure(.invalidInput) }
            for j in 0..<i where matrix[i * count + j] != matrix[j * count + i] {
                return .failure(.invalidInput)
            }
        }
        if count == 0 { return .success(.init(step: [], iterations: 0, maximumNormalizedKKTResidual: 0)) }
        let budget = maximumIterations ?? max(16, budgetSize.partialValue)
        // -1 lower, 0 free, 1 upper, 2 fixed; an active coordinate can be released by the complete gradient.
        var active = (0..<count).map { lower[$0] == upper[$0] ? 2 : lower[$0] == 0 ? -1 : upper[$0] == 0 ? 1 : 0 }
        var step = Array(repeating: 0.0, count: count)
        let roundoff = 64 * Double(count + 2) * Double.ulpOfOne

        for iteration in 0..<budget {
            let free = (0..<count).filter { active[$0] == 0 }
            if !free.isEmpty {
                var reduced: [Double] = [], right: [Double] = []
                reduced.reserveCapacity(free.count * free.count)
                for i in free {
                    var value = -gradient[i]
                    for j in 0..<count where active[j] != 0 {
                        value -= matrix[i * count + j] * step[j]
                    }
                    guard value.isFinite else { return .failure(.nonfinite) }
                    right.append(value)
                    for j in free { reduced.append(matrix[i * count + j]) }
                }
                let solution = linearStep(reduced, right: right, count: free.count)
                guard solution.status == LA_SUCCESS else {
                    return .failure(.linearSolveFailure(info: Int(solution.status)))
                }
                guard solution.step.allSatisfy({ $0.isFinite }) else { return .failure(.nonfinite) }
                var candidate = step
                for (index, value) in zip(free, solution.step) { candidate[index] = value }
                var blockers: [(index: Int, side: Int, fraction: Double)] = []
                for i in free {
                    let side = candidate[i] < lower[i] ? -1 : candidate[i] > upper[i] ? 1 : 0
                    if side != 0 {
                        let boundary = side < 0 ? lower[i] : upper[i]
                        let fraction = (boundary - step[i]) / (candidate[i] - step[i])
                        guard fraction.isFinite, fraction >= 0, fraction <= 1 else {
                            return .failure(.nonfinite)
                        }
                        blockers.append((i, side, fraction))
                    }
                }
                if let first = blockers.map(\.fraction).min() {
                    for i in free {
                        let value = step[i] + first * (candidate[i] - step[i])
                        guard value.isFinite else { return .failure(.nonfinite) }
                        step[i] = min(upper[i], max(lower[i], value))
                    }
                    for blocker in blockers where blocker.fraction == first {
                        active[blocker.index] = blocker.side
                        step[blocker.index] = blocker.side < 0 ? lower[blocker.index] : upper[blocker.index]
                    }
                    continue
                }
                step = candidate
            }

            var release: Int?, largestRelease = 0.0, maximumViolation = 0.0
            for i in 0..<count {
                var value = gradient[i], scale = abs(gradient[i])
                for j in 0..<count {
                    let term = matrix[i * count + j] * step[j]
                    value += term
                    scale += abs(term)
                }
                guard value.isFinite, scale.isFinite else { return .failure(.nonfinite) }
                // ponytail: 逐行backward-error只容纳浮点求和舍入，不改变接触/碰撞等物理误差门。
                scale = max(scale, Double.leastNormalMagnitude)
                let violation = active[i] == 2 ? 0 : active[i] == -1 ? max(0, -value)
                    : active[i] == 1 ? max(0, value) : abs(value)
                let normalized = violation / scale
                guard normalized.isFinite else { return .failure(.nonfinite) }
                maximumViolation = max(maximumViolation, normalized)
                if active[i] == 0, normalized > roundoff { return .failure(.optimalityNotResolved) }
                if active[i] != 0, active[i] != 2, normalized > roundoff, normalized > largestRelease {
                    release = i
                    largestRelease = normalized
                }
            }
            if let release {
                active[release] = 0
            } else {
                return .success(.init(step: step, iterations: iteration + 1,
                                      maximumNormalizedKKTResidual: maximumViolation))
            }
        }
        return .failure(.iterationLimit)
    }

    /// Accelerate copies these row-major buffers; no native object or input pointer escapes.
    private static func linearStep(_ normal: [Double], right: [Double], count: Int) -> (step: [Double], status: la_status_t) {
        let matrix = normal.withUnsafeBufferPointer {
            la_matrix_from_double_buffer($0.baseAddress!, la_count_t(count), la_count_t(count), la_count_t(count),
                                         la_hint_t(LA_NO_HINT), la_attribute_t(LA_DEFAULT_ATTRIBUTES))
        }
        let rhs = right.withUnsafeBufferPointer {
            la_matrix_from_double_buffer($0.baseAddress!, la_count_t(count), 1, 1,
                                         la_hint_t(LA_NO_HINT), la_attribute_t(LA_DEFAULT_ATTRIBUTES))
        }
        let solution = la_solve(matrix, rhs)
        var values = Array(repeating: 0.0, count: count)
        let status = values.withUnsafeMutableBufferPointer {
            la_matrix_to_double_buffer($0.baseAddress!, 1, solution)
        }
        return (values, status)
    }

    private static func sufficientDecrease(before: Double, after: Double, directionalChange: Double) -> Bool {
        directionalChange.isFinite && directionalChange < 0 && after < before
            && after <= before + 0.1 * directionalChange
    }

    private static func invalidTrial(_ error: Error) -> Bool {
        if let error = error as? Failure {
            switch error {
            case .degenerateContact, .nonfiniteEvaluation: return true
            default: return false
            }
        }
        if let error = error as? PianoHandKinematics.Failure, error == .nonfiniteEvaluation { return true }
        if let error = error as? PianoCMCCorrectiveField.Failure {
            switch error {
            case .nonfiniteEvaluation: return true
            default: return false
            }
        }
        if let error = error as? PianoContactGeometry.GeometryError, error == .nonfiniteGeometry { return true }
        return false
    }

    private static func result(_ values: [Double], _ state: State, _ iterations: Int, _ termination: Termination,
                               _ steps: [StepTrace] = []) -> Result {
        .init(values: values, iterations: iterations, termination: termination,
              maximumContactDistanceMeters: state.contactDistance, maximumPointTargetDistanceMeters: state.targetDistance,
              maximumNormalViolation: state.normalViolation, minimumSearchMarginLowerBoundMeters: state.minimumMargin,
              maximumClearanceDeficitMeters: state.clearanceDeficit,
              objective: state.objective, steps: steps, surfaceReview: state.surfaceReview)
    }

    private static func outsideLowerBound(minimum: SIMD3<Double>, maximum: SIMD3<Double>,
                                          surface: PianoContactGeometry.ClosedSurface) throws -> Double {
        let below = surface.minimum - maximum, above = minimum - surface.maximum
        let value = max(0, max(simd_reduce_max(below), simd_reduce_max(above)))
        guard value.isFinite else { throw Failure.nonfiniteEvaluation }
        // One downward rounding keeps a positive subtraction bound conservative at the exact clearance threshold.
        return value > 0 ? value.nextDown : 0
    }

    private static func finite(_ value: SIMD3<Double>) -> Bool {
        value.x.isFinite && value.y.isFinite && value.z.isFinite
    }
}
