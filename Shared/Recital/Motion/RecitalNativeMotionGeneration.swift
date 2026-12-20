import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
import ScorePreparation
import RecitalAssets
import RealityKit
import simd

/// Generates research motion in the joint domain, auditing posed material separately.
/// The previous per-pose solver remains available for frozen diagnostic replay only.
enum RecitalNativeMotionGeneration {
    static let eventVersion = "native-event/v3"

    enum Failure: LocalizedError, Equatable {
        case input(String)
        case missingOccurrence(String)
        case missingBinding
        case unsupportedPose
        case budgetExceeded

        var errorDescription: String? {
            switch self {
            case let .input(reason): "演奏求解的输入不适用：\(reason)"
            case let .missingOccurrence(id): "找不到演奏事件：\(id)"
            case .missingBinding: "人物、琴凳或钢琴未建立同版演奏绑定。"
            case .unsupportedPose: "当前求解器无法表达该姿态。"
            case .budgetExceeded: "在当前求解时间预算内未完成动作，原有播放未替换。"
            }
        }
    }

    struct Event: Codable, Equatable, Sendable {
        let id: String
        let attackEventIDs: [String]
        let midi: Int
        let hand: RecitalSkinSurface.Hand
        let finger: Int
        let start: Double
        let strike: Double
        let release: Double
        let end: Double

        init(_ note: RecitalPerformance.Note) throws {
            let start = note.attackStart, end = note.releaseEnd
            guard let hand = RecitalSkinSurface.Hand(rawValue: note.hand.rawValue),
                  let finger = note.finger, (1...5).contains(finger), !note.id.isEmpty, !note.attackEventIDs.isEmpty,
                  (21...108).contains(note.midi),
                  [start, note.time, note.release, end].allSatisfy(\.isFinite),
                  start >= 0, start < note.time, note.time <= note.release, note.release < end else {
                throw Failure.input("Invalid physical event \(note.id)")
            }
            id = note.id; attackEventIDs = note.attackEventIDs; midi = note.midi
            self.hand = hand; self.finger = finger
            self.start = start; strike = note.time; release = note.release; self.end = end
        }

        init(id: String, attackEventIDs: [String], midi: Int, hand: RecitalSkinSurface.Hand,
             finger: Int, start: Double, strike: Double, release: Double, end: Double) throws {
            guard !id.isEmpty, !attackEventIDs.isEmpty, (21...108).contains(midi),
                  (1...5).contains(finger), [start, strike, release, end].allSatisfy(\.isFinite),
                  start >= 0, start < strike, strike <= release, release < end else {
                throw Failure.input("Invalid physical event \(id)")
            }
            self.id = id; self.attackEventIDs = attackEventIDs; self.midi = midi
            self.hand = hand; self.finger = finger; self.start = start
            self.strike = strike; self.release = release; self.end = end
        }
    }

    typealias Identities = RecitalStageConfiguration.ResearchMotion.Identities

    struct Request: Sendable {
        let events: [Event]
        let window: ClosedRange<Double>
        let identities: Identities
        let pianoMotion: RecitalPianoMotion
        let duration: Double

        init(program: LoadedRecital, throughOccurrenceID: String? = nil) throws {
            guard let stage = program.stage, let planHash = program.planHash else {
                throw Failure.input("Missing authored plan or stage")
            }
            let converted: [Event] = try program.performance.notes.map { try Event($0) }
            events = converted.sorted { left, right in
                if left.start == right.start { return left.id < right.id }
                return left.start < right.start
            }
            guard !events.isEmpty, Set(events.map(\.id)).count == events.count else {
                throw Failure.input("Missing or duplicate physical strokes")
            }
            let end: Double
            if let throughOccurrenceID {
                guard let last = events.first(where: { $0.id == throughOccurrenceID }) else {
                    throw Failure.missingOccurrence(throughOccurrenceID)
                }
                end = last.end
            } else {
                end = program.duration
            }
            guard end <= program.duration else { throw Failure.input("Window exceeds actual music") }
            duration = program.duration
            window = 0...end
            identities = .init(score: program.scoreHash, plan: planHash,
                physicalConfiguration: stage.configuration.physicalIdentity)
            pianoMotion = try .init(performance: program.performance)
        }

        init(restricting source: Self, to window: ClosedRange<Double>) throws {
            guard source.window.contains(window.lowerBound), source.window.contains(window.upperBound),
                  window.lowerBound < window.upperBound else { throw Failure.input("Window outside musical clock") }
            self.window = window
            self.events = source.events
            self.identities = source.identities
            self.pianoMotion = source.pianoMotion
            self.duration = source.duration
        }

        /// The caller chooses a musical occurrence, never a hard-coded second or MIDI pitch.
        static func openingEndOccurrence(in program: LoadedRecital) throws -> String {
            let converted: [Event] = try program.performance.notes.map { try Event($0) }
            let events: [Event] = converted.sorted { left, right in
                if left.start == right.start { return left.id < right.id }
                return left.start < right.start
            }
            guard let first = events.first,
                  let opposite = events.first(where: { $0.hand != first.hand }),
                  let returnEvent = events.first(where: {
                      $0.hand == first.hand && $0.start > opposite.start
                  }) else { throw Failure.input("Opening needs two hands and a subsequent return") }
            return returnEvent.id
        }
    }

    struct Budget: Codable, Sendable {
        // Iterations, probe spacing and hover height describe the legacy diagnostic solver only.
        var maximumIterations = 80
        var maximumFrameInterval = 1.0 / 60
        var maximumSeconds = 30.0 * 60
        var hoverHeightMeters = 0.025

        func validate() throws {
            guard maximumIterations >= 0, maximumIterations <= 200,
                  maximumFrameInterval.isFinite, maximumFrameInterval > 0,
                  maximumFrameInterval <= 1.0 / 30,
                  maximumSeconds.isFinite, maximumSeconds > 0,
                  hoverHeightMeters.isFinite, hoverHeightMeters > 0 else {
                throw Failure.input("Invalid bounded generation budget")
            }
        }
    }

    struct ContactMeasurement: Codable, Sendable {
        let occurrenceID: String
        let hand: String
        let finger: Int
        let midi: Int
        let depth: Float
        let coreDistanceMeters: Double
        let nativeDistanceMeters: Double
        let coreProjectionInside: Bool
        let nativeProjectionInside: Bool
        let coreNormalDot: Double
        let nativeNormalDot: Double
        /// Canonical contact-space Y, read directly from the same query; absent in earlier evidence.
        let coreNormalY: Double?
        let nativeNormalY: Double?
        let compactTriangleIndex: Int
        let sourceModelID: String
        let sourcePartID: String
        let sourceTriangle: Int
        let sourceKeyCapTriangle: Int
    }

    struct MaterialPart: Codable, Sendable {
        let compactPartID: String
        let hand: String
        let sourceModelID: String
        let sourcePartID: String
        let sourceVertexCount: Int
        let sourceTriangleCount: Int
        let globalVertexOffset: Int
        let globalTriangleOffset: Int
        let sourceVertexIndices: [Int]
        let sourceTriangleIndices: [Int]
    }

    struct Region: Codable, Sendable {
        struct Face: Codable, Sendable {
            let modelID: String
            let partID: String
            let triangle: Int
        }
        struct Vertex: Codable, Sendable {
            let compactPart: Int
            let compactIndex: Int
            let modelID: String
            let partID: String
            let sourceIndex: Int
        }
        let hand: String
        let finger: Int
        let faces: [Face]
        let vertices: [Vertex]
    }

    struct Parameter: Codable, Sendable {
        let joint: String
        let axis: [Double]
        let minimumRadians: Double
        let maximumRadians: Double
    }

    struct SurfaceWitness: Codable, Sendable {
        let midi: Int
        let part: Int
        let compactTriangleIndex: Int
        let depthLowerBoundMeters: Double
        let depthUpperBoundMeters: Double
        // Native research diagnostics only. Missing fields in old reports are unknown.
        let barycentric: SIMD3<Double>?
        let pointInKey: SIMD3<Double>?
        let exitTriangleIndex: Int?
    }

    struct SurfaceIssue: Codable, Sendable {
        let midi: Int?
        let part: Int?
        let triangle: Int?
        let secondTriangle: Int?
        let vertex: Int?
        let reason: String
    }

    struct SurfaceReview: Codable, Sendable {
        let clear: Bool
        let skinStatus: String
        let crossingPairs: [[Int]]
        let crossingKinds: [String]
        let keyWitnesses: [SurfaceWitness]
        let issues: [SurfaceIssue]
        let reviewedKeyFaces: Int
        let depthBoundFacetTests: Int
        /// Independent sampled cabinet observation. Not a posed key or an admission rule.
        let frontRail: RecitalPianoContactSurface.FrontRail.Evidence?

        init(_ trace: PianoHandSurfaceConstraints.Trace,
             frontRail: RecitalPianoContactSurface.FrontRail.Evidence? = nil) {
            self.frontRail = frontRail
            clear = trace.clear; skinStatus = trace.skinStatus
            crossingPairs = trace.pairs.map { [$0.pair.first, $0.pair.second] }
            crossingKinds = trace.pairs.map(\.kind)
            keyWitnesses = trace.keyWitnesses.map {
                .init(midi: $0.surfaceIndex + 21, part: $0.part, compactTriangleIndex: $0.triangle,
                      depthLowerBoundMeters: $0.depthLowerBoundMeters,
                      depthUpperBoundMeters: $0.depthUpperBoundMeters,
                      barycentric: $0.barycentric, pointInKey: $0.pointInKey, exitTriangleIndex: $0.exitTriangleIndex)
            }
            issues = trace.issues.map {
                .init(midi: $0.surfaceIndex.map { $0 + 21 }, part: $0.part, triangle: $0.triangle,
                      secondTriangle: $0.secondTriangle, vertex: $0.vertex, reason: $0.reason)
            }
            reviewedKeyFaces = trace.reviewedKeyFaceCount
            depthBoundFacetTests = trace.depthBoundFacetTests
        }
    }

    struct NativePose: Codable, Sendable {
        let jointNames: [String]
        let joints: [RecitalCompleteMotionDocument.JointTransform]
    }

    struct Measurement: Codable, Sendable {
        let maximumCoreNativeDifferenceMeters: Double
        let lowestCoreVertexY: Double
        let lowestNativeVertexY: Double
        let highestKeyCapY: Double
        let contacts: [ContactMeasurement]
        let surface: SurfaceReview
        // Match the frozen T24 contact test at each actual sample. This is not
        // proof of either pose continuity or a comfortable fingering.
        static let contactLimit = 0.0004
        var passesGeometry: Bool { surface.clear && passesContacts }
        var passesContacts: Bool {
            contacts.allSatisfy {
                $0.nativeDistanceMeters <= Self.contactLimit && $0.nativeProjectionInside &&
                $0.nativeNormalDot <= -0.2 && ($0.nativeNormalY ?? 1) <= -0.2
            }
        }

        func covers(_ events: [Event], at time: Double) -> Bool {
            var observed = contacts.makeIterator()
            for event in events where event.start <= time && time <= event.end {
                guard let contact = observed.next(), contact.occurrenceID == event.id,
                      contact.hand == event.hand.rawValue, contact.finger == event.finger,
                      contact.midi == event.midi else { return false }
            }
            return observed.next() == nil
        }
    }

    enum CandidateEligibility: String, Codable, Sendable {
        case converged, acceptedUpdate, entryRejected, noAcceptedUpdate, eventSample, eventRejected

        var hasCandidate: Bool { self == .converged || self == .acceptedUpdate || self == .eventSample }
    }

    struct SolveTimings: Codable, Sendable {
        let keyAndConstraintPreparationSeconds: Double
        let coreSolveSeconds: Double
        let terminalEvaluationAndNativeSeconds: Double
        let preconversionMeasurementSeconds: Double
        let encodedReconstructionAndMeasurementSeconds: Double
        let reusedPreconversionReview: Bool?
    }

    /// A bounded copy of diagnostics already returned by the solver. These are not
    /// musical frames and do not perform additional numerical or geometry queries.
    struct SolverDiagnostics: Codable, Sendable {
        /// Only diagnostic scalars accept explicit nonfinite categories. Pose and
        /// performance fields retain the ordinary finite JSON contract.
        enum Number: Codable, Equatable, Sendable {
            case finite(Double), nan, positiveInfinity, negativeInfinity

            init(_ value: Double) {
                if value.isNaN { self = .nan }
                else if value == .infinity { self = .positiveInfinity }
                else if value == -.infinity { self = .negativeInfinity }
                else { self = .finite(value) }
            }

            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let value = try? container.decode(Double.self), value.isFinite {
                    self = .finite(value)
                    return
                }
                switch try container.decode(String.self) {
                case "nan": self = .nan
                case "positiveInfinity": self = .positiveInfinity
                case "negativeInfinity": self = .negativeInfinity
                default:
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown diagnostic number")
                }
            }

            func encode(to encoder: any Encoder) throws {
                var container = encoder.singleValueContainer()
                switch self {
                case .finite(let value):
                    guard value.isFinite else {
                        throw EncodingError.invalidValue(value, .init(codingPath: encoder.codingPath,
                            debugDescription: "A finite diagnostic number must be finite"))
                    }
                    try container.encode(value)
                case .nan: try container.encode("nan")
                case .positiveInfinity: try container.encode("positiveInfinity")
                case .negativeInfinity: try container.encode("negativeInfinity")
                }
            }
        }

        struct Support: Codable, Sendable {
            let vertices: [Int]
            let weights: [Number]
            init(_ raw: PianoHandSurfaceConstraints.Support) {
                vertices = raw.vertices; weights = raw.weights.map(Number.init)
            }
        }

        enum Row: Codable, Sendable {
            case pair(first: Int, second: Int, feature: Int)
            case key(surface: Int, support: Support)
            init(_ raw: PianoHandSurfaceConstraints.RowID) {
                switch raw {
                case .pair(let pair, let feature):
                    self = .pair(first: pair.first, second: pair.second, feature: feature)
                case .key(let surface, let support):
                    self = .key(surface: surface, support: Support(support))
                }
            }
        }

        struct Surface: Codable, Sendable {
            struct Pair: Codable, Sendable {
                let first: Int
                let second: Int
                let kind: String
            }
            struct Witness: Codable, Sendable {
                let surfaceIndex: Int
                let part: Int
                let triangle: Int
                let support: Support
                let pointInKey: [Number]
                let depthLowerBoundMeters: Number
                let depthUpperBoundMeters: Number
            }
            struct Issue: Codable, Sendable {
                let surfaceIndex: Int?
                let part: Int?
                let triangle: Int?
                let secondTriangle: Int?
                let vertex: Int?
                let reason: String
            }
            struct MaterialStep: Codable, Sendable {
                /// Complete native vertex order; materialParts retains its original source mapping.
                let vertex: Int
                let distanceMeters: Number
                init(_ raw: PianoHandSurfaceConstraints.MaterialStep) {
                    vertex = raw.vertex; distanceMeters = Number(raw.distanceMeters)
                }
            }
            let vertexCount: Int
            let triangleCount: Int
            let clear: Bool
            let skinStatus: String
            let pairs: [Pair]
            let keyWitnesses: [Witness]
            let issues: [Issue]
            let reviewedKeyFaceCount: Int
            let depthBoundFacetTests: Int
            let maximumMaterialStep: MaterialStep?
            let materialStepViolations: [MaterialStep]

            init(_ raw: PianoHandSurfaceConstraints.Trace) {
                vertexCount = raw.vertexCount; triangleCount = raw.triangleCount
                clear = raw.clear; skinStatus = raw.skinStatus
                pairs = raw.pairs.map { .init(first: $0.pair.first, second: $0.pair.second, kind: $0.kind) }
                keyWitnesses = raw.keyWitnesses.map {
                    .init(surfaceIndex: $0.surfaceIndex, part: $0.part, triangle: $0.triangle,
                        support: Support($0.support),
                        pointInKey: [$0.pointInKey.x, $0.pointInKey.y, $0.pointInKey.z].map(Number.init),
                        depthLowerBoundMeters: Number($0.depthLowerBoundMeters),
                        depthUpperBoundMeters: Number($0.depthUpperBoundMeters))
                }
                issues = raw.issues.map { .init(surfaceIndex: $0.surfaceIndex, part: $0.part,
                    triangle: $0.triangle, secondTriangle: $0.secondTriangle, vertex: $0.vertex, reason: $0.reason) }
                reviewedKeyFaceCount = raw.reviewedKeyFaceCount; depthBoundFacetTests = raw.depthBoundFacetTests
                maximumMaterialStep = raw.maximumMaterialStep.map { MaterialStep($0) }
                materialStepViolations = raw.materialStepViolations.map { MaterialStep($0) }
            }
        }

        struct Learned: Codable, Sendable {
            struct Key: Codable, Sendable {
                let surfaceIndex: Int
                let support: Support
                let sourceTriangles: [Int]
            }
            let pairs: [[Int]]
            let keys: [Key]
            init(_ raw: PianoHandSurfaceConstraints.Learned) {
                pairs = raw.pairs.map { [$0.first, $0.second] }
                keys = raw.keys.map { .init(surfaceIndex: $0.surfaceIndex, support: Support($0.support),
                    sourceTriangles: $0.sourceTriangles) }
            }
        }

        struct Block: Codable, Sendable {
            let parameterIndices: [Int]
            let damping: Number
            let acceptedFraction: Number
            let backtrackingReductions: Int
            let materialStepRejections: Int
            let cmcDomainRejections: Int
            let rejectedCMCDriverIndices: [Int]
            let maximumRejectedMaterialPointIndex: Int?
            let maximumRejectedMaterialStepMeters: Number?

            init(_ raw: PianoHandContactSolver.BlockStepTrace) {
                parameterIndices = raw.parameterIndices; damping = Number(raw.damping)
                acceptedFraction = Number(raw.acceptedFraction); backtrackingReductions = raw.backtrackingReductions
                materialStepRejections = raw.materialStepRejections; cmcDomainRejections = raw.cmcDomainRejections
                rejectedCMCDriverIndices = raw.rejectedCMCDriverIndices
                maximumRejectedMaterialPointIndex = raw.maximumRejectedMaterialPointIndex
                maximumRejectedMaterialStepMeters = raw.maximumRejectedMaterialStepMeters.map(Number.init)
            }
        }

        struct Direction: Codable, Sendable {
            let parameterIndices: [Int]
            let physicalRowCount: Int
            let physicalProgress: Number
            let phaseOneIterations: Int
            let preferenceIterations: Int
            let preferenceAccepted: Bool
            let preferenceCombinationFraction: Number?
            let preferenceCombinationObjectiveDecrease: Number?
            let preferenceFailure: String?
            let supportPlaneCount: Int
            let maximumLinearMaterialStepMeters: Number
            let maximumLinearPhysicalBackwardError: Number
            let maximumNormalizedKKTResidual: Number

            init(_ raw: PianoHandContactSolver.ConstraintStepTrace) {
                parameterIndices = raw.parameterIndices; physicalRowCount = raw.physicalRowCount
                physicalProgress = Number(raw.physicalProgress); phaseOneIterations = raw.phaseOneIterations
                preferenceIterations = raw.preferenceIterations; preferenceAccepted = raw.preferenceAccepted
                preferenceCombinationFraction = raw.preferenceCombinationFraction.map(Number.init)
                preferenceCombinationObjectiveDecrease = raw.preferenceCombinationObjectiveDecrease.map(Number.init)
                preferenceFailure = raw.preferenceFailure; supportPlaneCount = raw.supportPlaneCount
                maximumLinearMaterialStepMeters = Number(raw.maximumLinearMaterialStepMeters)
                maximumLinearPhysicalBackwardError = Number(raw.maximumLinearPhysicalBackwardError)
                maximumNormalizedKKTResidual = Number(raw.maximumNormalizedKKTResidual)
            }
        }

        struct Correction: Codable, Sendable {
            let parameterIndices: [Int]
            let sourceTrial: Int
            let correction: [Number]
            let physicalRowCount: Int
            let maximumInwardProposalResidual: Number
            let iterations: Int
            let maximumLinearPhysicalBackwardError: Number
            let maximumNormalizedKKTResidual: Number

            init(_ raw: PianoHandContactSolver.ConstraintCorrectionTrace) {
                parameterIndices = raw.parameterIndices; sourceTrial = raw.sourceTrial
                correction = raw.correction.map(Number.init); physicalRowCount = raw.physicalRowCount
                maximumInwardProposalResidual = Number(raw.maximumInwardProposalResidual)
                iterations = raw.iterations
                maximumLinearPhysicalBackwardError = Number(raw.maximumLinearPhysicalBackwardError)
                maximumNormalizedKKTResidual = Number(raw.maximumNormalizedKKTResidual)
            }
        }

        struct CorrectionPath: Codable, Sendable {
            let parameterIndices: [Int]
            let sourceTrial: Int
            let totalStep: [Number]
            let fraction: Number
            init(_ raw: PianoHandContactSolver.ConstraintCorrectionPathTrace) {
                parameterIndices = raw.parameterIndices; sourceTrial = raw.sourceTrial
                totalStep = raw.totalStep.map(Number.init); fraction = Number(raw.fraction)
            }
        }

        struct Step: Codable, Sendable {
            let iteration: Int
            let quadraticStep: [Number]
            let quadraticIterations: Int
            let maximumNormalizedKKTResidual: Number
            let values: [Number]
            let blocks: [Block]
            let sharedBacktrackingTrials: Int
            let materialStepRejections: Int
            let cmcDomainRejections: Int
            let rejectedCMCDriverIndices: [Int]
            let maximumRejectedMaterialPointIndex: Int?
            let maximumRejectedMaterialStepMeters: Number?
            let objectiveBefore: Number
            let objectiveAfter: Number
            let constraintSteps: [Direction]
            let constraintFailures: [String?]
            let constraintCorrections: [Correction]
            let surfaceReview: Surface?
            let correctionPaths: [CorrectionPath]

            init(_ raw: PianoHandContactSolver.StepTrace) {
                iteration = raw.iteration; quadraticStep = raw.quadraticStep.map(Number.init)
                quadraticIterations = raw.quadraticIterations
                maximumNormalizedKKTResidual = Number(raw.maximumNormalizedKKTResidual)
                values = raw.values.map(Number.init); blocks = raw.blocks.map { Block($0) }
                sharedBacktrackingTrials = raw.sharedBacktrackingTrials
                materialStepRejections = raw.materialStepRejections; cmcDomainRejections = raw.cmcDomainRejections
                rejectedCMCDriverIndices = raw.rejectedCMCDriverIndices
                maximumRejectedMaterialPointIndex = raw.maximumRejectedMaterialPointIndex
                maximumRejectedMaterialStepMeters = raw.maximumRejectedMaterialStepMeters.map(Number.init)
                objectiveBefore = Number(raw.objectiveBefore); objectiveAfter = Number(raw.objectiveAfter)
                constraintSteps = raw.constraintSteps.map { Direction($0) }; constraintFailures = raw.constraintFailures
                constraintCorrections = raw.constraintCorrections.map { Correction($0) }
                surfaceReview = raw.surfaceReview.map { Surface($0) }
                correctionPaths = raw.correctionPaths.map { CorrectionPath($0) }
            }
        }

        enum SafetyRow: Codable, Sendable {
            case clearance(assembledPointIndex: Int, materialPointIndex: Int, surfaceIndex: Int)
            case surface(Row)

            init(_ raw: PianoHandContactSolver.SafetyRowID) {
                switch raw {
                case .clearance(let assembled, let material, let surface):
                    self = .clearance(assembledPointIndex: assembled, materialPointIndex: material, surfaceIndex: surface)
                case .surface(let row):
                    self = .surface(Row(row))
                }
            }
        }

        struct SafetyViolation: Codable, Sendable {
            let id: SafetyRow
            /// Nil means the original rows did not contain this ID; comparison fallback remains separate.
            let previousNormalizedResidual: Number?
            let comparisonPreviousNormalizedResidual: Number
            let trialNormalizedResidual: Number
            /// Signed search-bound residuals, not complete-surface penetration measurements.
            let previousResidualMeters: Number?
            let trialResidualMeters: Number

            init(_ raw: PianoHandContactSolver.SafetyViolationTrace) {
                id = SafetyRow(raw.id)
                previousNormalizedResidual = raw.previousNormalizedResidual.map(Number.init)
                comparisonPreviousNormalizedResidual = Number(raw.comparisonPreviousNormalizedResidual)
                trialNormalizedResidual = Number(raw.trialNormalizedResidual)
                previousResidualMeters = raw.previousResidualMeters.map(Number.init)
                trialResidualMeters = Number(raw.trialResidualMeters)
            }
        }

        struct BlockAcceptance: Codable, Sendable {
            let parameterIndices: [Int]
            let physicalMeritBefore: Number
            let physicalMeritAfter: Number
            let physicalProgress: Number
            let evaluatedFraction: Number
            let armijoUpperBound: Number?
            let physicalMeritDecreased: Bool
            let armijoSatisfied: Bool?
            let createsSafetyViolation: Bool
            let newSafetyViolations: [SafetyViolation]
            /// The Core retention decision before complete native surface review.
            let retained: Bool

            init(_ raw: PianoHandContactSolver.BlockAcceptanceTrace) {
                parameterIndices = raw.parameterIndices
                physicalMeritBefore = Number(raw.physicalMeritBefore)
                physicalMeritAfter = Number(raw.physicalMeritAfter)
                physicalProgress = Number(raw.physicalProgress)
                evaluatedFraction = Number(raw.evaluatedFraction)
                armijoUpperBound = raw.armijoUpperBound.map(Number.init)
                physicalMeritDecreased = raw.physicalMeritDecreased
                armijoSatisfied = raw.armijoSatisfied
                createsSafetyViolation = raw.createsSafetyViolation
                newSafetyViolations = raw.newSafetyViolations.map { SafetyViolation($0) }
                retained = raw.retained
            }
        }

        struct Trial: Codable, Sendable {
            let iteration: Int
            let trial: Int
            let proposedValues: [Number]
            let evaluatedValues: [Number]?
            let fractions: [Number]
            let rejectedCMCDrivers: [Int]
            /// ClearanceGeometry.points indices, kept distinct from native surface-step vertices.
            let rejectedMaterialIndices: [Int]
            let rejectedMaterialDistances: [Number]
            let physicalMerits: [Number]?
            let retainedBlocks: [Bool]
            let accepted: Bool
            let rejection: String?
            /// Nil is earlier unrecorded evidence; an empty array records that no block reached this comparison.
            let blockAcceptance: [BlockAcceptance]?
            let corrections: [Correction]
            let correctionProposals: [Correction]
            let correctionFailures: [String?]
            let surfaceReview: Surface?
            let surfaceAddedRows: [Row]
            let surfaceBlocksBefore: [[Int]]
            let surfaceBlocksAfter: [[Int]]
            let surfaceDirections: [Direction]
            let surfaceRelinearizedMerits: [Number]
            let correctionPaths: [CorrectionPath]

            init(_ raw: PianoHandContactSolver.ConstraintTrialTrace) {
                iteration = raw.iteration; trial = raw.trial
                proposedValues = raw.proposedValues.map(Number.init)
                evaluatedValues = raw.evaluatedValues.map { $0.map(Number.init) }
                fractions = raw.fractions.map(Number.init); rejectedCMCDrivers = raw.rejectedCMCDrivers
                rejectedMaterialIndices = raw.rejectedMaterialIndices
                rejectedMaterialDistances = raw.rejectedMaterialDistances.map(Number.init)
                physicalMerits = raw.physicalMerits.map { $0.map(Number.init) }; retainedBlocks = raw.retainedBlocks
                accepted = raw.accepted; rejection = raw.rejection
                blockAcceptance = raw.blockAcceptance.map { BlockAcceptance($0) }
                corrections = raw.corrections.map { Correction($0) }
                correctionProposals = raw.correctionProposals.map { Correction($0) }; correctionFailures = raw.correctionFailures
                surfaceReview = raw.surfaceReview.map { Surface($0) }; surfaceAddedRows = raw.surfaceAddedRows.map { Row($0) }
                surfaceBlocksBefore = raw.surfaceBlocksBefore; surfaceBlocksAfter = raw.surfaceBlocksAfter
                surfaceDirections = raw.surfaceDirections.map { Direction($0) }
                surfaceRelinearizedMerits = raw.surfaceRelinearizedMerits.map(Number.init)
                correctionPaths = raw.correctionPaths.map { CorrectionPath($0) }
            }
        }

        let maximumNormalViolation: Number
        let minimumSearchMarginLowerBoundMeters: Number?
        let maximumClearanceDeficitMeters: Number
        let objective: Number
        /// This is the last accepted direction, never a fabricated stopping direction.
        let lastAcceptedStep: Step?
        let valuesBeforeLastAcceptedStep: [Number]?
        let trialsAfterLastAcceptedStep: [Trial]
        let lastRecordedTrialIteration: Int?
        let unrecordedTrialNotice: String?
        let surfaceReview: Surface?
        let surfaceFeatures: Learned?

        static func trialIndices(after lastAcceptedIteration: Int?, in iterations: [Int]) -> [Int] {
            guard let lastAcceptedIteration else { return Array(iterations.indices) }
            return iterations.indices.filter { iterations[$0] > lastAcceptedIteration }
        }

        init(_ raw: PianoHandContactSolver.Result, initialValues: [Double]) {
            maximumNormalViolation = Number(raw.maximumNormalViolation)
            minimumSearchMarginLowerBoundMeters = raw.minimumSearchMarginLowerBoundMeters.map(Number.init)
            maximumClearanceDeficitMeters = Number(raw.maximumClearanceDeficitMeters); objective = Number(raw.objective)
            lastAcceptedStep = raw.steps.last.map { Step($0) }
            valuesBeforeLastAcceptedStep = raw.steps.isEmpty ? nil
                : (raw.steps.dropLast().last?.values ?? initialValues).map(Number.init)
            let indices = Self.trialIndices(after: raw.steps.last?.iteration,
                                            in: raw.constraintTrials.map(\.iteration))
            trialsAfterLastAcceptedStep = indices.map { Trial(raw.constraintTrials[$0]) }
            lastRecordedTrialIteration = raw.constraintTrials.map(\.iteration).max()
            unrecordedTrialNotice = indices.isEmpty
                ? "No post-acceptance ConstraintTrialTrace was retained; no unrecorded direction or rejection is inferred."
                : nil
            surfaceReview = raw.surfaceReview.map { Surface($0) }
            surfaceFeatures = raw.surfaceFeatures.map { Learned($0) }
        }
    }

    struct Sample: Codable, Sendable {
        /// nil means numerical preparation, not an authored musical time.
        let time: Double?
        let role: String
        let values: [Double]
        let iterations: Int
        let termination: String
        let acceptedStepCount: Int
        let candidateEligibility: CandidateEligibility
        let wallSeconds: Double
        /// Non-overlapping measured sections; absent only in earlier evidence.
        let timings: SolveTimings?
        /// Absent in earlier evidence; never substitutes a missing timed candidate.
        let solverDiagnostics: SolverDiagnostics?
        let solverContactDistanceMeters: Double?
        let solverPointTargetDistanceMeters: Double?
        let pose: NativePose
        /// Direct nativePose output before encoding; this is not published contact evidence.
        let preconversionMeasurement: Measurement
        /// Reconstructed through the exact JointTransform.nativeTransform used by publication.
        let encodedPoseMeasurement: Measurement

        // Preserve the original mechanical event and the native reason it was
        // rejected. A corrected event still needs its two ordinary interval audits.
        struct EventRejection: Codable, Sendable {
            let values: [Double]
            let preconversionMeasurement: Measurement
            let encodedPoseMeasurement: Measurement
        }
        var originalEventRejection: EventRejection?
        /// An already verified support can move; preserve its original authored angles separately.
        var originalSupportValues: [Double]?
        var correctionFailure: String?

        func attemptingCorrection(_ review: () async throws -> Sample?) async throws -> Sample {
            guard candidateEligibility == .eventRejected else { return self }
            do {
                guard var result = try await review(), result.time == time,
                      result.candidateEligibility == .eventSample else { return self }
                result.originalEventRejection = .init(values: values, preconversionMeasurement: preconversionMeasurement,
                    encodedPoseMeasurement: encodedPoseMeasurement)
                return result
            } catch is CancellationError { throw CancellationError() }
            catch {
                // A failed optional measurement is not a missing original event.
                var diagnostic = self
                diagnostic.correctionFailure = String(describing: error)
                return diagnostic
            }
        }

        var isTimedCandidate: Bool { time != nil && candidateEligibility.hasCandidate }

        func eventVerified(for events: [Event]) -> Bool {
            guard let time, candidateEligibility == .eventSample else { return false }
            return preconversionMeasurement.passesGeometry && encodedPoseMeasurement.passesGeometry &&
                preconversionMeasurement.covers(events, at: time) && encodedPoseMeasurement.covers(events, at: time)
        }
    }

    struct FailedSample: Codable, Sendable {
        let time: Double?
        let reason: String
    }

    struct InterpolationSample: Codable, Sendable {
        let time: Double
        let lowerTime: Double
        let upperTime: Double
        let measurement: Measurement?
        var failure: String?

        struct Repair: Codable, Sendable {
            let knots: [Sample]
            let midpoints: [InterpolationSample]
        }
        var repair: Repair? = nil

        /// A failed original midpoint remains in the report. Replacement requires
        /// both native reviews at every inserted knot and a separate sampler check
        /// of every child interval. A partial trial never reconnects the endpoints.
        func acceptedInterior(for events: [Event]) -> [Sample]? {
            guard lowerTime < time, time < upperTime,
                time == (lowerTime + upperTime) / 2, failure == nil, let measurement,
                measurement.covers(events, at: time) else { return nil }
            if measurement.passesGeometry { return repair == nil ? [] : nil }
            guard let repair, (1...3).contains(repair.knots.count),
                  repair.midpoints.count == repair.knots.count + 1 else { return nil }
            var lower = lowerTime
            for (i, check) in repair.midpoints.enumerated() {
                let upper: Double
                if i < repair.knots.count {
                    let knot = repair.knots[i]
                    upper = lowerTime + (upperTime - lowerTime) * (Double(i + 1) / Double(repair.midpoints.count))
                    guard knot.time == upper, knot.eventVerified(for: events) else { return nil }
                } else { upper = upperTime }
                guard check.lowerTime == lower, check.upperTime == upper,
                    check.repair == nil, check.acceptedInterior(for: events) != nil else { return nil }
                lower = upper
            }
            return repair.knots
        }
    }

    struct Report: Codable, Sendable {
        let kind: String
        let identities: Identities
        let requestedWindow: [Double]
        let events: [Event]
        let budget: Budget
        let parameters: [Parameter]
        let materialParts: [MaterialPart]
        let regions: [Region]
        let samples: [Sample]
        let failures: [FailedSample]
        let interpolationSamples: [InterpolationSample]
        let remainingRequirements: [String]
        struct EventContext: Codable, Sendable {
            let duration: Double
            let solveSeconds: Double
            /// Endpoint wall time through ordered checkpoint writes; not summed worker durations.
            var endpointAuditSeconds: Double?
            var intervalAuditSeconds: Double?
        }
        var eventContext: EventContext? = nil
    }

    private static func canonicalReportBytes(_ report: Report) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(report)
    }

    /// A report and the digest of the exact canonical bytes just persisted for it.
    /// This value cannot be constructed using the digest of a different trajectory.
    struct WrittenReport: Sendable {
        let report: Report
        let sha256: String

        init(_ report: Report, to url: URL) throws {
            let data = try canonicalReportBytes(report)
            try data.write(to: url, options: .withoutOverwriting)
            self.report = report
            sha256 = RecitalStageResources.digest(data)
        }
    }

    /// Samples include quality failures. Missing numerical output stays an explicit gap.
    /// The research loader still enforces native binding and excludes Release publication.
    struct ResearchExport: Encodable, Sendable {
        struct Provenance: Encodable, Sendable {
            let sourceMotionSHA256: String
            let method: String
            let morphs: String
            let limitations: [String]
        }
        let version = 2
        let kind = "research-local-trs/v2"
        let interpolation = RecitalPoseSampling.interpolation
        let title: String
        let identities: Identities
        let provenance: Provenance
        let maximumFrameInterval: Double
        let binding: RecitalCompleteMotionDocument.Binding
        let frames: [RecitalCompleteMotionDocument.Pose]

        func playbackData() throws -> Data {
            let encoder = JSONEncoder()
            guard binding.morphs.isEmpty else { return try encoder.encode(self) }
            let validation = try binding.poseValidation()
            var animated = Set<Int>()
            for frame in frames {
                try Task.checkCancellation()
                let reconstructed = try validation.jointTransforms(rotations: frame.joints.map(\.rotation))
                for (index, joint) in frame.joints.enumerated() {
                    guard reconstructed[index].position.map(Float.init) == joint.position.map(Float.init),
                          reconstructed[index].scale.map(Float.init) == joint.scale.map(Float.init) else {
                        return try encoder.encode(self)
                    }
                    if joint.rotation != binding.joints[index].rest.rotation { animated.insert(index) }
                }
            }
            let indexes = animated.sorted()
            guard !indexes.isEmpty else { return try encoder.encode(self) }
            struct RotationExport: Encodable {
                let version: Int
                let kind: String
                let interpolation: String
                let title: String
                let identities: Identities
                let provenance: Provenance
                let maximumFrameInterval: Double
                let binding: RecitalCompleteMotionDocument.Binding
                let animatedJoints: [String]
                let rotationFrames: [RecitalRotationMotion.Frame]
            }
            let knots = frames.map { pose in
                RecitalRotationMotion.Frame(time: pose.time, rotations: indexes.map { pose.joints[$0].rotation })
            }
            return try encoder.encode(RotationExport(version: version, kind: kind, interpolation: interpolation,
                title: title, identities: identities, provenance: provenance, maximumFrameInterval: maximumFrameInterval,
                binding: binding, animatedJoints: indexes.map { binding.joints[$0].name }, rotationFrames: knots))
        }
    }

    struct Publication: Encodable, Sendable {
        let clips: [ResearchExport]
        let rejectedFrames: [FailedSample]
    }

    /// Diagnostics only: these untimed poses must never become musical samples.
    struct BindingProbe: Codable, Sendable {
        struct ChannelDifference: Codable, Sendable {
            let joint: String
            let channel: String
            let expected: [Double]
            let actual: [Double]
            let expectedFloatBits: [UInt32]
            let actualFloatBits: [UInt32]
        }
        struct MatrixDifference: Codable, Sendable {
            let joint: String
            let maximumAbsoluteElementDifference: Double
        }
        struct MaterialDifference: Codable, Sendable {
            let sourceModelID: String
            let sourcePartID: String
            let sourceVertex: Int
            let sourcePosition: [Float]
            let restoredPosition: [Float]
            let distanceMeters: Double
        }
        struct Entry: Codable, Sendable {
            let label: String
            let parameterValues: [Double]?
            let pose: NativePose?
            let fixedChannelDifferences: [ChannelDifference]
            let matrixDifferences: [MatrixDifference]
            let maximumMaterialDifference: MaterialDifference?
            let bindingFailure: String?
            let failure: String?
        }
        let kind = "native-binding-round-trip-diagnostic/v1"
        let interpolation = RecitalPoseSampling.interpolation
        let identities: Identities
        let binding: RecitalCompleteMotionDocument.Binding?
        let entries: [Entry]
        let failure: String?
    }

    /// Append-only research evidence. One solver task owns the writer. A newline
    /// commits one complete encoded record; an interrupted tail is never a sample.
    enum Checkpoint {
        struct Header: Codable, Sendable {
            let report: Report
            let scheduledTimes: [Double]
            let initialValues: [Double]
        }
        struct Attempt: Codable, Sendable {
            let time: Double?
            let role: String
            let initialValues: [Double]
        }
        enum Ending: String, Codable, Sendable { case returned, cancelled, failed }
        enum Record: Codable, Sendable {
            case header(Header)
            case attempt(Attempt)
            case sample(Sample)
            case failure(FailedSample)
            case interpolation(InterpolationSample)
            case end(Ending)
        }
        private struct Line: Codable {
            let index: Int
            let record: Record
        }
        struct WriteFailure: Error { let reason: String }

        final class Writer {
            private let handle: FileHandle
            private var index = 0
            private var failed = false

            init(url: URL) throws {
                try Data().write(to: url, options: .withoutOverwriting)
                handle = try FileHandle(forWritingTo: url)
            }

            func append(_ record: Record) throws {
                guard !failed else { throw WriteFailure(reason: "Checkpoint writer previously failed") }
                do {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.sortedKeys]
                    var data = try encoder.encode(Line(index: index, record: record))
                    data.append(0x0a)
                    try handle.write(contentsOf: data)
                    try handle.synchronize()
                    index += 1
                } catch {
                    failed = true
                    throw WriteFailure(reason: String(describing: error))
                }
            }

            func close() throws { try handle.close() }
            deinit { try? handle.close() }
        }

        struct Summary: Codable, Sendable {
            let identities: Identities?
            let completeRecordCount: Int
            let completeSampleCount: Int
            let timedCandidateCount: Int
            let diagnosticTimes: [Double]
            let failedAttempts: [FailedSample]
            let blockedSamples: [FailedSample]
            let lastRecoverableValues: [Double]?
            let lastRecoverableTime: Double?
            let lastRecoverableRole: String?
            let uncomputedTimes: [Double]
            let uncomputedSampleRanges: [[Double]]
            let unfinishedAttempt: Attempt?
            let ending: Ending?
            let incompleteTrailingBytes: Int
            let rejectedRecordIndex: Int?
            let rejection: String?
        }
        struct Recovery: Sendable {
            let report: Report?
            let summary: Summary
        }

        /// Returns only the valid, newline-committed prefix. Original evidence is
        /// never truncated, rewritten, or silently skipped after a damaged record.
        static func read(_ url: URL) throws -> Recovery {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let chunks = data.split(separator: 0x0a, omittingEmptySubsequences: false)
            var header: Header?, pending: Attempt?, ending: Ending?
            var samples: [Sample] = [], failures: [FailedSample] = []
            var failedAttempts: [FailedSample] = [], blocked: [FailedSample] = []
            var interpolations: [InterpolationSample] = []
            var attempted = Set<Double>(), count = 0
            var rejected: Int?, rejection: String?
            for (index, chunk) in chunks.dropLast().enumerated() {
                do {
                    let line = try JSONDecoder().decode(Line.self, from: Data(chunk))
                    guard line.index == index, ending == nil else { throw Failure.input("Checkpoint record order") }
                    switch line.record {
                    case .header(let value):
                        guard index == 0, header == nil, value.report.samples.isEmpty,
                              value.report.failures.isEmpty, value.report.interpolationSamples.isEmpty,
                              value.initialValues.count == value.report.parameters.count,
                              value.initialValues.allSatisfy(\.isFinite),
                              value.scheduledTimes.allSatisfy({ $0.isFinite && $0 >= 0 }),
                              zip(value.scheduledTimes, value.scheduledTimes.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
                            throw Failure.input("Checkpoint header")
                        }
                        header = value
                    case .attempt(let value):
                        guard let header, pending == nil,
                              value.initialValues.count == header.initialValues.count,
                              value.initialValues.allSatisfy(\.isFinite),
                              value.time.map({ header.scheduledTimes.contains($0) && !attempted.contains($0) }) ?? true else {
                            throw Failure.input("Checkpoint attempt")
                        }
                        if let time = value.time { attempted.insert(time) }
                        pending = value
                    case .sample(let value):
                        guard let attempt = pending, attempt.time == value.time,
                              value.values.count == attempt.initialValues.count,
                              value.values.allSatisfy(\.isFinite) else { throw Failure.input("Incomplete checkpoint sample") }
                        samples.append(value)
                        pending = nil
                    case .failure(let value):
                        guard header != nil else { throw Failure.input("Checkpoint failure before identity") }
                        if let attempt = pending {
                            guard attempt.time == value.time else { throw Failure.input("Checkpoint failed attempt time") }
                            failedAttempts.append(value)
                            pending = nil
                        } else { blocked.append(value) }
                        failures.append(value)
                    case .interpolation(let value):
                        guard header != nil, pending == nil else { throw Failure.input("Checkpoint interpolation order") }
                        interpolations.append(value)
                    case .end(let value):
                        guard header != nil, value != .returned || pending == nil else {
                            throw Failure.input("Checkpoint ended with an unresolved sample")
                        }
                        ending = value
                    }
                    count += 1
                } catch {
                    rejected = index
                    rejection = String(describing: error)
                    break
                }
            }
            let times = header?.scheduledTimes ?? []
            let uncomputed = times.filter { !attempted.contains($0) }
            var ranges: [[Double]] = [], run: [Double] = []
            for time in times {
                if !attempted.contains(time) { run.append(time) }
                else if !run.isEmpty { ranges.append([run.first!, run.last!]); run = [] }
            }
            if !run.isEmpty { ranges.append([run.first!, run.last!]) }
            let report = header.map { value in
                let source = value.report
                return Report(kind: source.kind, identities: source.identities, requestedWindow: source.requestedWindow,
                    events: source.events, budget: source.budget, parameters: source.parameters,
                    materialParts: source.materialParts, regions: source.regions, samples: samples,
                    failures: failures, interpolationSamples: interpolations,
                    remainingRequirements: source.remainingRequirements, eventContext: source.eventContext)
            }
            let last = samples.last(where: { $0.candidateEligibility.hasCandidate })
            return .init(report: report, summary: .init(identities: header?.report.identities,
                completeRecordCount: count, completeSampleCount: samples.count,
                timedCandidateCount: samples.filter(\.isTimedCandidate).count,
                diagnosticTimes: samples.filter { !$0.candidateEligibility.hasCandidate }.compactMap(\.time),
                failedAttempts: failedAttempts, blockedSamples: blocked,
                lastRecoverableValues: last?.values ?? header?.initialValues, lastRecoverableTime: last?.time,
                lastRecoverableRole: last?.role ?? (header == nil ? nil : "source-initial"),
                uncomputedTimes: uncomputed, uncomputedSampleRanges: ranges,
                unfinishedAttempt: pending, ending: ending, incompleteTrailingBytes: chunks.last?.count ?? 0,
                rejectedRecordIndex: rejected, rejection: rejection))
        }
    }

    struct Engine: Sendable {
        let rig: RecitalNativeHandRig
        let keyboard: RecitalPianoContactSurface
        private typealias ReviewKey = RecitalPianoContactSurface.ReviewKey
        private let restingKeys: [ReviewKey]
        let parameters: [RecitalNativeHandRig.Parameter]
        let kinematics: PianoHandKinematics
        let materials: [PianoHandKinematics.MaterialPoint]
        // These influences retain the imported skin joint order, not the solver's anatomical order.
        private let playbackMaterial: [PianoHandKinematics.MaterialPoint]
        private let playbackSkinColumns: [Int]
        private let playbackToOutput: simd_double4x4
        let pads: [RecitalNativeHandRig.FingerPad]
        private let contactTopology: PianoHandSurfaceConstraints.Topology
        var triangles: [SIMD3<Int>] { contactTopology.triangles }
        var parts: [PianoHandSurfaceConstraints.Part] { contactTopology.parts }
        let partOffsets: [Int]
        let materialParts: [MaterialPart]
        let regions: [Region]

        init(rig: RecitalNativeHandRig, keyboard: RecitalPianoContactSurface) throws {
            self.rig = rig; self.keyboard = keyboard
            parameters = try RecitalSkinSurface.Hand.allCases.flatMap { try rig.researchParameters(for: $0) }
            kinematics = try rig.kinematics(parameters: parameters)
            materials = try rig.materialPoints().flatMap { $0 }
            pads = try rig.fingerPads()
            guard pads.count == 10, keyboard.keys.map(\.midi) == Array(21...108) else {
                throw Failure.input("Incomplete original hands or keyboard")
            }
            var offset = 0, faces: [SIMD3<Int>] = [], scopes: [PianoHandSurfaceConstraints.Part] = []
            var offsets: [Int] = [], originalParts: [MaterialPart] = []
            for part in rig.skin.parts {
                offsets.append(offset)
                let start = faces.count
                guard let source = part.source else { throw Failure.input("Missing original native material identity") }
                originalParts.append(.init(compactPartID: part.id, hand: part.hand.rawValue,
                    sourceModelID: source.part.modelID, sourcePartID: source.part.partID,
                    sourceVertexCount: source.vertexCount, sourceTriangleCount: source.triangleCount,
                    globalVertexOffset: offset, globalTriangleOffset: start,
                    sourceVertexIndices: source.vertexIndices, sourceTriangleIndices: source.triangleIndices))
                for i in stride(from: 0, to: part.triangles.count, by: 3) {
                    faces.append(.init(Int(part.triangles[i]) + offset,
                                       Int(part.triangles[i + 1]) + offset,
                                       Int(part.triangles[i + 2]) + offset))
                }
                scopes.append(.init(id: part.id, triangles: start..<faces.count))
                offset += part.positions.count
            }
            partOffsets = offsets
            let materialVertexIDs = rig.skin.materialVertexIDs.flatMap { $0 }
            materialParts = originalParts
            regions = pads.map { pad in
                .init(hand: pad.hand.rawValue, finger: pad.finger,
                    faces: pad.sourceFaces.map { .init(modelID: $0.part.modelID, partID: $0.part.partID, triangle: $0.triangle) },
                    vertices: pad.vertices.map { .init(compactPart: $0.part, compactIndex: $0.index,
                        modelID: $0.sourcePart.modelID, partID: $0.sourcePart.partID, sourceIndex: $0.sourceIndex) })
            }
            guard materials.count == materialVertexIDs.count else { throw Failure.input("Material mapping") }
            let referenceVertices = try rig.skin.deform(rig.rest).flatMap(\.positions)
            contactTopology = try .init(pointIndices: Array(materials.indices), triangles: faces,
                                        materialVertexIDs: materialVertexIDs, parts: scopes,
                                        referenceVertices: referenceVertices)
            restingKeys = try keyboard.keys.map { try RecitalPianoContactSurface.reviewKey($0, depth: 0) }
            playbackMaterial = try rig.skin.materialPoints(morphWeights: rig.rest.morphWeights).flatMap { $0 }
            let restColumns = Dictionary(uniqueKeysWithValues: rig.rest.jointNames.enumerated().map { ($0.element, $0.offset) })
            playbackSkinColumns = try rig.skin.joints.map { joint in
                guard let column = restColumns[joint.name] else { throw Failure.unsupportedPose }
                return column
            }
            playbackToOutput = Self.doubleMatrix(rig.rest.modelToOutput)
        }

        @MainActor
        static func capture(stage: LoadedRecitalStage) async throws -> Self {
            guard let contract = stage.nativeImportContract, let assets = stage.assets else { throw Failure.missingBinding }
            try contract.validate(assets: assets)
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            guard let url = stage.rigURL, let expected = stage.configuration.performer.rig?.sha256 else {
                throw Failure.input("Missing native anatomical calibration")
            }
            let data = try Data(contentsOf: url)
            guard RecitalStageResources.digest(data) == expected else { throw Failure.input("Rig digest") }
            let semantics = try JSONDecoder().decode(RecitalNativeHandRig.Semantics.self, from: data)
            let performer = try await Entity(contentsOf: stage.performerURL)
            let piano = try await Entity(contentsOf: stage.pianoURL)
            let root = Entity()
            root.addChild(performer); root.addChild(piano)
            var queue = [performer], models: [ModelEntity] = []
            while let entity = queue.popLast() {
                if let model = entity as? ModelEntity,
                   model.jointNames.count == stage.configuration.performer.jointCount { models.append(model) }
                queue.append(contentsOf: entity.children)
            }
            guard models.count == 1, let model = models.first else { throw Failure.input("Ambiguous native skeleton") }
            let expectedModels = contract.models.filter { $0.entityName == model.name }
            guard expectedModels.count == 1, let expectedModel = expectedModels.first else { throw Failure.missingBinding }
            let rig = try RecitalNativeHandRig.capture(model: model, relativeTo: piano, semantics: semantics,
                modelSHA256: stage.configuration.performer.model.sha256, expectedNativeModel: expectedModel,
                expectedBinding: binding)
            let keyboard = try await RecitalPianoContactSurface(piano: piano, geometry: stage.geometry)
            let task = Task.detached(priority: .userInitiated) { try Self(rig: rig, keyboard: keyboard) }
            return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        }

        /// First measure the actual entry and first attack. This does not author a clip.
        func probe(request: Request, budget: Budget,
                   checkpoint: ((Checkpoint.Record) throws -> Void)? = nil) throws -> Report {
            try budget.validate()
            guard let first = request.events.first else { throw Failure.input("No physical events") }
            let kind = "native-endpoint-probe/v1", times = [first.start]
            var samples: [Sample] = [], failures: [FailedSample] = []
            var values = Array(repeating: 0.0, count: parameters.count)
            try checkpoint?(.header(.init(
                report: report(kind: kind, request: request, budget: budget, samples: [], failures: [], interpolation: []),
                scheduledTimes: times, initialValues: values)))
            if let entry = try recordedSolve(request: request, time: nil, initial: values, budget: budget,
                                              samples: &samples, failures: &failures, checkpoint: checkpoint) {
                values = entry.values
            }
            guard let entry = samples.first, entry.preconversionMeasurement.surface.clear,
                  entry.encodedPoseMeasurement.surface.clear else {
                failures.append(.init(time: first.start, reason: "The complete preconversion or encoded surface review is not clear; contact search was not entered"))
                try checkpoint?(.failure(failures.last!))
                return report(kind: "native-endpoint-probe/v1", request: request, budget: budget,
                              samples: samples, failures: failures, interpolation: [])
            }
            _ = try recordedSolve(request: request, time: first.start, initial: values, budget: budget,
                                  samples: &samples, failures: &failures, checkpoint: checkpoint)
            return report(kind: "native-endpoint-probe/v1", request: request, budget: budget,
                          samples: samples, failures: failures, interpolation: [])
        }

        // Workers read only the captured rig. Announce and commit one frame at a
        // time in clock order, keeping at most one window of speculative results.
        static func orderedAudits<Input: Sendable, Output: Sendable>(
            _ frames: [Input], width: Int, lookAhead: Int = 0,
            evaluate: @escaping @Sendable (Input) throws -> Output,
            begin: (Input) throws -> Bool, commit: (Input, Result<Output, any Error>, [Output?]) async throws -> Void
        ) async throws {
            try Task.checkCancellation()
            func admit(_ frame: Input) throws -> Bool {
                let accepted = try begin(frame)
                try Task.checkCancellation()
                return accepted
            }
            guard let first = frames.first, try admit(first) else { return }
            let count = min(frames.count, max(1, width))
            typealias Outcome = Result<Output, any Error>
            try await withThrowingTaskGroup(of: (Int, Outcome).self) { group in
                @Sendable func review(_ i: Int) throws -> (Int, Outcome) {
                    try Task.checkCancellation()
                    return (i, Result { try evaluate(frames[i]) })
                }
                for i in 0..<count { group.addTask { try review(i) } }
                var ready: [Int: Outcome] = [:]
                var next = 0, scheduled = count
                while let (i, result) = try await group.next() {
                    ready[i] = result
                    while next < frames.count {
                        let following = (next + 1)..<min(next + 1 + lookAhead, frames.count)
                        guard following.allSatisfy({ ready[$0] != nil }),
                              let output = ready.removeValue(forKey: next) else { break }
                        try Task.checkCancellation()
                        try await commit(frames[next], output, following.map { try? ready[$0]?.get() })
                        try Task.checkCancellation()
                        next += 1
                        guard next < frames.count else { return }
                        guard try admit(frames[next]) else {
                            group.cancelAll()
                            return
                        }
                    }
                    // Keep at most width reviews in flight and lookAhead extra results
                    // buffered. A completed preview no longer occupies a worker slot.
                    let limit = next + count + min(lookAhead, ready.count)
                    while scheduled < frames.count && scheduled < limit {
                        let j = scheduled
                        group.addTask { try review(j) }
                        scheduled += 1
                    }
                }
            }
            try Task.checkCancellation()
        }

        /// One verified midpoint can still hide a brief missed contact by the
        /// opposite hand. Check the actual sampler over the entire replacement
        /// before committing any of it. Workers have no checkpoint or queue access.
        typealias ReviewLane = PianoHandSurfaceConstraints.ReviewLane

        static func verifyBridge(
            edges: Int, width: Int, subdivisions: Int = 256,
            accept: @escaping @Sendable (Int, Int, inout ReviewLane) throws -> Bool
        ) async throws -> Bool {
            try Task.checkCancellation()
            guard edges > 0, width > 0, subdivisions >= 2 else { return false }
            let steps = subdivisions - 1, count = edges * steps, lanes = min(width, count)
            let valid = try await withThrowingTaskGroup(of: Bool.self) { group in
                for lane in 0..<lanes {
                    group.addTask {
                        var state = ReviewLane()
                        for i in stride(from: lane, to: count, by: lanes) {
                            if Task.isCancelled { return false }
                            guard try accept(i / steps, i % steps + 1, &state) else { return false }
                        }
                        return true
                    }
                }
                for try await accepted in group where !accepted {
                    group.cancelAll()
                    return false
                }
                return true
            }
            try Task.checkCancellation()
            return valid
        }

        struct MissingSplice: Error {}
        struct StudyGap: Error, Encodable {
            let clip: Int, edge: Int, step: Int
            let time: Double
            let measurement: Measurement
        }

        /// Visit the first pose and each subsequent interval with its right endpoint exactly once.
        /// A failed interval is not publishable. Keep one measured witness for each failed interior.
        static func checkStudyEdges(frameCount: Int, width: Int,
                                    inspect: @escaping @Sendable (Int, Int, inout ReviewLane) throws -> Void) async throws -> [StudyGap] {
            guard frameCount >= 2 else { throw Failure.input("No study interval") }
            var gaps: [StudyGap] = []
            var endpoints = ReviewLane()
            do { try inspect(0, 0, &endpoints) } catch let gap as StudyGap { gaps.append(gap) }
            for edge in 0..<(frameCount - 1) {
                do { try inspect(edge, 256, &endpoints) } catch let gap as StudyGap { gaps.append(gap) }
                do {
                    let clear = try await verifyBridge(edges: 1, width: width) { _, step, lane in
                        try inspect(edge, step, &lane)
                        return true
                    }
                    guard clear else { throw Failure.input("Incomplete study audit") }
                } catch let gap as StudyGap { gaps.append(gap) }
            }
            return gaps
        }

        func studyGaps(_ publication: Publication, request: Request, started: ContinuousClock.Instant,
                       maximumSeconds: Double) async throws -> [StudyGap] {
            var gaps: [StudyGap] = []
            let width = min(8, ProcessInfo.processInfo.activeProcessorCount)
            for (clipIndex, clip) in publication.clips.enumerated() {
                let validation = try clip.binding.poseValidation()
                let paths = try clip.binding.jointPaths()
                gaps += try await Self.checkStudyEdges(frameCount: clip.frames.count, width: width) { edge, step, lane in
                    try Task.checkCancellation()
                    guard Self.seconds(started.duration(to: .now)) < maximumSeconds else { throw Failure.budgetExceeded }
                    let a = clip.frames[edge], b = clip.frames[edge + 1]
                    let time = a.time + (b.time - a.time) * (Double(step) / 256)
                    let p = try step == 0 ? a : step == 256 ? b
                        : RecitalPoseSampling.interpolate(a, b, at: time, using: validation)
                    let measured = try self.playbackMeasurement(p, paths: paths, request: request) {
                        try $0.review(values: [], lane: &lane)
                    }
                    guard measured.passesGeometry, measured.covers(request.events, at: p.time) else {
                        throw StudyGap(clip: clipIndex, edge: edge, step: step, time: p.time, measurement: measured)
                    }
                }
            }
            try Task.checkCancellation()
            return gaps
        }

        func generate(request: Request, stage: LoadedRecitalStage, budget: Budget,
                      spreadIDs: Set<String> = [], spread: Double = 0.05, preserving: Request? = nil,
                      preparing: Set<String> = [], onSplice: ((ClosedRange<Double>) -> Void)? = nil,
                      checkpoint: ((Checkpoint.Record) throws -> Void)? = nil) async throws -> Report {
            try budget.validate()
            let kind = RecitalNativeMotionGeneration.eventVersion
            if !preparing.isEmpty {
                let complete = Set(request.events.filter {
                    request.window.contains($0.start) && request.window.contains($0.end)
                }.map(\.id))
                guard checkpoint == nil, preserving == nil, stage.configuration.scope == .localResearch,
                      preparing.isSubset(of: complete) else {
                    throw Failure.input("Preparation requires complete local research strokes, without checkpoint or plan splice")
                }
            }
            guard stage.configuration.physicalIdentity == request.identities.physicalConfiguration,
                  let assets = stage.assets, stage.nativeImportContract != nil else { throw Failure.missingBinding }
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            let validation = try binding.poseValidation()
            let paths = try binding.jointPaths()
            let morphs = try capturedMorphs(binding: binding, assets: assets)
            let started = ContinuousClock.now
            @Sendable func mayContinue() -> Bool { Self.seconds(started.duration(to: .now)) < budget.maximumSeconds }
            func checkBudget() throws {
                try Task.checkCancellation()
                guard mayContinue() else { throw Failure.budgetExceeded }
            }
            let hands = try eventHands()
            var proposal = try RecitalEventMotion.candidate(hands, request: request, geometry: stage.geometry,
                duration: request.duration, spreadIDs: spreadIDs, spread: spread, checkBudget: checkBudget)
            let times = proposal.map(\.time)
            guard let first = proposal.first, first.time == request.window.lowerBound,
                  times.last == request.window.upperBound else { throw Failure.input("Incomplete event grid") }
            @Sendable func eventSample(_ frame: RecitalEventMotion.Sample) throws -> Sample {
                let instant = ContinuousClock.now
                let (native, original, encoded, timings) = try inspect(
                    frame.values, request: request, at: frame.time, prepared: instant, solved: instant, started: instant)
                let valid = original.passesGeometry && encoded.passesGeometry
                return .init(time: frame.time, role: valid ? "timed-candidate" : "timed-diagnostic", values: frame.values,
                    iterations: 0, termination: valid ? "sampleGeometryPassed" : "sampleGeometryFailed",
                    acceptedStepCount: 0, candidateEligibility: valid ? .eventSample : .eventRejected,
                    wallSeconds: Self.seconds(instant.duration(to: .now)), timings: timings, solverDiagnostics: nil,
                    solverContactDistanceMeters: nil, solverPointTargetDistanceMeters: nil, pose: native,
                    preconversionMeasurement: original, encodedPoseMeasurement: encoded)
            }
            @Sendable func midpoint(_ a: Sample, _ b: Sample) throws -> InterpolationSample {
                try Task.checkCancellation()
                guard let lower = a.time, let upper = b.time else { throw Failure.input("Untimed event") }
                let time = (lower + upper) / 2
                guard lower < time, time < upper else { throw Failure.input("No representable midpoint") }
                guard RecitalEventMotion.canConnect(hands, from: a.values, to: b.values, elapsed: upper - lower)
                else { throw Failure.input("No rate-feasible transition between event poses") }
                let pose = try RecitalPoseSampling.interpolate(
                    boundPose(a.pose, time: lower, paths: paths, morphs: morphs),
                    boundPose(b.pose, time: upper, paths: paths, morphs: morphs),
                    at: time, using: validation)
                let observation = try playbackMeasurement(pose, paths: paths, request: request)
                return .init(time: time, lowerTime: lower, upperTime: upper, measurement: observation, failure: nil)
            }
            if let prior = preserving {
                try Task.checkCancellation()
                guard prior.identities.score == request.identities.score,
                      prior.identities.physicalConfiguration == request.identities.physicalConfiguration,
                      prior.duration == request.duration, prior.window == request.window,
                      prior.events.count == request.events.count else { throw Failure.input("Different source clock") }
                var release = -Double.infinity
                for (a, b) in zip(prior.events, request.events) where a != b {
                    guard a.id == b.id, a.hand == b.hand, a.midi == b.midi, a.attackEventIDs == b.attackEventIDs,
                          a.start == b.start, a.strike == b.strike, a.release == b.release, a.end == b.end,
                          a.finger != b.finger else { throw Failure.input("Not an isolated fingering change") }
                    release = max(release, b.end)
                }
                guard release.isFinite else { throw Failure.input("No changed digits") }
                guard Self.seconds(started.duration(to: .now)) < budget.maximumSeconds else { throw Failure.budgetExceeded }
                let original = try RecitalEventMotion.candidate(hands, request: prior, geometry: stage.geometry,
                    duration: prior.duration, checkBudget: checkBudget)
                guard original.map(\.time) == times else { throw Failure.input("Different event grid") }
                var joined = false
                for i in original.indices.dropFirst() {
                    try Task.checkCancellation()
                    guard Self.seconds(started.duration(to: .now)) < budget.maximumSeconds else { throw Failure.budgetExceeded }
                    guard original[i - 1].time > release else { continue }
                    let a = proposal[i - 1], b = original[i]
                    guard RecitalEventMotion.canConnect(hands, from: a.values, to: b.values, elapsed: b.time - a.time)
                    else { continue }
                    let left = try eventSample(a), right = try eventSample(b)
                    guard left.eventVerified(for: request.events), right.eventVerified(for: request.events),
                          try midpoint(left, right).acceptedInterior(for: request.events) != nil else { continue }
                    let from = try boundPose(left.pose, time: a.time, paths: paths, morphs: morphs)
                    let to = try boundPose(right.pose, time: b.time, paths: paths, morphs: morphs)
                    let clear = try await Self.verifyBridge(edges: 1, width: min(8, ProcessInfo.processInfo.activeProcessorCount)) { _, step, _ in
                        guard Self.seconds(started.duration(to: .now)) < budget.maximumSeconds else { throw Failure.budgetExceeded }
                        let time = from.time + (to.time - from.time) * (Double(step) / 256)
                        let pose = try RecitalPoseSampling.interpolate(from, to, at: time, using: validation)
                        let m = try self.playbackMeasurement(pose, paths: paths, request: request)
                        return m.passesGeometry && m.covers(request.events, at: time)
                    }
                    guard clear else { continue }
                    proposal.replaceSubrange(i..., with: original[i...])
                    onSplice?(a.time...b.time)
                    joined = true
                    break
                }
                guard joined else { throw MissingSplice() }
            }
            let path = proposal
            var context = Report.EventContext(duration: request.duration,
                                              solveSeconds: Self.seconds(started.duration(to: .now)))
            let scheduledPositions = Dictionary(uniqueKeysWithValues: times.enumerated().map { ($0.element, $0.offset) })
            var samples: [Sample] = [], failures: [FailedSample] = []
            try checkpoint?(.header(.init(
                report: report(kind: kind, request: request, budget: budget, samples: [], failures: [], interpolation: [],
                               context: context),
                scheduledTimes: times, initialValues: first.values)))
            // Look ahead through one mechanical stroke. A future result is not a committed
            // sample. A complete checked corridor can replace rejected or adjacent
            // verified frames; the exact original remains the queue identity.
            var pendingCorrection = ArraySlice<Sample>()
            var capacity = 30_000 - path.count
            var checkedSupports: [Double: InterpolationSample] = [:]
            var withinBudget: Bool { mayContinue() }
            let width = min(8, ProcessInfo.processInfo.activeProcessorCount)
            func queueCorrection(_ replacements: [Sample], _ checks: [InterpolationSample]) -> Sample? {
                guard let first = replacements.first else { return nil }
                for edge in checks { checkedSupports[edge.lowerTime] = edge }
                pendingCorrection = replacements.dropFirst()
                return first
            }
            func reviewed(_ source: Sample, next: [Sample?]) async throws -> Sample {
                if let queued = pendingCorrection.popFirst() {
                    let initial = queued.originalEventRejection?.values ?? queued.originalSupportValues ?? queued.values
                    guard queued.time == source.time, initial == source.values
                    else { throw Failure.input("Mismatched support correction") }
                    return queued
                }
                guard source.candidateEligibility == .eventRejected, let time = source.time,
                      let i = scheduledPositions[time], i > 0,
                      let left = samples.last, left.time == path[i - 1].time,
                      left.originalEventRejection == nil, left.eventVerified(for: request.events) else { return source }
                let tail = next.prefix { $0?.candidateEligibility == .eventRejected }
                let count = tail.count + 1
                guard next.count >= count, let right = next[count - 1],
                      right.time == path[i + count].time, right.eventVerified(for: request.events) else { return source }
                let rejected = [source] + tail.compactMap { $0 }
                let previous = try await source.attemptingCorrection {
                    guard withinBudget else { return nil }
                    let frames = path[(i - 1)...(i + count)]
                    let support = try RecitalEventMotion.heldSupport(frames, events: request.events) ??
                        (count > 2 ? RecitalEventMotion.supportBridge(
                            frames, hands: hands, request: request, geometry: stage.geometry) : nil)
                    let proposal: [RecitalEventMotion.Sample]?
                    if let support {
                        proposal = support
                    } else {
                        proposal = try await materialCandidates(
                            rejected, between: path[i - 1], and: path[i + count], hands: hands,
                            request: request, geometry: stage.geometry, paths: paths, morphs: morphs, validation: validation,
                            canContinue: mayContinue)
                    }
                    guard let proposal, proposal.count == count else { return nil }
                    let controls = [path[i - 1]] + proposal + [path[i + count]]
                    for (a, b) in zip(controls, controls.dropFirst()) {
                        guard RecitalEventMotion.canConnect(hands, from: a.values, to: b.values, elapsed: b.time - a.time)
                        else { return nil }
                    }
                    var adjusted: [Sample] = []
                    for (original, frame) in zip(rejected, proposal) {
                        try Task.checkCancellation()
                        guard withinBudget, original.time == frame.time else { return nil }
                        let candidate = try eventSample(frame)
                        guard candidate.eventVerified(for: request.events) else { return nil }
                        // The outer review preserves the first rejection.
                        let stamped = adjusted.isEmpty ? candidate : try await original.attemptingCorrection { candidate }
                        adjusted.append(stamped)
                    }
                    // Reserve the existing interpolation allowance only for a complete path.
                    let available = capacity
                    var committed = false
                    defer { if !committed { capacity = available } }
                    var checks: [InterpolationSample] = []
                    let segment = [left] + adjusted + [right]
                    for (a, b) in zip(segment, segment.dropFirst()) {
                        guard withinBudget else { return nil }
                        let raw = try midpoint(a, b)
                        let edge = try await auditedInterval(a, b, checking: raw)
                        guard edge.acceptedInterior(for: request.events) != nil else { return nil }
                        checks.append(edge)
                    }
                    // Include support subdivision knots in the playback path.
                    var sequence = [left]
                    for (edge, end) in zip(checks, segment.dropFirst()) {
                        sequence.append(contentsOf: edge.repair?.knots ?? [])
                        sequence.append(end)
                    }
                    let poses = try sequence.map { sample in
                        guard let time = sample.time else { throw Failure.input("Untimed support") }
                        return try boundPose(sample.pose, time: time, paths: paths, morphs: morphs)
                    }
                    guard try await verifyCorrectedPoses(poses, request: request, paths: paths, validation: validation,
                        width: width, canContinue: mayContinue), withinBudget else { return nil }
                    committed = true
                    return queueCorrection(adjusted, checks)
                }
                guard previous.candidateEligibility == .eventRejected, withinBudget else { return previous }
                return try await previous.attemptingCorrection {
                    guard let trial = try await arrivalCorrection(after: left, rejected: rejected,
                        before: Array(next.dropFirst(count - 1)), request: request, paths: paths, morphs: morphs,
                        validation: validation, hands: hands, width: width, capacity: capacity,
                        canContinue: mayContinue, inspectSample: eventSample, inspectEdge: midpoint),
                          withinBudget else { return nil }
                    var adjusted = trial.samples
                    for i in adjusted.indices.dropFirst() {
                        let original = trial.originals[i], replacement = trial.samples[i]
                        if original.candidateEligibility == .eventRejected {
                            adjusted[i] = try await original.attemptingCorrection { replacement }
                        } else if original.values != replacement.values {
                            adjusted[i].originalSupportValues = original.values
                        }
                    }
                    capacity -= trial.addedKnots
                    return queueCorrection(adjusted, trial.edges)
                }
            }
            let auditStart = ContinuousClock.now
            try await Self.orderedAudits(path, width: width, lookAhead: RecitalEventMotion.strokeDivisions,
                                         evaluate: eventSample) { frame in
                if Self.seconds(started.duration(to: .now)) >= budget.maximumSeconds {
                    failures.append(.init(time: frame.time, reason: "Generation budget exhausted; remaining window has no output"))
                    try checkpoint?(.failure(failures.last!))
                    return false
                }
                try checkpoint?(.attempt(.init(time: frame.time, role: "event-pose-audit", initialValues: frame.values)))
                return true
            } commit: { frame, result, next in
                switch result {
                case .success(let original):
                    let sample = try await reviewed(original, next: next)
                    samples.append(sample)
                    try checkpoint?(.sample(sample))
                case .failure(let error):
                    if error is CancellationError { throw error }
                    let failure = FailedSample(time: frame.time, reason: String(describing: error))
                    failures.append(failure)
                    try checkpoint?(.failure(failure))
                }
            }
            context.endpointAuditSeconds = Self.seconds(auditStart.duration(to: .now))
            func auditedInterval(_ a: Sample, _ b: Sample, checking value: InterpolationSample) async throws -> InterpolationSample {
                var original = value
                guard original.measurement?.passesGeometry == false else { return original }
                let start = RecitalEventMotion.Sample(time: original.lowerTime, values: a.values)
                let end = RecitalEventMotion.Sample(time: original.upperTime, values: b.values)
                var errors: [String] = []
                func accept(_ proposed: [RecitalEventMotion.Sample]) throws -> Bool {
                    guard proposed.count <= capacity else { return false }
                    var knots = [Sample]()
                    for frame in proposed {
                        try Task.checkCancellation()
                        guard withinBudget else { return false }
                        let knot = try eventSample(frame)
                        guard knot.eventVerified(for: request.events) else { return false }
                        knots.append(knot)
                    }
                    let segment = [a] + knots + [b]
                    var checks = [InterpolationSample]()
                    for (left, right) in zip(segment, segment.dropFirst()) {
                        guard withinBudget else { return false }
                        let check = try midpoint(left, right)
                        guard check.acceptedInterior(for: request.events)?.isEmpty == true else { return false }
                        checks.append(check)
                    }
                    guard withinBudget else { return false }
                    var checked = original
                    checked.repair = .init(knots: knots, midpoints: checks)
                    guard checked.acceptedInterior(for: request.events) != nil else { return false }
                    original = checked
                    capacity -= knots.count
                    return true
                }
                for count in 1...3 where count <= capacity {
                    do {
                        if let proposed = try RecitalEventMotion.refine(
                            start, end, hands: hands, request: request, geometry: stage.geometry, inserting: count),
                            try accept(proposed) { return original }
                        guard withinBudget else { return original }
                    } catch is CancellationError { throw CancellationError() }
                    catch { errors.append("Refinement \(count): \(error)") }
                }
                if capacity > 0, withinBudget, let observation = original.measurement {
                    do {
                        if let bridge = try await materialCandidates(
                            [], between: start, and: end, hands: hands, request: request, geometry: stage.geometry,
                            paths: paths, morphs: morphs, validation: validation, canContinue: mayContinue,
                            heldBody: (original.time, observation, capacity)),
                            try accept(bridge) { return original }
                        guard withinBudget else { return original }
                    } catch is CancellationError { throw CancellationError() }
                    catch { errors.append("Held material refinement: \(error)") }
                }
                if !errors.isEmpty { original.failure = errors.joined(separator: "; ") }
                return original
            }
            var interpolated: [InterpolationSample] = []
            let timed = samples.filter(\.isTimedCandidate)
            typealias Edge = (a: Sample, b: Sample, lower: Double, upper: Double, time: Double)
            let edges = zip(timed, timed.dropFirst()).compactMap { a, b -> Edge? in
                guard let lower = a.time, let upper = b.time,
                      Self.consecutiveSamples(lower, upper, scheduledPositions: scheduledPositions)
                else { return nil }
                let time = (lower + upper) / 2
                return lower < time && time < upper ? (a, b, lower, upper, time) : nil
            }
            let approved = checkedSupports
            let midStart = ContinuousClock.now
            try await Self.orderedAudits(edges, width: width) { edge in
                if let prior = approved[edge.lower] { return prior }
                return try midpoint(edge.a, edge.b)
            } begin: { edge in
                if withinBudget { return true }
                failures.append(.init(time: edge.time, reason: "Interpolation audit budget exhausted"))
                try checkpoint?(.failure(failures.last!))
                return false
            } commit: { edge, result, _ in
                // Only the serial owner proposes repairs and spends the knot budget.
                let checked: InterpolationSample
                do {
                    let raw = try result.get()
                    checked = raw.repair != nil ? raw : try await auditedInterval(edge.a, edge.b, checking: raw)
                } catch is CancellationError { throw CancellationError() }
                catch {
                    checked = .init(time: edge.time, lowerTime: edge.lower, upperTime: edge.upper,
                                    measurement: nil, failure: String(describing: error))
                }
                interpolated.append(checked)
                try checkpoint?(.interpolation(checked))
            }
            if !preparing.isEmpty {
                let original = report(kind: kind, request: request, budget: budget, samples: samples,
                    failures: failures, interpolation: interpolated, context: context)
                (samples, interpolated) = try await reviewedPreparation(in: original, request: request, focus: preparing,
                    hands: hands, paths: paths, morphs: morphs, validation: validation, width: width,
                    canContinue: mayContinue, sample: eventSample, edge: midpoint)
            }
            context.intervalAuditSeconds = Self.seconds(midStart.duration(to: .now))
            return report(kind: kind, request: request, budget: budget, samples: samples,
                          failures: failures, interpolation: interpolated, context: context)
        }

        static func sampleTimes(events: [Event], window: ClosedRange<Double>,
                                maximumInterval: Double) throws -> [Double] {
            guard window.lowerBound.isFinite, window.upperBound.isFinite,
                  window.lowerBound >= 0, window.lowerBound < window.upperBound,
                  maximumInterval.isFinite, maximumInterval > 0 else { throw Failure.input("Time grid") }
            var boundaries = Set([window.lowerBound, window.upperBound])
            for event in events {
                for time in [event.start, event.strike, event.release, event.end] where window.contains(time) {
                    boundaries.insert(time)
                }
            }
            return try subdivide(boundaries, maximumInterval: maximumInterval)
        }

        static func subdivide(_ boundaries: Set<Double>, maximumInterval: Double) throws -> [Double] {
            let ordered = boundaries.sorted()
            guard let start = ordered.first, ordered.count >= 2, ordered.count <= 30_000,
                  start >= 0, ordered.allSatisfy(\.isFinite),
                  maximumInterval.isFinite, maximumInterval > 0 else { throw Failure.input("Time grid") }
            var result = [start]
            for (start, end) in zip(ordered, ordered.dropFirst()) {
                let steps = ceil((end - start) / maximumInterval)
                guard steps.isFinite, steps <= 30_000, Double(result.count) + steps <= 30_000 else {
                    throw Failure.input("Frame budget")
                }
                let count = max(1, Int(steps))
                if count > 1 {
                    for i in 1..<count { result.append(start + (end - start) * Double(i) / Double(count)) }
                }
                result.append(end)
            }
            guard zip(result, result.dropFirst()).allSatisfy({ $0.0 < $0.1 }) else {
                throw Failure.input("Unrepresentable musical sample grid")
            }
            return result
        }

        static func candidateEligibility(termination: PianoHandContactSolver.Termination,
                                         acceptedStepCount: Int) -> CandidateEligibility {
            switch termination {
            case .initialSurfaceNotClear: return .entryRejected
            case .residualThresholdsReached: return .converged
            default: return acceptedStepCount > 0 ? .acceptedUpdate : .noAcceptedUpdate
            }
        }

        /// Only real candidates can join a run. Entry rejection remains a diagnostic
        /// even when moving candidates on either side would hide a repeated posture.
        static func candidateRuns(_ samples: [Sample], scheduledPositions: [Double: Int]) -> [[Sample]] {
            var result: [[Sample]] = [], run: [Sample] = []
            func close() {
                if !run.isEmpty { result.append(run); run = [] }
            }
            for sample in samples {
                guard let time = sample.time else { continue }
                guard sample.isTimedCandidate, scheduledPositions[time] != nil else { close(); continue }
                if let previous = run.last?.time,
                   !consecutiveSamples(previous, time, scheduledPositions: scheduledPositions) { close() }
                run.append(sample)
            }
            close()
            return result
        }

        /// A missing mechanical-boundary solve is a gap even when its neighbours
        /// are closer together than the nominal maximum frame interval.
        static func consecutiveSamples(_ lower: Double, _ upper: Double,
                                       scheduledPositions: [Double: Int]) -> Bool {
            guard let a = scheduledPositions[lower], let b = scheduledPositions[upper] else { return false }
            return b == a + 1
        }

        private func recordedSolve(request: Request, time: Double?, initial: [Double], budget: Budget,
                                   samples: inout [Sample], failures: inout [FailedSample],
                                   checkpoint: ((Checkpoint.Record) throws -> Void)?) throws -> Sample? {
            try checkpoint?(.attempt(.init(time: time,
                role: time == nil ? "untimed-entry-preparation" : "timed-solve-attempt", initialValues: initial)))
            let sample: Sample
            do { sample = try solve(request: request, time: time, initial: initial, budget: budget) }
            catch is CancellationError { throw CancellationError() }
            catch {
                let failure = FailedSample(time: time, reason: String(describing: error))
                failures.append(failure)
                try checkpoint?(.failure(failure))
                return nil
            }
            samples.append(sample)
            // Cancellation after a complete solve must not discard its finished evidence.
            try checkpoint?(.sample(sample))
            return sample
        }

        func solve(request: Request, time: Double?, initial: [Double], budget: Budget) throws -> Sample {
            let started = ContinuousClock.now
            let seconds = time ?? request.window.lowerBound
            let depths = request.pianoMotion.keyDepths(at: seconds)
            let keys = try keyboard.keys.map { try keyboard.posedKey(midi: $0.midi, depth: depths[$0.midi - 21]) }
            let active = time == nil ? [] : request.events.filter { $0.start <= seconds && seconds <= $0.end }
            let contacts = try active.map { event -> PianoHandContactSolver.Contact in
                try pad(event).contact(cap: keys[event.midi - 21].cap)
            }
            var targets: [PianoHandContactSolver.PointTarget] = []
            for hand in RecitalSkinSurface.Hand.allCases where !active.contains(where: { $0.hand == hand }) {
                guard let next = request.events.first(where: { $0.hand == hand && $0.start >= seconds }) else { continue }
                let pad = try pad(next)
                let key = keys[next.midi - 21]
                let reference = try pad.measure(surfaces: rig.skin.deform(rig.rest), cap: key.cap)
                let triangle = pad.triangles[reference.triangleIndex]
                let weights = reference.capContact.skinBarycentric
                let source = [triangle.x, triangle.y, triangle.z].enumerated().flatMap { slot, index in
                    pad.material[index].influences.map {
                        PianoHandKinematics.Influence(joint: $0.joint, localPosition: $0.localPosition,
                                                      weight: $0.weight * weights[slot])
                    }
                }
                let previousEnd = request.events.filter { $0.hand == hand && $0.end < next.start }
                    .map(\.end).max() ?? request.window.lowerBound
                let span = next.start - previousEnd
                let fraction = time == nil ? 0 : (span > 0 ? min(1, max(0, (seconds - previousEnd) / span)) : 1)
                let lift = budget.hoverHeightMeters * (1 - fraction)
                targets.append(.init(point: .init(influences: source),
                    target: reference.capContact.point + SIMD3<Double>(0, lift, 0)))
            }
            let clearance = clearanceGeometry(keys: keys)
            let engine = self
            let surface = try constraints(keys: reviewKeys(depths)) { values in
                let worlds = try engine.kinematics.pose(values: values, points: []).worldMatrices
                let pose = try engine.rig.nativePose(worlds: worlds)
                return try engine.rig.skin.deform(pose).flatMap(\.positions)
            }
            let prepared = ContinuousClock.now
            let solution = try PianoHandContactSolver.solve(kinematics: kinematics, initial: initial,
                contacts: contacts, clearanceGeometry: clearance, modelToContact: rig.modelToContact,
                pointTargets: targets, maximumIterations: budget.maximumIterations,
                surfaceConstraints: time == nil ? nil : surface)
            let solved = ContinuousClock.now
            let (stored, measured, encodedMeasurement, timings) = try inspect(
                solution.values, request: request, at: seconds, prepared: prepared, solved: solved, started: started)
            let eligibility = Self.candidateEligibility(termination: solution.termination,
                                                        acceptedStepCount: solution.steps.count)
            let diagnostics = SolverDiagnostics(solution, initialValues: initial)
            return .init(time: time,
                role: time == nil ? "untimed-entry-preparation" : (eligibility.hasCandidate ? "timed-candidate" : "timed-diagnostic"),
                values: solution.values, iterations: solution.iterations, termination: String(describing: solution.termination),
                acceptedStepCount: solution.steps.count, candidateEligibility: eligibility,
                wallSeconds: Self.seconds(started.duration(to: .now)), timings: timings,
                solverDiagnostics: diagnostics,
                solverContactDistanceMeters: solution.maximumContactDistanceMeters,
                solverPointTargetDistanceMeters: solution.maximumPointTargetDistanceMeters,
                pose: stored, preconversionMeasurement: measured, encodedPoseMeasurement: encodedMeasurement)
        }
        // Equivalent only inside one inspect call: rig, score, key travel, time and
        // predicted control points are identical. deform(_:) reads these fields,
        // not the optional RealityKit transforms. Never reuse across samples.
        static func sameSkinInputs(_ a: RecitalSkinSurface.Pose, _ b: RecitalSkinSurface.Pose) -> Bool {
            func equal(_ x: simd_float4x4, _ y: simd_float4x4) -> Bool {
                for c in 0..<4 {
                    for r in 0..<4 where x[c][r].bitPattern != y[c][r].bitPattern { return false }
                }
                return true
            }
            guard a.jointNames == b.jointNames, a.jointTransforms.count == b.jointTransforms.count,
                  equal(a.modelToOutput, b.modelToOutput), a.morphWeights.count == b.morphWeights.count
            else { return false }
            for (id, weights) in a.morphWeights {
                guard let other = b.morphWeights[id], weights.count == other.count else { return false }
                for (key, value) in weights where other[key]?.bitPattern != value.bitPattern { return false }
            }
            return zip(a.jointTransforms, b.jointTransforms).allSatisfy { equal($0, $1) }
        }

        private func inspect(_ values: [Double], request: Request, at seconds: Double,
                             prepared: ContinuousClock.Instant, solved: ContinuousClock.Instant,
                             started: ContinuousClock.Instant) throws -> (NativePose, Measurement, Measurement, SolveTimings) {
            let evaluation = try kinematics.pose(values: values, points: materials)
            let output = try rig.nativeOutput(worlds: evaluation.worldMatrices)
            let native = output.surface
            let core = evaluation.pointPositions.map {
                let p = rig.modelToContact * SIMD4($0, 1)
                return SIMD3(p.x, p.y, p.z)
            }
            let evaluated = ContinuousClock.now
            let keys = try reviewKeys(request.pianoMotion.keyDepths(at: seconds))
            let measured = try measure(native: native, core: core, request: request, time: seconds, keys: keys)
            let preMeasured = ContinuousClock.now
            let stored = NativePose(jointNames: native.jointNames, joints: output.joints)
            let encodedNative = try nativePose(joints: stored.joints, names: stored.jointNames)
            try Task.checkCancellation()
            let reused = Self.sameSkinInputs(native, encodedNative)
            let encodedMeasurement = reused ? measured
                : try measure(native: encodedNative, core: core, request: request, time: seconds, keys: keys)
            let encodedMeasured = ContinuousClock.now
            let timings = SolveTimings(
                keyAndConstraintPreparationSeconds: Self.seconds(started.duration(to: prepared)),
                coreSolveSeconds: Self.seconds(prepared.duration(to: solved)),
                terminalEvaluationAndNativeSeconds: Self.seconds(solved.duration(to: evaluated)),
                preconversionMeasurementSeconds: Self.seconds(evaluated.duration(to: preMeasured)),
                encodedReconstructionAndMeasurementSeconds: Self.seconds(preMeasured.duration(to: encodedMeasured)),
                reusedPreconversionReview: reused)
            return (stored, measured, encodedMeasurement, timings)
        }


        /// Actual bound rest at two diagnostic timestamps. This only exercises
        /// the JSON/loader/sampler contract and must never be registered as playing motion.
        func restContractDiagnostic(report: Report, stage: LoadedRecitalStage,
                                    sourceMotionSHA256: String) throws -> ResearchExport {
            guard stage.configuration.scope == .localResearch, let assets = stage.assets,
                  stage.nativeImportContract != nil,
                  report.identities.physicalConfiguration == stage.configuration.physicalIdentity,
                  report.requestedWindow.count == 2, report.requestedWindow[0] < report.requestedWindow[1],
                  RecitalSpatialAssets.isDigest(sourceMotionSHA256) else { throw Failure.missingBinding }
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            let morphs = try capturedMorphs(binding: binding, assets: assets)
            let times = try Self.sampleTimes(events: report.events,
                window: report.requestedWindow[0]...report.requestedWindow[1],
                maximumInterval: report.budget.maximumFrameInterval)
            guard times.count >= 2 else { throw Failure.input("Diagnostic rest interval") }
            let frames = times.prefix(2).map {
                RecitalCompleteMotionDocument.Pose(time: $0, joints: binding.joints.map(\.rest), morphs: morphs)
            }
            return .init(title: "Rain rest contract diagnostic — not a performance", identities: report.identities,
                provenance: .init(sourceMotionSHA256: sourceMotionSHA256,
                    method: "Actual trusted native rest; JSON/loader/sampler diagnostic only",
                    morphs: "Unchanged captured named native weights",
                    limitations: ["Not solver outputs or timed playing frames. Never register this diagnostic as a performance."]),
                maximumFrameInterval: (times[1] - times[0]).nextUp, binding: binding, frames: frames)
        }

        /// Export only actual timed samples. A failed solve's measured residuals remain
        /// in the source report; a missing/invalid native pose splits the authored range.
        func publication(report: Report, stage: LoadedRecitalStage, title: String) throws -> Publication {
            try publication(report: report, stage: stage, title: title, writtenDigest: nil)
        }

        func publication(source: WrittenReport, stage: LoadedRecitalStage, title: String) throws -> Publication {
            try publication(report: source.report, stage: stage, title: title, writtenDigest: source.sha256)
        }

        private func publication(report: Report, stage: LoadedRecitalStage, title: String,
                                 writtenDigest: String?) throws -> Publication {
            guard (report.kind == "native-timed-solve/v1" && report.eventContext == nil) ||
                    (report.kind == "native-event/v3" && report.eventContext != nil),
                  report.identities.physicalConfiguration == stage.configuration.physicalIdentity,
                  let assets = stage.assets, stage.nativeImportContract != nil else { throw Failure.missingBinding }
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            let validation = try binding.poseValidation()
            let paths = try binding.jointPaths()
            let restMorphs = try capturedMorphs(binding: binding, assets: assets)
            var encodedDigest = writtenDigest
            guard report.requestedWindow.count == 2,
                  report.requestedWindow[0].isFinite, report.requestedWindow[1].isFinite,
                  report.requestedWindow[0] < report.requestedWindow[1] else { throw Failure.input("Reported sample window") }
            let window = report.requestedWindow[0]...report.requestedWindow[1]
            let times: [Double]
            if let context = report.eventContext {
                guard context.duration.isFinite, context.duration >= window.upperBound else {
                    throw Failure.input("Event context")
                }
                times = try RecitalEventMotion.times(report.events, within: 0...context.duration)
                    .filter { window.contains($0) }
            } else {
                times = try Self.sampleTimes(events: report.events, window: window,
                                             maximumInterval: report.budget.maximumFrameInterval)
            }
            var reviewed: [ClosedRange<Double>: [Sample]] = [:]
            for edge in report.interpolationSamples {
                guard let interior = edge.acceptedInterior(for: report.events) else { continue }
                guard reviewed.updateValue(interior, forKey: edge.lowerTime...edge.upperTime) == nil else {
                    throw Failure.input("Duplicate interval audit")
                }
            }
            let scheduledPositions = Dictionary(uniqueKeysWithValues: times.enumerated().map { ($0.element, $0.offset) })
            var runs: [[RecitalCompleteMotionDocument.Pose]] = []
            var run: [RecitalCompleteMotionDocument.Pose] = []
            var rejected: [FailedSample] = []
            func closeRun() {
                if !run.isEmpty { runs.append(run); run = [] }
            }
            for sample in report.samples {
                guard let time = sample.time else { continue }
                if !sample.isTimedCandidate {
                    rejected.append(.init(time: time,
                        reason: "Diagnostic only: \(sample.candidateEligibility.rawValue); \(sample.termination)"))
                } else if scheduledPositions[time] == nil {
                    rejected.append(.init(time: time, reason: "Unscheduled musical sample"))
                }
            }
            func validatedPose(_ sample: Sample) throws -> RecitalCompleteMotionDocument.Pose {
                guard let time = sample.time else { throw Failure.input("Missing event time") }
                let pose = try boundPose(sample.pose, time: time, paths: paths, morphs: restMorphs)
                try validation.validate(pose)
                return pose
            }
            for candidates in Self.candidateRuns(report.samples, scheduledPositions: scheduledPositions) {
                for sample in candidates {
                    guard let time = sample.time else { throw Failure.input("Untimed candidate run") }
                    var interior: [Sample] = []
                    if report.eventContext != nil {
                        guard sample.eventVerified(for: report.events) else {
                            closeRun()
                            rejected.append(.init(time: time, reason: "Event pose failed native geometry review"))
                            continue
                        }
                        if let previous = run.last?.time {
                            if let knots = reviewed[previous...time] {
                                interior = knots
                            } else {
                                closeRun()
                                rejected.append(.init(time: (previous + time) / 2,
                                                      reason: "Missing or failed geometric midpoint audit"))
                            }
                        }
                    }
                    do {
                        let endpoint = try validatedPose(sample)
                        if !interior.isEmpty { run.append(contentsOf: try interior.map(validatedPose)) }
                        run.append(endpoint)
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        closeRun()
                        rejected.append(.init(time: time, reason: String(describing: error)))
                    }
                }
                closeRun()
            }
            var clips: [ResearchExport] = []
            for run in runs {
                guard run.count >= 2 else {
                    rejected.append(.init(time: run.first?.time, reason: "Isolated solved sample has no continuous authored interval"))
                    continue
                }
                let first = run[0]
                if report.eventContext != nil,
                   !report.events.contains(where: { first.time <= $0.start && $0.end <= run[run.count - 1].time }) {
                    rejected.append(.init(time: first.time, reason: "No complete physical note in event interval"))
                    continue
                }
                let moves = run.dropFirst().contains { pose in
                    zip(first.joints, pose.joints).contains {
                        $0.0.position != $0.1.position || $0.0.rotation != $0.1.rotation
                    }
                }
                guard moves else {
                    rejected.append(.init(time: first.time, reason: "Constant posture is not a generated playing clip"))
                    continue
                }
                let maximumGap = zip(run, run.dropFirst()).map { $0.1.time - $0.0.time }.max()!
                let sourceDigest =
                    try encodedDigest ?? RecitalStageResources.digest(canonicalReportBytes(report))
                encodedDigest = sourceDigest
                clips.append(.init(title: "\(title) · \(clips.count + 1)", identities: report.identities,
                    provenance: .init(sourceMotionSHA256: sourceDigest,
                        method: report.eventContext == nil
                            ? "PianoHandContactSolver with native skinned material and complete key surfaces"
                            : "Native joint event fit; sampled posed-key, pad and self-intersection checks",
                        morphs: "Unchanged captured named native weights",
                        limitations: report.remainingRequirements + [
                            "Per-time solver termination, contact residuals, original-face witnesses and failed windows are in source report \(sourceDigest).",
                            "Research-only candidate; measured quality failures are visible and have not been waived."
                        ]), maximumFrameInterval: maximumGap.nextUp, binding: binding, frames: run))
            }
            return .init(clips: clips, rejectedFrames: rejected)
        }

        /// No solver iteration or frame is authored here. This isolates Float TRS
        /// round-trip errors before an expensive continuous solve is attempted.
        func bindingProbe(report: Report, stage: LoadedRecitalStage) throws -> BindingProbe {
            guard report.identities.physicalConfiguration == stage.configuration.physicalIdentity,
                  let assets = stage.assets, stage.nativeImportContract != nil else {
                return .init(identities: report.identities, binding: nil, entries: [],
                             failure: "No verified actual native binding is available")
            }
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            let validation = try binding.poseValidation()
            let paths = try binding.jointPaths()
            let morphs = try capturedMorphs(binding: binding, assets: assets)
            var entries: [BindingProbe.Entry] = []
            func failed(_ label: String, values: [Double]?, error: Error) -> BindingProbe.Entry {
                .init(label: label, parameterValues: values, pose: nil, fixedChannelDifferences: [],
                      matrixDifferences: [], maximumMaterialDifference: nil, bindingFailure: nil,
                      failure: String(describing: error))
            }
            func audit(_ native: RecitalSkinSurface.Pose, stored: NativePose, label: String, values: [Double]?) throws
                -> (BindingProbe.Entry, RecitalCompleteMotionDocument.Pose) {
                try Task.checkCancellation()
                let pose = try boundPose(stored, time: 0, paths: paths, morphs: morphs)
                var channels: [BindingProbe.ChannelDifference] = []
                for (joint, value) in zip(binding.joints, pose.joints) {
                    func compare(_ channel: String, _ expected: [Double], _ actual: [Double]) {
                        if expected != actual {
                            channels.append(.init(joint: joint.name, channel: channel,
                                expected: expected, actual: actual,
                                expectedFloatBits: expected.map { Float($0).bitPattern },
                                actualFloatBits: actual.map { Float($0).bitPattern }))
                        }
                    }
                    compare("scale", joint.rest.scale, value.scale)
                    if joint.anatomicalParent == nil { compare("position", joint.rest.position, value.position) }
                }
                var bindingFailure: String?
                do { try validation.validate(pose) }
                catch is CancellationError { throw CancellationError() }
                catch { bindingFailure = String(describing: error) }
                let restored = try nativePose(joints: pose.joints, names: paths)
                guard native.jointNames == restored.jointNames else { throw Failure.unsupportedPose }
                var matrices: [BindingProbe.MatrixDifference] = []
                for i in native.jointNames.indices {
                    var error = 0.0
                    for column in 0..<4 {
                        for row in 0..<4 {
                            error = max(error, abs(Double(native.jointTransforms[i][column][row]) -
                                                   Double(restored.jointTransforms[i][column][row])))
                        }
                    }
                    if error > 0 {
                        matrices.append(.init(joint: native.jointNames[i], maximumAbsoluteElementDifference: error))
                    }
                }
                let before = try rig.skin.deform(native).flatMap(\.positions)
                let after = try rig.skin.deform(restored).flatMap(\.positions)
                guard before.count == after.count, before.count == materials.count else {
                    throw Failure.input("Native round-trip material mapping")
                }
                var worst: (index: Int, distance: Double)?
                for i in before.indices {
                    let distance = simd_distance(SIMD3<Double>(before[i]), SIMD3<Double>(after[i]))
                    if worst == nil || distance > worst!.distance { worst = (i, distance) }
                }
                var material: BindingProbe.MaterialDifference?
                if let worst {
                    guard let part = materialParts.first(where: {
                        ($0.globalVertexOffset..<($0.globalVertexOffset + $0.sourceVertexIndices.count)).contains(worst.index)
                    }) else { throw Failure.input("Original round-trip vertex identity") }
                    let a = before[worst.index], b = after[worst.index]
                    material = .init(sourceModelID: part.sourceModelID, sourcePartID: part.sourcePartID,
                        sourceVertex: part.sourceVertexIndices[worst.index - part.globalVertexOffset],
                        sourcePosition: [a.x, a.y, a.z], restoredPosition: [b.x, b.y, b.z],
                        distanceMeters: worst.distance)
                }
                return (.init(label: label, parameterValues: values, pose: stored,
                    fixedChannelDifferences: channels, matrixDifferences: matrices,
                    maximumMaterialDifference: material, bindingFailure: bindingFailure, failure: nil), pose)
            }
            func evaluate(_ values: [Double], label: String) throws -> RecitalCompleteMotionDocument.Pose? {
                do {
                    let worlds = try kinematics.pose(values: values, points: []).worldMatrices
                    let output = try rig.nativeOutput(worlds: worlds)
                    let stored = NativePose(jointNames: output.surface.jointNames, joints: output.joints)
                    let result = try audit(output.surface, stored: stored, label: label, values: values)
                    entries.append(result.0)
                    return result.1
                } catch is CancellationError { throw CancellationError() }
                catch { entries.append(failed(label, values: values, error: error)); return nil }
            }
            do {
                let output = rig.nativeRest
                let stored = NativePose(jointNames: output.surface.jointNames, joints: output.joints)
                entries.append(try audit(output.surface, stored: stored, label: "captured-native-rest", values: nil).0)
            }
            catch is CancellationError { throw CancellationError() }
            catch { entries.append(failed("captured-native-rest", values: nil, error: error)) }
            let zero = Array(repeating: 0.0, count: parameters.count)
            let a = try evaluate(zero, label: "zero-parameter-native-pose")
            var perturbed = zero
            guard let parameter = parameters.firstIndex(where: { $0.range.upperBound > 0 || $0.range.lowerBound < 0 }) else {
                throw Failure.input("No nonzero parameter for native binding diagnostic")
            }
            perturbed[parameter] = parameters[parameter].range.upperBound > 0
                ? min(0.01, parameters[parameter].range.upperBound)
                : max(-0.01, parameters[parameter].range.lowerBound)
            let b = try evaluate(perturbed, label: "single-parameter-perturbation-diagnostic-only")
            if let a, let b {
                do {
                    let endpoint = RecitalCompleteMotionDocument.Pose(time: 1, joints: b.joints, morphs: b.morphs)
                    let middle = try RecitalPoseSampling.interpolate(a, endpoint, at: 0.5, using: validation)
                    let native = try nativePose(joints: middle.joints, names: paths)
                    let stored = NativePose(jointNames: paths, joints: middle.joints)
                    entries.append(try audit(native, stored: stored, label: "shared-sampler-midpoint-diagnostic-only", values: nil).0)
                } catch is CancellationError { throw CancellationError() }
                catch { entries.append(failed("shared-sampler-midpoint-diagnostic-only", values: nil, error: error)) }
            }
            for (index, sample) in report.samples.enumerated() {
                _ = try evaluate(sample.values, label: "actual-probe-sample-\(index)-\(sample.role)")
            }
            return .init(identities: report.identities, binding: binding, entries: entries, failure: nil)
        }

        private func pad(_ event: Event) throws -> RecitalNativeHandRig.FingerPad {
            guard let value = pads.first(where: { $0.hand == event.hand && $0.finger == event.finger }) else {
                throw Failure.input("Missing actual pad for \(event.id)")
            }
            return value
        }

        private func clearanceGeometry(keys: [RecitalPianoContactSurface.PosedKey]) -> PianoHandContactSolver.ClearanceGeometry {
            var groups: [PianoHandContactSolver.ClearanceGroup] = []
            for (part, offset) in zip(rig.skin.parts, partOffsets) {
                let vertices = Array(offset..<(offset + part.positions.count))
                for index in keys.indices { groups.append(.init(pointIndices: vertices, surfaceIndex: index)) }
            }
            return .init(points: materials, groups: groups, surfaces: keys.map(\.surface))
        }

        private func reviewKeys(_ depths: [Float]) throws -> [ReviewKey] {
            guard depths.count == restingKeys.count else { throw Failure.input("Keyboard depth count") }
            var keys = restingKeys
            for i in depths.indices where depths[i] != 0 {
                keys[i] = try RecitalPianoContactSurface.reviewKey(restingKeys[i], depth: depths[i])
            }
            return keys
        }

        private func constraints(keys: [ReviewKey],
                                 vertices: @escaping @Sendable ([Double]) throws -> [SIMD3<Float>]) throws -> PianoHandSurfaceConstraints {
            try .init(topology: contactTopology, keys: keys.map(\.body), nativeVertices: vertices)
        }

        typealias SurfaceAudit = (PianoHandSurfaceConstraints) throws -> PianoHandSurfaceConstraints.Snapshot

        private func measure(native: RecitalSkinSurface.Pose, core: [SIMD3<Double>],
                             request: Request, time: Double, keys: [ReviewKey],
                             audit: SurfaceAudit = { try $0.review(values: []) }) throws -> Measurement {
            let surfaces = try rig.skin.deform(native), actual = surfaces.flatMap(\.positions)
            guard actual.count == core.count else { throw Failure.input("Core/native vertex mapping") }
            let verifier = try constraints(keys: keys) { _ in actual }
            let trace = try audit(verifier).trace
            let frontRail = try keyboard.frontRail.review(vertices: actual, triangles: triangles)
            let contacts = try request.events.filter { $0.start <= time && time <= $0.end }.map { event in
                let region = try pad(event), cap = keys[event.midi - 21].cap
                let predicted = region.vertices.map { core[partOffsets[$0.part] + $0.index] }
                let a = try PianoHandContactSolver.measureContact(vertices: predicted, triangles: region.triangles, cap: cap)
                let b = try region.measure(surfaces: surfaces, cap: cap)
                return ContactMeasurement(occurrenceID: event.id, hand: event.hand.rawValue, finger: event.finger,
                    midi: event.midi, depth: keys[event.midi - 21].depth,
                    coreDistanceMeters: a.capContact.distanceMeters, nativeDistanceMeters: b.capContact.distanceMeters,
                    coreProjectionInside: a.projectionInside, nativeProjectionInside: b.projectionInside,
                    coreNormalDot: simd_dot(a.normal, a.capContact.geometricNormal),
                    nativeNormalDot: simd_dot(b.normal, b.capContact.geometricNormal),
                    coreNormalY: a.normal.y, nativeNormalY: b.normal.y,
                    compactTriangleIndex: b.triangleIndex,
                    sourceModelID: region.sourceFaces[b.triangleIndex].part.modelID,
                    sourcePartID: region.sourceFaces[b.triangleIndex].part.partID,
                    sourceTriangle: region.sourceFaces[b.triangleIndex].triangle,
                    sourceKeyCapTriangle: keyboard.keys[event.midi - 21].capTriangleIndices[b.capContact.triangleIndex])
            }
            return .init(maximumCoreNativeDifferenceMeters: zip(core, actual).map {
                simd_distance($0.0, SIMD3<Double>($0.1))
            }.max() ?? 0, lowestCoreVertexY: core.map(\.y).min() ?? .infinity,
                lowestNativeVertexY: Double(actual.map(\.y).min() ?? .infinity),
                highestKeyCapY: keys.map(\.highest).max() ?? -.infinity,
                contacts: contacts, surface: .init(trace, frontRail: frontRail))
        }

        func playbackMeasurement(
            _ pose: RecitalCompleteMotionDocument.Pose, paths: [String], request: Request,
            audit: SurfaceAudit = { try $0.review(values: []) }
        ) throws -> Measurement {
            let geometry = try playbackGeometry(joints: pose.joints, names: paths)
            return try measure(native: geometry.native, core: geometry.core, request: request, time: pose.time,
                               keys: reviewKeys(request.pianoMotion.keyDepths(at: pose.time)), audit: audit)
        }

        func playbackGeometry(joints: [RecitalCompleteMotionDocument.JointTransform], names: [String])
            throws -> (native: RecitalSkinSurface.Pose, core: [SIMD3<Double>]) {
            let native = try nativePose(joints: joints, names: names)
            return (native, try doublePositions(nativeLocals: native.jointTransforms))
        }

        private func nativePose(joints: [RecitalCompleteMotionDocument.JointTransform],
                                names: [String]) throws -> RecitalSkinSurface.Pose {
            let rest = rig.rest
            guard joints.count == names.count, names.count == rest.jointNames.count,
                  joints.allSatisfy(\.isValid) else { throw Failure.unsupportedPose }
            let locals: [simd_float4x4]
            if names == rest.jointNames {
                locals = joints.map { $0.nativeTransform.matrix }
            } else {
                var indices = [String: Int](minimumCapacity: names.count)
                for (i, name) in names.enumerated() {
                    guard indices.updateValue(i, forKey: name) == nil else { throw Failure.unsupportedPose }
                }
                locals = try rest.jointNames.map { name in
                    guard let i = indices[name] else { throw Failure.unsupportedPose }
                    return joints[i].nativeTransform.matrix
                }
            }
            return .init(jointNames: rest.jointNames, jointTransforms: locals,
                morphWeights: rest.morphWeights, modelToOutput: rest.modelToOutput)
        }

        private func boundPose(_ native: NativePose, time: Double, paths: [String],
                               morphs: [[Double]]) throws -> RecitalCompleteMotionDocument.Pose {
            guard native.jointNames.count == native.joints.count,
                  Set(native.jointNames).count == native.jointNames.count,
                  Set(native.jointNames) == Set(paths) else { throw Failure.unsupportedPose }
            let byName = Dictionary(uniqueKeysWithValues: zip(native.jointNames, native.joints))
            return .init(time: time, joints: try paths.map {
                guard let joint = byName[$0] else { throw Failure.unsupportedPose }
                return joint
            }, morphs: morphs)
        }

        private func capturedMorphs(binding: RecitalCompleteMotionDocument.Binding,
                                    assets: RecitalSpatialAssets) throws -> [[Double]] {
            try binding.morphs.map { row -> [Double] in
                guard let spec = assets.meshes.first(where: { $0.source == row.source }) else {
                    throw Failure.input("Missing bound native morph part")
                }
                let names = Set(spec.morphChannels.map(\.nativeName))
                let groups = rig.rest.morphWeights.filter {
                    $0.key.hasPrefix(spec.native.modelID + "/") && Set($0.value.keys) == names
                }
                guard groups.count == 1, let weights = groups.first?.value else {
                    throw Failure.input("Ambiguous captured native morph group")
                }
                let channels = Dictionary(uniqueKeysWithValues: spec.morphChannels.map { ($0.name, $0.nativeName) })
                return try row.names.map {
                    guard let native = channels[$0], let value = weights[native], value.isFinite else {
                        throw Failure.input("Missing captured morph channel")
                    }
                    return Double(value)
                }
            }
        }

        /// Independent Double accumulation for local TRS decoded by nativePose, in captured order.
        private func doublePositions(nativeLocals: [simd_float4x4]) throws -> [SIMD3<Double>] {
            var worlds: [simd_double4x4] = []
            worlds.reserveCapacity(playbackSkinColumns.count)
            for (i, joint) in rig.skin.joints.enumerated() {
                worlds.append((joint.parent.map { worlds[$0] } ?? matrix_identity_double4x4) *
                              Self.doubleMatrix(nativeLocals[playbackSkinColumns[i]]))
            }
            var positions: [SIMD3<Double>] = []
            positions.reserveCapacity(playbackMaterial.count)
            for (i, point) in playbackMaterial.enumerated() {
                if i % 1024 == 0 { try Task.checkCancellation() }
                var result = SIMD4<Double>.zero
                for influence in point.influences {
                    result += influence.weight * (worlds[influence.joint] * influence.localPosition)
                }
                let p = playbackToOutput * SIMD4(result.x, result.y, result.z, 1)
                positions.append(SIMD3(p.x, p.y, p.z))
            }
            return positions
        }

        private func report(kind: String, request: Request, budget: Budget, samples: [Sample],
                            failures: [FailedSample], interpolation: [InterpolationSample],
                            context: Report.EventContext? = nil) -> Report {
            .init(kind: kind, identities: request.identities, requestedWindow: [request.window.lowerBound, request.window.upperBound],
                events: context == nil ? request.events.filter { $0.start <= request.window.upperBound } : request.events,
                budget: budget,
                parameters: parameters.map { .init(joint: $0.joint, axis: [$0.axis.x, $0.axis.y, $0.axis.z],
                    minimumRadians: $0.range.lowerBound, maximumRadians: $0.range.upperBound) },
                materialParts: materialParts, regions: regions,
                samples: samples, failures: failures, interpolationSamples: interpolation,
                remainingRequirements: [
                    "Research candidates include measured failures; no complete-performance acceptance.",
                    "preconversionMeasurement precedes local-TRS encoding; encodedPoseMeasurement rechecks the exact nativeTransform matrices used by publication.",
                    context == nil
                        ? "Only legacy convergence or an accepted solver update is eligible."
                        : "The event grid resolves strokes at eighths and fills gaps to 100 ms. Only the wall-clock limit in budget applies; per-sample iterations and step counts refer to the unused legacy solver.",
                    "Interpolation audit samples the shared \(RecitalPoseSampling.interpolation) sampler at interval midpoints only.",
                    "Front-rail evidence covers sampled original hand and rail facets only; it does not change key or candidate acceptance.",
                    "No continuous collision proof, hand/body containment, calibrated natural-domain acceptance or GPU vertex readback.",
                    "Fixed captured morph weights; shoulder/elbow/wrist parameters do not establish full-body, seat or pedal-foot quality.",
                    "No real-time native presentation, music synchronization, sustained 60 FPS or professional visual/listening acceptance."
                ], eventContext: context)
        }

        // 只修改已经通过且没有修复节点的小段；攻击以原生已证指腹为目标。
        // 握住的音、旁键和另一只手，以未改的键深时钟复核。
        private func reviewedPreparation(
            in report: Report, request: Request, focus: Set<String>, hands: [RecitalEventMotion.Hand],
            paths: [String], morphs: [[Double]], validation: RecitalCompleteMotionDocument.Binding.PoseValidation,
            width: Int, canContinue: @escaping @Sendable () -> Bool,
            sample inspect: (RecitalEventMotion.Sample) throws -> Sample,
            edge midpoint: (Sample, Sample) throws -> InterpolationSample
        ) async throws -> (samples: [Sample], edges: [InterpolationSample]) {
            typealias Motion = RecitalEventMotion
            var samples = report.samples
            var edges = report.interpolationSamples
            guard report.failures.isEmpty, samples.count > 2, canContinue() else { return (samples, edges) }
            let frames = samples.compactMap { s in s.time.map { Motion.Sample(time: $0, values: s.values) } }
            guard frames.count == samples.count else { return (samples, edges) }
            let at = Dictionary(uniqueKeysWithValues: frames.enumerated().map { ($0.element.time, $0.offset) })
            let edgeAt = Dictionary(uniqueKeysWithValues: edges.enumerated().map { ($0.element.lowerTime, $0.offset) })
            let focused = request.events.filter { focus.contains($0.id) }

            func pose(_ sample: Sample) throws -> RecitalCompleteMotionDocument.Pose {
                guard let time = sample.time else { throw Failure.input("Untimed preparation") }
                return try boundPose(sample.pose, time: time, paths: paths, morphs: morphs)
            }
            func skin(_ sample: Sample) throws -> [RecitalSkinSurface.Surface] {
                try rig.skin.deform(playbackGeometry(joints: pose(sample).joints, names: paths).native)
            }
            func pad(_ event: Event, _ surface: [RecitalSkinSurface.Surface], at time: Double) throws -> SIMD3<Double> {
                let key = event.midi - 21
                let depth = request.pianoMotion.keyDepths(at: time)[key]
                let rest = restingKeys[key]
                let cap = depth == 0 ? rest.cap : try RecitalPianoContactSurface.reviewKey(rest, depth: depth).cap
                let region = try self.pad(event)
                return try region.measure(surfaces: surface, cap: cap).capContact.skinPoint
            }
            var destinations: [String: SIMD3<Double>] = [:]
            var guides = Array(repeating: [Motion.Preparation](), count: hands.count)
            for (t, requested) in Dictionary(grouping: focused, by: \.start).sorted(by: { $0.key < $1.key }) {
                try Task.checkCancellation()
                guard canContinue() else { return (report.samples, report.interpolationSamples) }
                guard let i = at[t], i > 0 else { continue }
                let measured = samples[i].encodedPoseMeasurement
                guard measured.covers(request.events, at: t) else { continue }
                let accepted = Set(measured.contacts.filter {
                    $0.nativeDistanceMeters <= Measurement.contactLimit && $0.nativeProjectionInside
                        && $0.nativeNormalDot <= -0.2 && ($0.nativeNormalY ?? 1) <= -0.2
                }.map(\.occurrenceID))
                let ready = Set(requested.map(\.id)).intersection(accepted)
                guard !ready.isEmpty else { continue }
                let native = try skin(samples[i])
                for j in hands.indices {
                    let batch = Motion.preparation(request.events, hand: hands[j], at: frames[i], ready: ready)
                    for g in batch { destinations[g.event.id] = try pad(g.event, native, at: t) }
                    guides[j].append(contentsOf: batch)
                }
            }
            let attackAnchors = Set(guides.flatMap { $0 }.map { $0.event.start })
            guard !attackAnchors.isEmpty else { return (samples, edges) }

            for i in frames.indices.dropFirst().dropLast() {
                try Task.checkCancellation()
                guard canContinue() else { return (report.samples, report.interpolationSamples) }
                let t = frames[i].time
                guard !attackAnchors.contains(t) else { continue }
                let approaching = guides.map { group -> [Motion.Preparation] in
                    let available = group.filter { $0.before < t && t < $0.event.start }
                    guard let first = available.map({ $0.event.start }).min() else { return [] }
                    return available.filter { $0.event.start == first }
                }
                let events = approaching.flatMap { $0 }.map(\.event)
                guard !events.isEmpty, frames[i - 1].time < t, t < frames[i + 1].time,
                      let a = edgeAt[frames[i - 1].time], let b = edgeAt[t],
                      edges[a].upperTime == t, edges[b].upperTime == frames[i + 1].time,
                      edges[a].acceptedInterior(for: request.events)?.isEmpty == true,
                      edges[b].acceptedInterior(for: request.events)?.isEmpty == true,
                      samples[i - 1].eventVerified(for: request.events),
                      samples[i].eventVerified(for: request.events),
                      samples[i + 1].eventVerified(for: request.events),
                      samples[i].originalEventRejection == nil, samples[i].originalSupportValues == nil
                else { continue }
                let original = samples[i]
                let x = frames[i]
                let left = Motion.Sample(time: frames[i - 1].time, values: samples[i - 1].values)
                let right = Motion.Sample(time: frames[i + 1].time, values: samples[i + 1].values)
                func distances(_ sample: Sample) throws -> [Double] {
                    let surface = try skin(sample)
                    return try events.map { event in
                        guard let destination = destinations[event.id] else { throw Failure.missingBinding }
                        let v = try pad(event, surface, at: t) - destination
                        return v.x * v.x + v.z * v.z
                    }
                }
                let reference = try distances(original)
                var options = [[[Double]]]()
                for j in hands.indices {
                    let r = 27*j..<27*(j+1)
                    let original = Array(x.values[r])
                    var parts = [original]
                    for wrist in [false, true] {
                        if let f = Motion.preparedSample(x, left: left, right: right, hand: hands[j],
                            events: request.events, guides: approaching[j], wrist: wrist) {
                            let v = Array(f.values[r])
                            if !parts.contains(v) { parts.append(v) }
                        }
                    }
                    options.append(parts)
                }
                var ranked: [(sample: Sample, benefit: Double, wrist: Double)] = []
                for l in options[0].indices {
                    for r in options[1].indices where l + r > 0 {
                        try Task.checkCancellation()
                        guard canContinue() else { return (report.samples, report.interpolationSamples) }
                        let values = options[0][l] + options[1][r]
                        guard Motion.canConnect(hands, from: left.values, to: values, elapsed: t - left.time),
                              Motion.canConnect(hands, from: values, to: right.values, elapsed: right.time - t)
                        else { continue }
                        let f = Motion.Sample(time: t, values: values)
                        let candidate: Sample
                        do { candidate = try inspect(f) }
                        catch PianoHandKinematics.Failure.invalidValue(_) { continue }
                        guard candidate.eventVerified(for: request.events) else { continue }
                        let improvement = zip(reference, try distances(candidate)).map { $0 - $1 }
                        guard improvement.allSatisfy({ $0 >= 0 }) else { continue }
                        let benefit = improvement.reduce(0, +)
                        guard benefit > 0 else { continue }
                        let armTravel = hands.enumerated().reduce(0.0) { total, element in
                            let (j, h) = element
                            let previous = Motion.preparationState(h, x, side: j).p
                            let chosen = Motion.preparationState(h, f, side: j).p
                            return total + simd_length_squared(chosen - previous)
                        }
                        ranked.append((candidate, benefit, armTravel))
                    }
                }
                // 距实际预备点的改善先逐指保留；同量纲比较总改善和腕位改动。
                ranked.sort { $0.benefit - $0.wrist > $1.benefit - $1.wrist }
                for trial in ranked where trial.benefit > trial.wrist {
                    guard canContinue() else { return (report.samples, report.interpolationSamples) }
                    var candidate = trial.sample
                    let before = try midpoint(samples[i - 1], candidate)
                    let after = try midpoint(candidate, samples[i + 1])
                    guard before.acceptedInterior(for: request.events)?.isEmpty == true,
                          after.acceptedInterior(for: request.events)?.isEmpty == true else { continue }
                    let poses = try [samples[i - 1], candidate, samples[i + 1]].map(pose)
                    guard try await verifyCorrectedPoses(poses, request: request, paths: paths, validation: validation,
                        width: width, canContinue: canContinue), canContinue() else { continue }
                    candidate.originalSupportValues = original.values
                    samples[i] = candidate
                    edges[a] = before
                    edges[b] = after
                    break
                }
            }
            guard canContinue() else { return (report.samples, report.interpolationSamples) }
            return (samples, edges)
        }

        private static func doubleMatrix(_ m: simd_float4x4) -> simd_double4x4 {
            .init(SIMD4<Double>(m[0]), SIMD4<Double>(m[1]), SIMD4<Double>(m[2]), SIMD4<Double>(m[3]))
        }

        private static func seconds(_ duration: Duration) -> Double {
            let value = duration.components
            return Double(value.seconds) + Double(value.attoseconds) / 1e18
        }
    }
}

extension RecitalNativeMotionGeneration.Engine {
    private typealias MaterialGeneration = RecitalNativeMotionGeneration

    private struct Face: Hashable {
        let key, part, index: Int
    }

    private func ordered(_ a: Face, _ b: Face) -> Bool {
        a.key != b.key ? a.key < b.key : (a.part != b.part ? a.part < b.part : a.index < b.index)
    }
    private func owns(_ event: MaterialGeneration.Event, _ face: Face) -> Bool {
        guard keyboard.keys.indices.contains(face.key), parts.indices.contains(face.part),
              parts[face.part].triangles.contains(face.index) else { return false }
        let part = rig.skin.parts[face.part]
        guard part.hand == event.hand else { return false }
        let semantic = Set(rig.semantics.chain(event.hand).digits[event.finger - 1])
        let ids = triangles[face.index]
        let first = partOffsets[face.part]
        return (0..<3).allSatisfy { i in
            let start = (ids[i] - first) * part.influencesPerVertex
            return part.influences[start..<start + part.influencesPerVertex]
                .allSatisfy { $0.weight == 0 || semantic.contains(rig.skin.joints[$0.joint].name) }
        }
    }

    private func materialFaces(_ observation: MaterialGeneration.Measurement, at time: Double,
                               events: [MaterialGeneration.Event]) -> Set<Face>? {
        guard observation.covers(events, at: time), observation.surface.skinStatus == "clear",
            observation.surface.crossingPairs.isEmpty, observation.surface.issues.isEmpty,
            !observation.surface.keyWitnesses.isEmpty, observation.passesContacts
        else { return nil }
        var result = Set<Face>()
        for w in observation.surface.keyWitnesses {
            let k = w.midi - 21
            // Trace.triangle is global within both compact hands, not part-local.
            guard keyboard.keys.indices.contains(k), parts.indices.contains(w.part),
                parts[w.part].triangles.contains(w.compactTriangleIndex),
                w.depthLowerBoundMeters > 0
            else { return nil }
            result.insert(.init(key: k, part: w.part, index: w.compactTriangleIndex))
        }
        return result
    }

    private struct ArrivalCorrection {
        let originals: [MaterialGeneration.Sample]
        let samples: [MaterialGeneration.Sample]
        let edges: [MaterialGeneration.InterpolationSample]
        let addedKnots: Int
    }

    private func verifyCorrectedPoses(
        _ poses: [RecitalCompleteMotionDocument.Pose], request: MaterialGeneration.Request,
        paths: [String], validation: RecitalCompleteMotionDocument.Binding.PoseValidation,
        width: Int, canContinue: @escaping @Sendable () -> Bool
    ) async throws -> Bool {
        try await Self.verifyBridge(edges: poses.count - 1, width: width) { i, step, lane in
            guard canContinue() else { return false }
            let a = poses[i], b = poses[i + 1]
            let time = a.time + (b.time - a.time) * (Double(step) / 256)
            let pose = try RecitalPoseSampling.interpolate(a, b, at: time, using: validation)
            let m = try self.playbackMeasurement(pose, paths: paths, request: request) {
                try $0.review(values: [], lane: &lane)
            }
            return m.passesGeometry && m.covers(request.events, at: time)
        }
    }

    private func arrivalCorrection(
        after left: MaterialGeneration.Sample, rejected: [MaterialGeneration.Sample],
        before following: [MaterialGeneration.Sample?], request: MaterialGeneration.Request,
        paths: [String], morphs: [[Double]], validation: RecitalCompleteMotionDocument.Binding.PoseValidation,
        hands: [RecitalEventMotion.Hand], width: Int, capacity: Int,
        canContinue: @escaping @Sendable () -> Bool,
        inspectSample: (RecitalEventMotion.Sample) throws -> MaterialGeneration.Sample,
        inspectEdge: (MaterialGeneration.Sample, MaterialGeneration.Sample) throws -> MaterialGeneration.InterpolationSample
    ) async throws -> ArrivalCorrection? {
        typealias E = RecitalEventMotion
        try Task.checkCancellation()
        guard canContinue(), let begin = left.time, let nextTime = following.first.flatMap({ $0?.time })
        else { return nil }
        let safeTail = following.prefix {
            $0?.originalEventRejection == nil && $0?.eventVerified(for: request.events) == true
        }.prefix(3).compactMap { $0 }
        guard safeTail.count == 3, let last = safeTail.last?.time else { return nil }
        var witnessed = Set<Face>()
        for old in rejected {
            guard let time = old.time,
                  let faces = materialFaces(old.preconversionMeasurement, at: time, events: request.events),
                  faces == materialFaces(old.encodedPoseMeasurement, at: time, events: request.events)
            else { return nil }
            witnessed.formUnion(faces)
        }
        guard !witnessed.isEmpty,
              let arrival = E.supportedMaterialArrival(request.events, between: begin, and: nextTime, through: last,
                  owns: { event in witnessed.allSatisfy { owns(event, $0) } }) else { return nil }

        let original = [left] + rejected + safeTail
        let authors = original.compactMap { s in s.time.map { E.Sample(time: $0, values: s.values) } }
        guard authors.count == original.count,
              let seed = try proposeMaterialArrival(arrival, original: authors, request: request, paths: paths,
                  morphs: morphs, hands: hands, warmStart: true, canContinue: canContinue)
        else { return nil }
        // Reuse actual native evidence at an unchanged author time. Clear
        // midpoints need no proposal; the final gate still measures every 256th.
        var observed = Dictionary(uniqueKeysWithValues: original.compactMap { s in s.time.map { ($0, s) } })
        func inspect(_ f: E.Sample) throws -> MaterialGeneration.Sample {
            try Task.checkCancellation()
            guard canContinue() else { throw MaterialGeneration.Failure.budgetExceeded }
            let cached = observed[f.time].flatMap { $0.values == f.values ? $0 : nil }
            let sample = try cached ?? inspectSample(f)
            guard sample.eventVerified(for: request.events)
            else { throw MaterialGeneration.Failure.input("Unverified arrival node") }
            observed[f.time] = sample
            return sample
        }
        let seedSamples = try seed.map(inspect)
        var trial = [seed[0]]
        for i in 0..<(seed.count - 1) {
            try Task.checkCancellation()
            guard canContinue() else { return nil }
            let a = seed[i], b = seed[i + 1]
            if try inspectEdge(seedSamples[i], seedSamples[i + 1]).acceptedInterior(for: request.events) == nil {
                for j in 1...3 {
                    let u = Double(j) / 4
                    trial.append(.init(time: a.time + (b.time - a.time) * u,
                        values: zip(a.values, b.values).map { $0 + ($1 - $0) * u }))
                }
            }
            trial.append(b)
        }
        let added = trial.count - seed.count
        guard added <= capacity, canContinue() else { return nil }
        let fitted: [E.Sample]
        if added == 0 { fitted = trial }
        else {
            guard let proposal = try proposeMaterialArrival(arrival, original: trial, request: request,
                paths: paths, morphs: morphs, hands: hands, warmStart: false, canContinue: canContinue)
            else { return nil }
            fitted = proposal
        }
        guard fitted.map(\.time) == trial.map(\.time), fitted.first?.values == left.values,
              fitted.last?.values == original.last?.values else { return nil }

        let verified = try fitted.map(inspect)
        var edges: [MaterialGeneration.InterpolationSample] = []
        var start = 0
        for author in authors.dropFirst() {
            try Task.checkCancellation()
            guard canContinue(),
                  let end = verified[(start + 1)...].firstIndex(where: { $0.time == author.time })
            else { return nil }
            var outer = try inspectEdge(verified[start], verified[end])
            if end > start + 1 {
                let child = try (start..<end).map { try inspectEdge(verified[$0], verified[$0 + 1]) }
                outer.repair = .init(knots: Array(verified[(start + 1)..<end]), midpoints: child)
            }
            guard outer.acceptedInterior(for: request.events) != nil else { return nil }
            edges.append(outer)
            start = end
        }
        let poses = try zip(verified, fitted).map {
            try boundPose($0.pose, time: $1.time, paths: paths, morphs: morphs)
        }
        guard try await verifyCorrectedPoses(poses, request: request, paths: paths, validation: validation,
            width: width, canContinue: canContinue), canContinue() else { return nil }
        let previous = Array(original.dropFirst().dropLast())
        let replacement = previous.compactMap { $0.time.flatMap { observed[$0] } }
        guard replacement.count == previous.count else { return nil }
        return .init(originals: previous, samples: replacement, edges: edges, addedKnots: added)
    }

    /// Only confirmed, uniquely owned key-body intrusions permit changes.
    /// The existing author and midpoint audit decides acceptance.
    func materialCandidates(
        _ rejected: [RecitalNativeMotionGeneration.Sample],
        between previous: RecitalEventMotion.Sample, and next: RecitalEventMotion.Sample,
        hands: [RecitalEventMotion.Hand], request: RecitalNativeMotionGeneration.Request, geometry: PianoGeometry,
        paths: [String], morphs: [[Double]],
        validation: RecitalCompleteMotionDocument.Binding.PoseValidation,
        canContinue: @escaping @Sendable () -> Bool,
        heldBody: (Double, RecitalNativeMotionGeneration.Measurement, Int)? = nil
    ) async throws -> [RecitalEventMotion.Sample]? {
        typealias Motion = RecitalEventMotion
        typealias G = RecitalNativeMotionGeneration
        func faces(_ observation: G.Measurement, at time: Double) -> Set<Face>? {
            materialFaces(observation, at: time, events: request.events)
        }
        if let (time, observation, available) = heldBody {
            guard previous.time < time, time < next.time else { return nil }
            let width = min(8, ProcessInfo.processInfo.activeProcessorCount)
            func canConnect(_ f: [Motion.Sample]) -> Bool {
                zip(f, f.dropFirst()).allSatisfy { a, b in
                    Motion.canConnect(hands, from: a.values, to: b.values, elapsed: b.time - a.time)
                }
            }
            func pose(_ f: Motion.Sample) throws -> RecitalCompleteMotionDocument.Pose {
                try boundPose(f.native(rig: rig, kinematics: kinematics), time: f.time, paths: paths, morphs: morphs)
            }
            @Sendable func verified(_ poses: [RecitalCompleteMotionDocument.Pose], edge: Int, step: Int,
                                    subdivisions: Int) throws -> Bool {
                guard canContinue() else { return false }
                let a = poses[edge], b = poses[edge + 1]
                let t = a.time + (b.time - a.time) * (Double(step) / Double(subdivisions))
                let p = try RecitalPoseSampling.interpolate(a, b, at: t, using: validation)
                let measured = try playbackMeasurement(p, paths: paths, request: request)
                return measured.passesGeometry && measured.covers(request.events, at: t)
            }
            // A positive intrusion can suggest a detour even if another face
            // only grazes a boundary. The old pose remains rejected; no
            // unresolved observation is admissible on the replacement.
            if observation.covers(request.events, at: time), observation.passesContacts,
               observation.surface.skinStatus == "clear", observation.surface.crossingPairs.isEmpty,
               let transfer = Motion.transfer(events: request.events, between: previous.time, and: next.time,
                   witnesses: observation.surface.keyWitnesses, issues: observation.surface.issues,
                   owns: { event, midi, part, face in
                       owns(event, .init(key: midi - 21, part: part, index: face))
                   }) {
                guard canContinue(), let knots = try Motion.refine(previous, next, hands: hands, request: request,
                    geometry: geometry, inserting: 1, detour: transfer) else { return nil }
                let frames = [previous] + knots + [next]
                guard canConnect(frames) else { return nil }
                let segment = try frames.map(pose)
                guard try await Self.verifyBridge(edges: segment.count - 1, width: width, accept: { i, step, _ in
                    try verified(segment, edge: i, step: step, subdivisions: 256)
                }), canContinue() else { return nil }
                return knots
            }
            guard available >= 2, let observed = faces(observation, at: time),
                  previous.values.count == 54, next.values.count == 54 else { return nil }
            let held = request.events.filter { $0.strike <= previous.time && next.time <= $0.release }
            let byKey = Dictionary(grouping: observed, by: \.key)
            var groups = [(G.Event, Set<Face>)]()
            for (key, faces) in byKey.sorted(by: { $0.key < $1.key }) {
                let candidates = held.filter { event in
                    event.midi == key + 21 && faces.allSatisfy { owns(event, $0) }
                }
                guard candidates.count == 1, let event = candidates.first else { return nil }
                let witnesses = observation.surface.keyWitnesses.filter { $0.midi == event.midi }.sorted {
                    $0.depthUpperBoundMeters == $1.depthUpperBoundMeters
                        ? $0.compactTriangleIndex < $1.compactTriangleIndex
                        : $0.depthUpperBoundMeters > $1.depthUpperBoundMeters
                }
                groups.append((event, Set(witnesses.prefix(4).map {
                    .init(key: key, part: $0.part, index: $0.compactTriangleIndex)
                })))
            }
            guard (1...2).contains(groups.count), Set(groups.map { $0.0.hand.rawValue }).count == groups.count
            else { return nil }
            var frames = [previous] + (1...2).map { i in
                let u = Double(i) / 3
                return Motion.Sample(time: previous.time + (next.time - previous.time) * u,
                    values: zip(previous.values, next.values).map { $0 * (1 - u) + $1 * u })
            } + [next]
            // The same physical occurrence order as the measured contact set.
            groups = held.compactMap { event in groups.first { $0.0.id == event.id } }
            for subdivisions in [8, 16] {
                for (event, seed) in groups {
                    guard canContinue(), let inner = try await materialCandidate(event, seed: seed, frames: frames,
                        failed: nil, time: time, hands: hands, request: request, paths: paths, morphs: morphs,
                        validation: validation, canContinue: canContinue, verifyHeldResolution: subdivisions)
                    else { return nil }
                    frames = [previous] + inner + [next]
                }
            }
            // A pre-polish motion is still required to pass every non-author
            // 64th. Only a single, isolated author cap miss may change.
            guard canConnect(frames) else { return nil }
            let before = try frames.map(pose)
            let lastEdge = before.count - 2
            let terminalTime = before[lastEdge].time + (before[lastEdge + 1].time - before[lastEdge].time)
            var capFault: (Int, G.ContactMeasurement)?
            for (i, author) in before.enumerated() {
                try Task.checkCancellation()
                guard canContinue() else { return nil }
                // Preserve the old final 64th arithmetic even if rounding
                // in a widely spaced edge differs from its exact end time.
                let p = i == lastEdge + 1 && terminalTime != author.time
                    ? try RecitalPoseSampling.interpolate(before[lastEdge], author, at: terminalTime, using: validation)
                    : author
                let actual = try playbackMeasurement(p, paths: paths, request: request)
                guard actual.surface.clear, actual.covers(request.events, at: p.time) else { return nil }
                guard !actual.passesContacts else { continue }
                guard capFault == nil, i > 0, i < before.count - 1,
                      actual.contacts.allSatisfy({
                          $0.nativeProjectionInside && $0.nativeNormalDot <= -0.2 &&
                          ($0.nativeNormalY ?? 1) <= -0.2
                      }) else { return nil }
                let misses = actual.contacts.filter { $0.nativeDistanceMeters > G.Measurement.contactLimit }
                guard misses.count == 1, let miss = misses.first else { return nil }
                capFault = (i, miss)
            }
            guard try await Self.verifyBridge(edges: before.count - 1, width: width, subdivisions: 64,
                accept: { i, step, _ in try verified(before, edge: i, step: step, subdivisions: 64) })
            else { return nil }
            var updated: Int?
            if let (i, miss) = capFault {
                guard let event = groups.first(where: { $0.0.id == miss.occurrenceID })?.0 else { return nil }
                let start = (event.hand == .left ? 0 : 27) + 7 + 4 * (event.finger - 1)
                let depths = request.pianoMotion.keyDepths(at: frames[i].time)
                let key = event.midi - 21
                let cap = depths[key] == 0 ? restingKeys[key].cap
                    : try RecitalPianoContactSurface.reviewKey(restingKeys[key], depth: depths[key]).cap
                let region = try pad(event)
                func moved(_ axis: Int, _ delta: Double) -> [Motion.Sample] {
                    var result = frames, x = result[i].values
                    x[axis] += delta
                    result[i] = .init(time: result[i].time, values: x)
                    return result
                }
                func distance(_ f: Motion.Sample) throws -> Double {
                    let p = try pose(f)
                    let native = try nativePose(joints: p.joints, names: paths)
                    return try region.measure(surfaces: rig.skin.deform(native), cap: cap).capContact.distanceMeters
                }
                var slopes = [(Int, Double)]()
                for axis in start..<start + 4 {
                    try Task.checkCancellation()
                    guard canContinue() else { return nil }
                    let x = frames[i].values[axis], range = parameters[axis].range
                    let lo = max(-0.0002, range.lowerBound - x), hi = min(0.0002, range.upperBound - x)
                    guard lo < hi else { continue }
                    let left = lo == 0 ? miss.nativeDistanceMeters : try distance(moved(axis, lo)[i])
                    let right = hi == 0 ? miss.nativeDistanceMeters : try distance(moved(axis, hi)[i])
                    let slope = (right - left) / (hi - lo)
                    if slope.isFinite && abs(slope) > 1e-8 { slopes.append((axis, slope)) }
                }
                let target = G.Measurement.contactLimit * 0.975
                var polished: [Motion.Sample]?
                for (axis, slope) in slopes.sorted(by: { abs($0.1) == abs($1.1) ? $0.0 < $1.0 : abs($0.1) > abs($1.1) }) {
                    try Task.checkCancellation()
                    guard canContinue() else { return nil }
                    let trial = moved(axis, (target - miss.nativeDistanceMeters) / slope)
                    if parameters[axis].range.contains(trial[i].values[axis]), canConnect(trial),
                       try distance(trial[i]) <= G.Measurement.contactLimit { polished = trial; break }
                }
                guard let polished else { return nil }
                frames = polished
                updated = i
            }
            let changed = updated
            var checked = before
            if let changed {
                try Task.checkCancellation()
                guard canContinue() else { return nil }
                let point = try pose(frames[changed])
                let actual = try playbackMeasurement(point, paths: paths, request: request)
                guard actual.passesGeometry, actual.covers(request.events, at: point.time) else { return nil }
                checked[changed] = point
            }
            let after = checked
            if changed == lastEdge, terminalTime != after[lastEdge + 1].time,
               try !verified(after, edge: lastEdge, step: 256, subdivisions: 256) { return nil }
            // The 64ths on untouched edges have the identical two bound
            // poses, exact binary time fractions, and immutable key clock.
            guard try await Self.verifyBridge(edges: after.count - 1, width: width, accept: { i, step, _ in
                let touched = changed.map { i == $0 || i + 1 == $0 } ?? false
                if !touched && step.isMultiple(of: 4) { return true }
                return try verified(after, edge: i, step: step, subdivisions: 256)
            }), canContinue() else { return nil }
            return Array(frames[1...2])
        }
        guard let failed = rejected.first, let time = failed.time else { return nil }
        var encoded = Set<Face>()
        var frames = [previous]
        var last = previous.time
        for sample in rejected {
            guard let t = sample.time, sample.candidateEligibility == .eventRejected, last < t, t < next.time,
                  let observed = faces(sample.preconversionMeasurement, at: t),
                  let actual = faces(sample.encodedPoseMeasurement, at: t), observed == actual,
                  encoded.isEmpty || Set(encoded.map(\.key)) == Set(actual.map(\.key))
            else { return nil }
            encoded.formUnion(actual)
            frames.append(.init(time: t, values: sample.values))
            last = t
        }
        frames.append(next)
        if let key = encoded.first?.key, !geometry.keys[key].black, encoded.allSatisfy({ $0.key == key }),
           let clear = Motion.clearReleasedDigit(frames, hands: hands, events: request.events, key: key + 21, owns: { event in
               encoded.allSatisfy { owns(event, $0) }
           }) {
            return clear
        }
        guard rejected.count <= 2 else { return nil }
        let options = request.events.filter { event in
            event.start <= previous.time && next.time <= event.end && encoded.allSatisfy { owns(event, $0) }
        }
        guard options.count == 1, let event = options.first else { return nil }
        return try await materialCandidate(event, seed: encoded, frames: frames, failed: failed, time: time,
            hands: hands, request: request, paths: paths, morphs: morphs, validation: validation, canContinue: canContinue)
    }

    private func materialCandidate(
        _ event: MaterialGeneration.Event, seed: Set<Face>, frames initial: [RecitalEventMotion.Sample],
        failed: MaterialGeneration.Sample?, time: Double, hands: [RecitalEventMotion.Hand],
        request: MaterialGeneration.Request, paths: [String], morphs: [[Double]],
        validation: RecitalCompleteMotionDocument.Binding.PoseValidation, canContinue: @escaping @Sendable () -> Bool,
        verifyHeldResolution: Int = 8
    ) async throws -> [RecitalEventMotion.Sample]? {
        typealias Motion = RecitalEventMotion
        typealias G = MaterialGeneration
        typealias V = SIMD3<Double>
        typealias T = PianoContactGeometry.Triangle
        struct Point { let ids: SIMD3<Int>; let bary: V }
        struct LocalRow { let slack: Double; let point: Point; let normal: V; let cap: Bool }
        let heldBody = failed == nil
        let paired = initial.count == 4
        let previous = initial[0], next = initial[initial.count - 1]
        var encoded = seed
        var fs = encoded.sorted(by: ordered)
        let digit = event.finger - 1
        let side = event.hand == .left ? 0 : 1
        let semantic = Set(rig.semantics.chain(event.hand).digits[digit])
        let axes = parameters.indices.filter { semantic.contains(parameters[$0].joint) }
        let expected = side * 27 + 7 + 4 * digit
        guard axes == Array(expected..<expected + 4) else { return nil }
        let region = try pad(event)
        let capKey = event.midi - 21
        let keySet = Set(fs.map(\.key))
        func local(_ key: Int) throws -> (PianoSurfaceContactReview, PianoContactGeometry.ClosedSurface) {
            let triangles = keyboard.keys[key].triangles
            return (try PianoSurfaceContactReview(keyTriangles: triangles),
                    try PianoContactGeometry.ClosedSurface(triangles: triangles))
        }
        var targets = keySet.union([capKey]).sorted()
        var locals = try Dictionary(uniqueKeysWithValues: keySet.sorted().map { ($0, try local($0)) })
        func posedKeys(at t: Double) throws -> [Int: ReviewKey] {
            let depths = request.pianoMotion.keyDepths(at: t)
            return try Dictionary(
                uniqueKeysWithValues: targets.map { k in
                    (
                        k,
                        depths[k] == 0
                            ? restingKeys[k]
                            : try RecitalPianoContactSurface.reviewKey(restingKeys[k], depth: depths[k])
                    )
                })
        }
        let left = try boundPose(
            previous.native(rig: rig, kinematics: kinematics), time: previous.time, paths: paths, morphs: morphs)
        let right = try boundPose(
            next.native(rig: rig, kinematics: kinematics), time: next.time, paths: paths, morphs: morphs)
        func point(_ p: V, through m: simd_double4x4, vector: Bool = false) -> V {
            let q = m * SIMD4(p, vector ? 0 : 1)
            return .init(q.x, q.y, q.z)
        }
        func localTriangle(_ face: Face, _ surfaces: [RecitalSkinSurface.Surface], _ toKey: simd_double4x4) -> T {
            let ids = triangles[face.index]
            let offset = partOffsets[face.part]
            let p = surfaces[face.part].positions
            return T(
                point(V(p[ids.x - offset]), through: toKey), point(V(p[ids.y - offset]), through: toKey),
                point(V(p[ids.z - offset]), through: toKey))
        }
        func closest(_ t: T, key: Int) throws -> [(Double, V)] {
            var matches: [(Double, V)] = []
            let low = simd_min(t.a, simd_min(t.b, t.c))
            let high = simd_max(t.a, simd_max(t.b, t.c))
            let range = V(repeating: G.Measurement.contactLimit)
            for facet in keyboard.keys[key].triangles {
                let a = simd_min(facet.a, simd_min(facet.b, facet.c))
                let b = simd_max(facet.a, simd_max(facet.b, facet.c))
                guard simd_reduce_max(a - high - range) <= 0, simd_reduce_max(low - b - range) <= 0
                else { continue }
                let features = try PianoContactGeometry.finiteFeatures(
                    first: t, second: facet,
                    firstMaterialIDs: .init(0, 1, 2), secondMaterialIDs: .init(3, 4, 5))
                if let closest = features.min(by: { $0.distanceMeters < $1.distanceMeters }) {
                    matches.append((closest.distanceMeters, closest.firstBarycentric))
                }
            }
            return matches
        }
        func ranked(_ candidates: [LocalRow]) -> [LocalRow] {
            Array(
                candidates.enumerated().sorted {
                    $0.element.slack == $1.element.slack
                        ? $0.offset < $1.offset : $0.element.slack < $1.element.slack
                }.prefix(2).map(\.element))
        }
        typealias Pose = RecitalCompleteMotionDocument.Pose
        func slacks(
            _ slices: [(Pose, Double, [Int: ReviewKey])], values: [Double], seeds: [Face: [V]]
        ) throws -> [Motion.DigitMarginRow]? {
            guard canContinue() else { return nil }
            var rows = [LocalRow]()
            for (pose, ratio, keys) in slices {
                let native = try nativePose(joints: pose.joints, names: paths)
                let surfaces = try rig.skin.deform(native)
                var fresh = [LocalRow]()
                for face in fs {
                    guard let local = locals[face.key], let key = keys[face.key] else { return nil }
                    let toKey = key.body.contactToKey
                    let toStage = simd_inverse(toKey)
                    let ids = triangles[face.index]
                    let t = localTriangle(face, surfaces, toKey)
                    func cut(_ b: V) throws -> LocalRow {
                        let d = try local.1.signedDistance(to: t.a * b.x + t.b * b.y + t.c * b.z)
                        return .init(
                            slack: d.signedDistanceMeters, point: .init(ids: ids, bary: b),
                            normal: point(d.gradient, through: toStage, vector: true) * ratio, cap: false)
                    }
                    if paired {
                        let hit = local.0.review(skinTriangles: [t], maximumSubdivisionDepth: 3, maximumStoredResults: 1)
                        var points: [V] = [
                            [1, 0, 0], [0, 1, 0], [0, 0, 1], [0.5, 0.5, 0], [0.5, 0, 0.5],
                            [0, 0.5, 0.5], .init(repeating: 1.0 / 3),
                        ]
                        if let witness = hit.witnesses.first {
                            points.append(witness.barycentric)
                        } else if hit.issues.contains(where: { $0.reason == .ambiguousBoundary }) {
                            let nearest = try closest(t, key: face.key).sorted { $0.0 < $1.0 }
                            for (_, p) in nearest.prefix(2) where !points.contains(p) { points.append(p) }
                        }
                        rows += try points.map(cut).filter { $0.slack < 0.001 }
                        continue
                    }
                    let r = local.0.review(skinTriangles: [t], maximumStoredResults: 1)
                    rows += try (seeds[face] ?? []).map(cut)
                    if let w = r.witnesses.first { fresh.append(try cut(w.barycentric)) }
                    if !r.issues.isEmpty {
                        guard r.issues.allSatisfy({ $0.reason == .ambiguousBoundary }) else { return nil }
                        var choices: [V] = [
                            [0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5], .init(repeating: 1.0 / 3),
                        ]
                        choices += try closest(t, key: face.key).map { $0.1 }
                        var seen = Set<V>()
                        fresh += try ranked(choices.filter { seen.insert($0).inserted }.map(cut))
                    }
                }
                rows += fresh
                guard let cap = keys[capKey]?.cap else { return nil }
                let observed = try region.measure(surfaces: surfaces, cap: cap)
                let c = observed.capContact
                if !heldBody && ratio == 1 &&
                    (observed.normal.y > -0.2 || simd_dot(observed.normal, c.geometricNormal) > -0.2) {
                    return nil
                }
                let indices = region.triangles[observed.triangleIndex]
                func global(_ i: Int) -> Int {
                    let v = region.vertices[i]
                    return partOffsets[v.part] + v.index
                }
                let ref = Point(
                    ids: .init(global(indices.x), global(indices.y), global(indices.z)), bary: c.skinBarycentric)
                let d = c.distanceMeters > 0 ? (c.skinPoint - c.point) / c.distanceMeters : c.geometricNormal
                let projected = try cap.projectedMargin(at: c.skinPoint)
                rows.append(
                    .init(
                        slack: G.Measurement.contactLimit - c.distanceMeters, point: ref, normal: -(ratio * d),
                        cap: true))
                rows.append(
                    .init(
                        slack: projected.signedMarginMeters, point: ref, normal: ratio * projected.gradient,
                        cap: !paired))
            }
            let material = rows.flatMap {
                [materials[$0.point.ids.x], materials[$0.point.ids.y], materials[$0.point.ids.z]]
            }
            let jacobians = try kinematics.pointJacobians(values: values, points: material, columns: expected..<expected + 4)
            return rows.enumerated().map { i, row in
                var slope = SIMD4<Double>.zero
                for k in 0..<4 {
                    var v = V.zero
                    for n in 0..<3 { v += row.point.bary[n] * jacobians[3 * i + n][k] }
                    slope[k] = simd_dot(row.normal, point(v, through: rig.modelToContact, vector: true))
                }
                return .init(signed: row.slack, derivative: slope, cap: row.cap)
            }
        }
        if paired {
            // One material digit, fixed adjacent authors, no re-timing. Reuse the
            // sampled native pose, not an interpolated Euler state, for all distances.
            guard heldBody || !keySet.contains(capKey) else { return nil }
            let frames = initial
            func knots(_ controls: [Motion.Sample]) throws -> [Pose] {
                let inner = try controls[1...2].map {
                    try boundPose($0.native(rig: rig, kinematics: kinematics), time: $0.time, paths: paths, morphs: morphs)
                }
                return [left] + inner + [right]
            }
            // During line search the accepted trial becomes the next linearization.
            // Cache just that trial; an added witness changes the problem, not merely the pose.
            var prior: (bits: [UInt64], steps: Int, faces: Int, rows: [Motion.PairedMargin])?
            func rows(_ controls: [Motion.Sample], _ subdivisions: Int) throws -> [Motion.PairedMargin]? {
                try Task.checkCancellation()
                guard canContinue() else { return nil }
                let bits = controls.flatMap { [$0.time.bitPattern] + $0.values.map(\.bitPattern) }
                if let prior, prior.steps == subdivisions, prior.faces == fs.count, prior.bits == bits {
                    return prior.rows
                }
                let q = try knots(controls)
                var linear = [Motion.PairedMargin]()
                for i in 0..<3 {
                    for j in 0..<(subdivisions + (i == 2 ? 1 : 0)) {
                        try Task.checkCancellation()
                        guard canContinue() else { return nil }
                        let u = Double(j) / Double(subdivisions)
                        let t = q[i].time + (q[i + 1].time - q[i].time) * u
                        let p = try RecitalPoseSampling.interpolate(q[i], q[i + 1], at: t, using: validation)
                        // Interpolating the source angles estimates the Jacobian only.
                        let x = zip(controls[i].values, controls[i + 1].values).map { $0 * (1 - u) + $1 * u }
                        guard let observed = try slacks([(p, 1, try posedKeys(at: t))], values: x, seeds: [:])
                        else { return nil }
                        for row in observed {
                            let margin = row.cap ? 0.00004 : 0.00003
                            linear.append(.init(edge: i, lower: row.derivative * (1 - u), upper: row.derivative * u,
                                                slack: row.signed - margin))
                        }
                    }
                }
                prior = (bits, subdivisions, fs.count, linear)
                return linear
            }
            if heldBody {
                func belongs(_ part: Int) -> Bool {
                    rig.skin.parts.indices.contains(part) && rig.skin.parts[part].hand == event.hand
                }
                var best = frames
                var least = Double.infinity
                func localSound(_ trial: [Motion.Sample], subdivisions: Int) async throws -> Bool {
                    let q = try knots(trial)
                    var bad = [Face: Double]()
                    var defect = 0.0
                    var valid = true
                    enum RejectedProbe: Error { case invalid }
                    @Sendable func observe(_ index: Int) throws -> (Double, G.Measurement) {
                        try Task.checkCancellation()
                        guard canContinue() else { throw RejectedProbe.invalid }
                        let i = min(index / subdivisions, 2), j = index - i * subdivisions
                        let u = Double(j) / Double(subdivisions)
                        let t = q[i].time + (q[i + 1].time - q[i].time) * u
                        let p = try RecitalPoseSampling.interpolate(q[i], q[i + 1], at: t, using: validation)
                        let playback = try playbackGeometry(joints: p.joints, names: paths)
                        let geometry = try measure(native: playback.native, core: playback.core,
                            request: request, time: t, keys: reviewKeys(request.pianoMotion.keyDepths(at: t)))
                        return (t, geometry)
                    }
                    func consume(_ pair: (Double, G.Measurement)) throws {
                        let (t, geometry) = pair
                        guard geometry.covers(request.events, at: t),
                              geometry.surface.skinStatus == "clear", geometry.surface.crossingPairs.isEmpty,
                              let contact = geometry.contacts.first(where: { $0.occurrenceID == event.id })
                        else { throw RejectedProbe.invalid }
                        var deepest = 0.0
                        for witness in geometry.surface.keyWitnesses where belongs(witness.part) {
                            let face = Face(key: witness.midi - 21, part: witness.part, index: witness.compactTriangleIndex)
                            bad[face] = max(bad[face] ?? 0, witness.depthUpperBoundMeters)
                            deepest = max(deepest, witness.depthUpperBoundMeters)
                            valid = false
                        }
                        defect += deepest
                        for issue in geometry.surface.issues where issue.part.map(belongs) ?? true {
                            guard issue.reason == "ambiguousBoundary", let midi = issue.midi,
                                  let part = issue.part, let triangle = issue.triangle else { throw RejectedProbe.invalid }
                            let face = Face(key: midi - 21, part: part, index: triangle)
                            bad[face] = max(bad[face] ?? 0, 0.00004)
                            valid = false
                        }
                        defect += max(0, contact.nativeDistanceMeters - G.Measurement.contactLimit)
                        if !contact.nativeProjectionInside { defect += 0.002 }
                        valid = valid && contact.nativeProjectionInside && contact.nativeNormalDot <= -0.2 &&
                            (contact.nativeNormalY ?? 1) <= -0.2 && contact.nativeDistanceMeters <= G.Measurement.contactLimit
                    }
                    let indices = Array(0..<(3 * subdivisions + 1))
                    var consumed = 0
                    do {
                        // Only the immutable measurements run concurrently. Sampling
                        // order, fault precedence, witness learning and defect sums do not change.
                        try await Self.orderedAudits(indices, width: min(8, ProcessInfo.processInfo.activeProcessorCount),
                            evaluate: observe, begin: { _ in canContinue() }) { _, result, _ in
                            let pair = try result.get()
                            guard canContinue() else { throw RejectedProbe.invalid }
                            try consume(pair)
                            consumed += 1
                        }
                    } catch is RejectedProbe {
                        try Task.checkCancellation()
                        return false
                    }
                    try Task.checkCancellation()
                    guard consumed == indices.count else { return false }
                    defect /= Double(3 * subdivisions + 1)
                    if defect < least { least = defect; best = trial }
                    let extra = bad.filter { !encoded.contains($0.key) && owns(event, $0.key) }.sorted {
                        $0.value == $1.value ? ordered($0.key, $1.key) : $0.value > $1.value
                    }.prefix(max(0, 8 - encoded.count))
                    for (face, _) in extra {
                        if locals[face.key] == nil { locals[face.key] = try local(face.key) }
                        encoded.insert(face)
                        fs.append(face)
                    }
                    targets = Set(locals.keys).union([capKey]).sorted()
                    return valid
                }
                // An independently improved digit is only a proposal. This is
                // never a statement that the other hand, or the interval, passed.
                if try await localSound(frames, subdivisions: verifyHeldResolution) { return Array(frames[1...2]) }
                if let proposal = try await Motion.pairedMarginCandidate(
                    frames, hand: side, digit: digit, hands: hands, observe: rows,
                    layeredResolution: verifyHeldResolution, confirm: { try await localSound($0, subdivisions: $1) },
                    verify: { _ in false })
                {
                    return proposal
                }
                guard canContinue() else { return nil }
                return Array(best[1...2])
            }
            return try await Motion.pairedMarginCandidate(frames, hand: side, digit: digit, hands: hands, observe: rows) { trial in
                // A different key or a different part of the same finger may now
                // be hit. Require the complete native gate before either edit.
                let q = try knots(trial)
                for offsets in [[0, 4, 2, 6], [1, 3, 5, 7]] {
                    var failures = Set<Face>()
                    var accepted = true
                    for j in offsets {
                        for i in 0..<3 where i != 0 || j != 0 {
                            try Task.checkCancellation()
                            guard canContinue() else { return false }
                            let t = q[i].time + (q[i + 1].time - q[i].time) * (Double(j) / 8)
                            let p = try RecitalPoseSampling.interpolate(q[i], q[i + 1], at: t, using: validation)
                            let playback = try playbackGeometry(joints: p.joints, names: paths)
                            let geometry = try measure(native: playback.native, core: playback.core,
                                request: request, time: t, keys: reviewKeys(request.pianoMotion.keyDepths(at: t)))
                            guard !geometry.passesGeometry || !geometry.covers(request.events, at: t) else { continue }
                            accepted = false
                            for w in geometry.surface.keyWitnesses {
                                failures.insert(.init(key: w.midi - 21, part: w.part, index: w.compactTriangleIndex))
                            }
                            for w in geometry.surface.issues where w.reason == "ambiguousBoundary" {
                                if let midi = w.midi, let part = w.part, let index = w.triangle {
                                    failures.insert(.init(key: midi - 21, part: part, index: index))
                                }
                            }
                        }
                    }
                    if !accepted {
                        // Re-linearize only the same digit's new witnesses. Never
                        // exchange a neighbor penetration for one on the held key.
                        for face in failures.subtracting(encoded).sorted(by: ordered) where owns(event, face) {
                            if locals[face.key] == nil { locals[face.key] = try local(face.key) }
                            encoded.insert(face)
                            fs.append(face)
                        }
                        targets = Set(locals.keys).union([capKey]).sorted()
                        return false
                    }
                }
                return true
            }
        }
        guard let failed else { return nil }
        let centerKeys = try posedKeys(at: time)
        let probes = try [0.5, 0.875].flatMap { u in
            let a = left.time + (time - left.time) * u
            let b = right.time + (time - right.time) * u
            return [(a, u, try posedKeys(at: a)), (b, u, try posedKeys(at: b))]
        }
        let nativeFailed = try nativePose(joints: failed.pose.joints, names: failed.pose.jointNames)
        let failedSurfaces = try rig.skin.deform(nativeFailed)
        let seeds = try Dictionary(
            uniqueKeysWithValues: fs.map { face -> (Face, [V]) in
                guard let local = locals[face.key], let key = centerKeys[face.key] else {
                    throw G.Failure.input("Missing local source key")
                }
                let toKey = key.body.contactToKey
                let t = localTriangle(face, failedSurfaces, toKey)
                let r = local.0.review(skinTriangles: [t], maximumStoredResults: 1)
                var choices: [V] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
                if let w = r.witnesses.first { choices.insert(w.barycentric, at: 0) }
                var seen = Set<V>()
                var signed = [(offset: Int, bary: V, slack: Double)]()
                for (i, b) in choices.enumerated() where seen.insert(b).inserted {
                    let v: V = t.a * b.x + t.b * b.y + t.c * b.z
                    signed.append((i, b, try local.1.signedDistance(to: v).signedDistanceMeters))
                }
                signed.sort { x, y in x.slack == y.slack ? x.offset < y.offset : x.slack < y.slack }
                return (face, signed.prefix(2).map(\.bary))
            })
        func sample(_ candidate: Motion.Sample) throws -> [Motion.DigitMarginRow]? {
            let center = try boundPose(
                candidate.native(rig: rig, kinematics: kinematics),
                time: candidate.time, paths: paths, morphs: morphs)
            var slices = [(center, 1.0, centerKeys)]
            for (t, ratio, keys) in probes {
                let p =
                    t < time
                    ? try RecitalPoseSampling.interpolate(left, center, at: t, using: validation)
                    : try RecitalPoseSampling.interpolate(center, right, at: t, using: validation)
                slices.append((p, ratio, keys))
            }
            return try slacks(slices, values: candidate.values, seeds: seeds)
        }
        return try Motion.singleDigitMarginCandidate(
            at: .init(time: time, values: failed.values),
            between: previous, and: next, hand: side, digit: digit, hands: hands, observe: sample).map { [$0] }
    }
}

extension RecitalEventMotion.Sample {
    fileprivate func native(rig: RecitalNativeHandRig, kinematics: PianoHandKinematics) throws
        -> RecitalNativeMotionGeneration.NativePose
    {
        let f = try kinematics.pose(values: values, points: [])
        let output = try rig.nativeOutput(worlds: f.worldMatrices)
        return .init(jointNames: output.surface.jointNames, joints: output.joints)
    }
}

extension RecitalNativeMotionGeneration.Engine {
    /// A box-constrained step couples the active pads with their wrist, arm and adjacent rate limits.
    /// The result remains a proposal until the serial owner audits both native
    /// endpoints and every sample of the actual encoded interpolation.
    private func proposeMaterialArrival(
        _ arrival: RecitalNativeMotionGeneration.Event, original: [RecitalEventMotion.Sample],
        request: RecitalNativeMotionGeneration.Request, paths: [String], morphs: [[Double]],
        hands: [RecitalEventMotion.Hand], warmStart: Bool, canContinue: () -> Bool
    ) throws -> [RecitalEventMotion.Sample]? {
        typealias V = SIMD3<Double>
        typealias X = RecitalEventMotion.Vars
        typealias G = RecitalNativeMotionGeneration
        typealias E = RecitalEventMotion
        typealias T = PianoContactGeometry.Triangle
        struct Row {
            let a: Int, b: Int, u: X, v: X, slack: Double
        }
        struct State {
            let rows: [Row], keyCount: Int, crossings: Int, unresolved: Int, missing: Int
            let loss: Double
        }
        let n = original.count
        guard n > 3, n <= 24 else { return nil }
        let side = arrival.hand == .left ? 0 : 1, offset = side * 27
        let events = request.events.filter {
            $0.hand == arrival.hand && $0.start < original[n - 1].time && $0.end > original[0].time
        }
        let digits = events.map { $0.finger - 1 }.sorted()
        let allowed = Array(0..<7) + digits.flatMap { Array((7 + 4 * $0)..<(11 + 4 * $0)) }
        guard let lastColumn = allowed.last else { return nil }
        let span = offset..<(offset + lastColumn + 1)
        let regions = try Dictionary(uniqueKeysWithValues: events.map { ($0.id, try pad($0)) })
        let h = hands[side]
        func vars(_ sample: E.Sample) -> X {
            var x = X.zero
            for j in 0..<27 { x[j] = sample.values[offset + j] }
            return x
        }
        func vec(_ m: simd_double4x4, _ v: V, _ w: Double = 0) -> V {
            let p = m * SIMD4(v, w)
            return .init(p.x, p.y, p.z)
        }
        let posed = try original.map { try reviewKeys(request.pianoMotion.keyDepths(at: $0.time)) }
        var surfaces = [Int: (PianoSurfaceContactReview, PianoContactGeometry.ClosedSurface)]()
        func colliders(_ k: Int) throws -> (PianoSurfaceContactReview, PianoContactGeometry.ClosedSurface) {
            if let a = surfaces[k] { return a }
            let fs = keyboard.keys[k].triangles
            let a = (try PianoSurfaceContactReview(keyTriangles: fs), try PianoContactGeometry.ClosedSurface(triangles: fs))
            surfaces[k] = a
            return a
        }
        func meters(_ x: X, _ y: X, _ dt: Double) -> [Double] {
            var result = [(E.armCost(h, x, y) - dt) * 0.72,
                        (E.wristRate(h, x, y, dt).upper - 6) * dt * 0.11]
            for f in digits {
                let i = 7 + 4 * f
                result.append((hypot(x[i] - y[i], x[i + 1] - y[i + 1]) - E.correctionSpeed * dt) * 0.043)
                result.append((abs(x[i + 2] - y[i + 2]) - E.correctionSpeed * dt) * 0.036)
                result.append((abs(x[i + 3] - y[i + 3]) - E.correctionSpeed * dt) * 0.018)
            }
            return result
        }
        struct Hit { let face: SIMD3<Int>, bary: V, normal: V, slack: Double }
        struct Observation {
            let values: [Double]
            let hits: [Hit]
            let body: Int, cross: Int, issues: Int, missing: Int
        }
        // One lane per fixed music time; nearby pose trials may reuse
        // only exact decoded-hand results. Never cache across different times.
        var lanes = Array(repeating: ReviewLane(), count: n)
        var observations = [Int: Observation]()
        func observe(_ p: E.Sample, at i: Int) throws -> Observation {
            if let previous = observations[i], previous.values == p.values { return previous }
            let stored = try p.native(rig: rig, kinematics: kinematics)
            let bound = try boundPose(stored, time: p.time, paths: paths, morphs: morphs)
            let native = try nativePose(joints: bound.joints, names: paths)
            let deformed = try rig.skin.deform(native)
            let vertices = deformed.flatMap(\.positions)
            let surface = G.SurfaceReview(try constraints(keys: posed[i]) { _ in vertices }
                .review(values: [], lane: &lanes[i]).trace)
            var missing = 0
            let keys = posed[i]
            let active = events.filter { $0.start <= p.time && p.time <= $0.end }
            var hits = [Hit]()
            let inHand = surface.keyWitnesses.filter { rig.skin.parts[$0.part].hand == arrival.hand }
            let byKey: [Int: [G.SurfaceWitness]] = Dictionary(grouping: inHand, by: \.midi)
            var strongest = [G.SurfaceWitness]()
            for key in byKey.keys.sorted() {
                let group = byKey[key]!.sorted { a, b in
                    if a.depthLowerBoundMeters == b.depthLowerBoundMeters {
                        return a.compactTriangleIndex < b.compactTriangleIndex
                    }
                    return a.depthLowerBoundMeters > b.depthLowerBoundMeters
                }
                strongest.append(contentsOf: group.prefix(5))
            }
            for w in strongest {
                let k = w.midi - 21, toKey = keys[k].body.contactToKey, toNative = simd_inverse(toKey)
                let ids = triangles[w.compactTriangleIndex], p0 = partOffsets[w.part], v = deformed[w.part].positions
                let p0a = vec(toKey, V(v[ids.x - p0]), 1), p0b = vec(toKey, V(v[ids.y - p0]), 1), p0c = vec(toKey, V(v[ids.z - p0]), 1)
                let pair = try colliders(k)
                let review = pair.0.review(skinTriangles: [T(p0a, p0b, p0c)], maximumSubdivisionDepth: 3, maximumStoredResults: 1)
                var witnesses = [V(1, 0, 0), V(0, 1, 0), V(0, 0, 1), V(repeating: 1 / 3)]
                if let witness = review.witnesses.first { witnesses.append(witness.barycentric) }
                var worst: Hit?
                for b in witnesses {
                    let pt = p0a * b.x + p0b * b.y + p0c * b.z
                    let d = try pair.1.signedDistance(to: pt)
                    var q = Hit(face: ids, bary: b, normal: vec(toNative, d.gradient), slack: d.signedDistanceMeters - 0.000035)
                    if d.signedDistanceMeters < 0,
                       (w.midi == arrival.midi || active.contains(where: { $0.midi == w.midi })),
                       let t = try keys[k].cap.verticalContact(at: vec(toNative, pt, 1)) {
                        q = Hit(face: ids, bary: b, normal: t.gradient, slack: t.signedVerticalGapMeters - 0.00004)
                    }
                    if worst == nil || q.slack < worst!.slack { worst = q }
                }
                if let worst { hits.append(worst) }
            }
            for event in active {
                let k = event.midi - 21, reg = regions[event.id]!
                let s = try reg.measure(surfaces: deformed, cap: keys[k].cap)
                let c = s.capContact, idx = reg.triangles[s.triangleIndex]
                let ids = [idx.x, idx.y, idx.z].map { reg.vertices[$0] }.map { partOffsets[$0.part] + $0.index }
                let id = SIMD3(ids[0], ids[1], ids[2]), normal = c.geometricNormal
                if c.distanceMeters > G.Measurement.contactLimit || !s.projectionInside { missing += 1 }
                let gap = G.Measurement.contactLimit - 0.000075 - c.distanceMeters
                let approach = c.distanceMeters > 0 ? (c.skinPoint - c.point) / c.distanceMeters : normal
                let projection = try keys[k].cap.projectedMargin(at: c.skinPoint)
                hits.append(.init(face: id, bary: c.skinBarycentric, normal: -approach, slack: gap))
                hits.append(.init(face: id, bary: c.skinBarycentric, normal: projection.gradient,
                                  slack: projection.signedMarginMeters - 0.00004))
                hits.append(.init(face: id, bary: c.skinBarycentric, normal: normal, slack: c.signedNormalGapMeters - 0.00004))
            }
            let result = Observation(values: p.values, hits: hits, body: surface.keyWitnesses.count,
                cross: surface.crossingPairs.count, issues: surface.issues.count, missing: missing)
            observations[i] = result
            return result
        }
        func evaluate(_ path: [E.Sample], jacobians: Bool) throws -> State {
            var rows = [Row](), body = 0, cross = 0, issues = 0, missing = 0
            var loss = 0.0
            let posedPath = path.map(vars)
            for i in 1..<n {
                let dt = (path[i].time - path[i - 1].time) / 1.25
                let x = posedPath[i - 1], y = posedPath[i]
                let gap = meters(x, y, dt).map { $0 + 0.00000021 }, step = 1e-6
                let nonnegative = gap.map { max(0, $0) }
                loss += nonnegative.reduce(0) { $0 + 16 * $1 * $1 }
                if jacobians {
                    let vals = allowed.map { k -> ([Double], [Double]) in
                        var u = x, v = y
                        u[k] += step; v[k] += step
                        return (meters(u, y, dt), meters(x, v, dt))
                    }
                    for j in gap.indices where gap[j] > -0.00030 {
                        var lhs = X.zero, rhs = X.zero
                        for (index, k) in allowed.enumerated() {
                            lhs[k] = (gap[j] - 0.00000021 - vals[index].0[j]) / step
                            rhs[k] = (gap[j] - 0.00000021 - vals[index].1[j]) / step
                        }
                        rows.append(.init(a: i - 1, b: i, u: lhs, v: rhs, slack: -gap[j]))
                    }
                }
            }
            for i in 1..<(n - 1) {
                try Task.checkCancellation()
                guard canContinue() else { throw G.Failure.budgetExceeded }
                let p = path[i]
                let measured = try observe(p, at: i)
                let hits = measured.hits
                body += measured.body
                cross += measured.cross
                issues += measured.issues
                missing += measured.missing
                loss += Double(measured.cross) * 0.000001 + Double(measured.issues) * 0.0000005
                loss += hits.reduce(0) { $0 + pow(min(0, $1.slack), 2) }
                if jacobians && !hits.isEmpty {
                    // Kinematic derivatives at actual barycentric support points. Their
                    // linearization only proposes; acceptance still runs native geometry.
                    let pts = hits.flatMap { [materials[$0.face.x], materials[$0.face.y], materials[$0.face.z]] }
                        let jac = try kinematics.pointJacobians(values: p.values, points: pts, columns: span)
                    for (z, f) in hits.enumerated() {
                        var gradient = X.zero
                        for k in allowed {
                            let l = k + offset - span.lowerBound
                            let q = jac[3 * z][l] * f.bary.x + jac[3 * z + 1][l] * f.bary.y + jac[3 * z + 2][l] * f.bary.z
                            gradient[k] = simd_dot(f.normal, vec(rig.modelToContact, q))
                        }
                        rows.append(.init(a: i, b: i, u: .zero, v: gradient, slack: f.slack))
                    }
                }
            }
            return .init(rows: rows, keyCount: body, crossings: cross, unresolved: issues, missing: missing,
                         loss: loss)
        }
        func propose(_ x: [E.Sample], _ rows: [Row], trust: Double) throws -> [X] {
            var step = Array(repeating: X.zero, count: n)
            let scale = allowed.reduce(X.zero) { a, k in var v = a; v[k] = k < 7 ? 0.8 : 1; return v }
            let p = x.map(vars)
            for sweep in 0..<42 {
                if sweep.isMultiple(of: 8) { try Task.checkCancellation() }
                for index in rows.indices {
                    let r = rows[sweep % 2 == 0 ? index : rows.count - 1 - index]
                    let u = r.a == 0 || r.a == n - 1 ? X.zero : r.u
                    let v = r.b == 0 || r.b == n - 1 ? X.zero : r.v
                    let already = r.slack + (u * step[r.a]).sum() + (v * step[r.b]).sum()
                    guard already < 0 else { continue }
                    let norm = (u * u * scale + v * v * scale).sum()
                    guard norm > 1e-15 else { continue }
                    let update = (-0.68 * already / norm)
                    step[r.a] += u * scale * update; step[r.b] += v * scale * update
                }
                for i in 1..<n - 1 {
                    for k in allowed {
                        let lo = max(h.lower[k] - p[i][k], -trust)
                        let hi = min(h.upper[k] - p[i][k], trust)
                        step[i][k] = min(max(step[i][k], lo), hi)
                    }
                }
            }
            return step
        }
        // Seed with the original path or with more of the original angular
        // chord moved before the mechanical approach, not earlier key travel.
        var frames = original
        if warmStart {
            let start = frames[0].time, end = arrival.start
            guard let i = frames.firstIndex(where: { $0.time == end }), i > 0 else { return nil }
            for j in 1..<i {
                let t = (frames[j].time - start) / (end - start)
                var x = frames[j].values
                for k in (7 + 4 * (arrival.finger - 1))..<(11 + 4 * (arrival.finger - 1)) {
                    x[offset + k] = (1 - t) * frames[0].values[offset + k] + t * frames[i].values[offset + k]
                }
                frames[j] = .init(time: frames[j].time, values: x)
            }
        }
        var last = try evaluate(frames, jacobians: true)
        for iteration in 0...50 {
            try Task.checkCancellation()
            guard canContinue() else { throw G.Failure.budgetExceeded }
            if last.keyCount == 0 && last.crossings == 0 && last.unresolved == 0 && last.missing == 0 &&
                zip(frames, frames.dropFirst()).allSatisfy({
                   E.canConnect(hands, from: $0.values, to: $1.values, elapsed: $1.time - $0.time)
                }) { return frames }
            guard iteration < 50 else { break }
            var accepted = false
            for trust in [0.06, 0.018] {
                let delta = try propose(frames, last.rows, trust: trust)
                let target = frames.indices.map { j -> E.Sample in
                    guard j > 0, j < n - 1 else { return frames[j] }
                    var v = frames[j].values
                    for k in allowed { v[offset + k] += delta[j][k] }
                    return .init(time: frames[j].time, values: v)
                }
                if let trial = try E.improvingMaterialStep(
                    from: frames, toward: target, before: last.loss, tolerance: max(1e-19, last.loss * 1e-8),
                    fractions: [1, 0.5, 0.25, 0.125, 0.0625],
                    blend: { current, target, fraction in
                        zip(current, target).map { a, b in
                            .init(time: a.time, values: zip(a.values, b.values).map { $0 + ($1 - $0) * fraction })
                        }
                    },
                    assess: { try evaluate($0, jacobians: false).loss }
                ) {
                    frames = trial; last = try evaluate(frames, jacobians: true); accepted = true; break
                }
            }
            if !accepted { break }
        }
        return nil
    }
}
