import Foundation
import MusicCore
import ScorePerformance
import PianoPerformance
import ScorePreparation
import RecitalAssets
import RealityKit
import simd

/// Generates research motion in the joint domain, auditing posed material separately.
/// The per-pose solver is only an endpoint diagnostic.
enum RecitalNativeMotionGeneration {
    static let eventVersion = "native-event/v4"

    enum Failure: LocalizedError, Equatable {
        case input(String)
        case missingOccurrence(String)
        case missingBinding
        case unsupportedPose
        case budgetExceeded
        case noConnectedGesture(section: ClosedRange<Double>, edge: ClosedRange<Double>,
                                cause: RecitalEventMotion.EdgeRejection)

        var errorDescription: String? {
            switch self {
            case let .input(reason): "演奏求解的输入不适用：\(reason)"
            case let .missingOccurrence(id): "找不到演奏事件：\(id)"
            case .missingBinding: "人物、琴凳或钢琴未建立同版演奏绑定。"
            case .unsupportedPose: "当前求解器无法表达该姿态。"
            case .budgetExceeded: "在当前求解时间预算内未完成动作，原有播放未替换。"
            case let .noConnectedGesture(section, edge, cause):
                "在 \(section.lowerBound)–\(section.upperBound) 秒未找到可连续演奏的手形（相邻 \(edge.lowerBound)–\(edge.upperBound)：\(cause.rawValue)）。"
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

        enum HandDuty: Codable, Equatable, Sendable {
            case free
            case press
            case hold
            case release(Double)

            var requiresContact: Bool {
                switch self {
                case .press, .hold: true
                case .free, .release: false
                }
            }
        }

        /// The keyboard clock includes the key spring's travel. The finger
        /// does not keep pressing while that spring returns the key.
        func handDuty(at time: Double) -> HandDuty {
            guard start <= time, time <= end else { return .free }
            if time < strike { return .press }
            if time == strike || time < release { return .hold }
            return .release((time - release) / (end - release))
        }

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
        let coreNormalY: Double
        let nativeNormalY: Double
        let duty: Event.HandDuty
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
        /// Independent sampled cabinet observation; it is not a posed key.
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
        // Only the finger driving or holding a key must supply support. Every
        // contact observation remains present and all skin and key bodies are
        // still audited while a hand approaches or releases.
        static let contactLimit = 0.0004
        static func supports(distance: Double, inside: Bool, normalDot: Double, normalY: Double) -> Bool {
            distance <= contactLimit && inside && normalDot <= -0.2 && normalY <= -0.2
        }
        var passesGeometry: Bool {
            surface.clear && surface.frontRail?.status == "clear" && passesContacts
        }
        var passesContacts: Bool {
            contacts.allSatisfy {
                !$0.duty.requiresContact || Self.supports(distance: $0.nativeDistanceMeters, inside: $0.nativeProjectionInside,
                                                          normalDot: $0.nativeNormalDot, normalY: $0.nativeNormalY)
            }
        }

        func covers(_ events: [Event], at time: Double) -> Bool {
            var observed = contacts.makeIterator()
            for event in events where event.handDuty(at: time) != .free {
                guard let contact = observed.next(), contact.occurrenceID == event.id,
                      contact.hand == event.hand.rawValue, contact.finger == event.finger,
                      contact.midi == event.midi, contact.duty == event.handDuty(at: time) else { return false }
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

        /// The explicit preparation study records a changed candidate separately.
        var originalSupportValues: [Double]?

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
        let failure: String?

        func verified(for events: [Event]) -> Bool {
            lowerTime < time && time < upperTime && time == (lowerTime + upperTime) / 2 &&
                failure == nil && measurement?.passesGeometry == true && measurement?.covers(events, at: time) == true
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

        struct GestureReview: Sendable {
            let engine: Engine
            let hands: [RecitalEventMotion.Hand]
            let paths: [String]
            let morphs: [[Double]]
            let validation: RecitalCompleteMotionDocument.Binding.PoseValidation

            func sample(_ frame: RecitalEventMotion.Sample, request: Request) throws -> Sample {
                let instant = ContinuousClock.now
                let (native, original, encoded, timings) = try engine.inspect(
                    frame.values, request: request, at: frame.time,
                    prepared: instant, solved: instant, started: instant)
                let valid = original.passesGeometry && encoded.passesGeometry
                return .init(time: frame.time, role: valid ? "timed-candidate" : "timed-diagnostic", values: frame.values,
                    iterations: 0, termination: valid ? "sampleGeometryPassed" : "sampleGeometryFailed",
                    acceptedStepCount: 0, candidateEligibility: valid ? .eventSample : .eventRejected,
                    wallSeconds: Engine.seconds(instant.duration(to: .now)), timings: timings, solverDiagnostics: nil,
                    solverContactDistanceMeters: nil, solverPointTargetDistanceMeters: nil, pose: native,
                    preconversionMeasurement: original, encodedPoseMeasurement: encoded)
            }

            func midpoint(_ a: Sample, _ b: Sample, request: Request) throws -> InterpolationSample {
                try Task.checkCancellation()
                guard let lower = a.time, let upper = b.time else { throw Failure.input("Untimed event") }
                let time = (lower + upper) / 2
                guard lower < time, time < upper else { throw Failure.input("No representable midpoint") }
                guard RecitalEventMotion.canConnect(hands, from: a.values, to: b.values, elapsed: upper - lower)
                else { throw Failure.input("No rate-feasible transition between event poses") }
                let pose = try RecitalPoseSampling.interpolate(
                    engine.boundPose(a.pose, time: lower, paths: paths, morphs: morphs),
                    engine.boundPose(b.pose, time: upper, paths: paths, morphs: morphs),
                    at: time, using: validation)
                let observation = try engine.playbackMeasurement(pose, paths: paths, request: request)
                return .init(time: time, lowerTime: lower, upperTime: upper, measurement: observation, failure: nil)
            }

            func rejection(_ a: RecitalEventMotion.Sample, _ b: RecitalEventMotion.Sample, request: Request)
            throws -> RecitalEventMotion.EdgeRejection? {
                // Physically rejected choices never advance the author. The
                // same encoded readback also supplies evidence at final review.
                guard RecitalEventMotion.canConnect(hands, from: a.values, to: b.values, elapsed: b.time - a.time)
                else { return .rate }
                let first = try sample(a, request: request)
                guard first.eventVerified(for: request.events) else { return .incomingPose }
                let last = try sample(b, request: request)
                guard last.eventVerified(for: request.events) else { return .outgoingPose }
                let t = (a.time + b.time) / 2
                guard a.time < t && t < b.time, try midpoint(first, last, request: request).verified(for: request.events)
                else { return .encodedMidpoint }
                return nil
            }
        }

        func gestureReview(request: Request, stage: LoadedRecitalStage) throws -> GestureReview {
            guard stage.configuration.physicalIdentity == request.identities.physicalConfiguration,
                  let assets = stage.assets, stage.nativeImportContract != nil else { throw Failure.missingBinding }
            let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
            return try .init(engine: self, hands: eventHands(), paths: binding.jointPaths(),
                             morphs: capturedMorphs(binding: binding, assets: assets), validation: binding.poseValidation())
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
            let review = try gestureReview(request: request, stage: stage)
            let (hands, paths, morphs, validation) = (review.hands, review.paths, review.morphs, review.validation)
            let started = ContinuousClock.now
            @Sendable func mayContinue() -> Bool { Self.seconds(started.duration(to: .now)) < budget.maximumSeconds }
            func checkBudget() throws {
                try Task.checkCancellation()
                guard mayContinue() else { throw Failure.budgetExceeded }
            }
            @Sendable func eventSample(_ frame: RecitalEventMotion.Sample) throws -> Sample {
                try review.sample(frame, request: request)
            }
            @Sendable func midpoint(_ a: Sample, _ b: Sample) throws -> InterpolationSample {
                try review.midpoint(a, b, request: request)
            }
            // Use the adjacent encoded poses, never interpolation directly
            // between non-neighbouring points in the candidate segment.
            func propose(_ source: Request, spreadIDs: Set<String>) throws -> [RecitalEventMotion.Sample] {
                try RecitalEventMotion.candidate(
                    hands, request: source, geometry: stage.geometry, keyboard: keyboard, duration: source.duration,
                    spreadIDs: spreadIDs, spread: spread,
                    evidence: { try review.rejection($0, $1, request: source) }, checkBudget: checkBudget)
            }
            var proposal = try propose(request, spreadIDs: spreadIDs)
            let times = proposal.map(\.time)
            guard let first = proposal.first, first.time == request.window.lowerBound,
                  times.last == request.window.upperBound else { throw Failure.input("Incomplete event grid") }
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
                let original = try propose(prior, spreadIDs: [])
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
                          try midpoint(left, right).verified(for: request.events) else { continue }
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
            // The hand path is owned by the generator. This pass admits or
            // rejects its actual poses; it does not construct another path.
            let width = min(8, ProcessInfo.processInfo.activeProcessorCount)
            var withinBudget: Bool { mayContinue() }
            let auditStart = ContinuousClock.now
            try await Self.orderedAudits(path, width: width, evaluate: eventSample) { frame in
                if Self.seconds(started.duration(to: .now)) >= budget.maximumSeconds {
                    failures.append(.init(time: frame.time, reason: "Generation budget exhausted; remaining window has no output"))
                    try checkpoint?(.failure(failures.last!))
                    return false
                }
                try checkpoint?(.attempt(.init(time: frame.time, role: "event-pose-audit", initialValues: frame.values)))
                return true
            } commit: { frame, result, _ in
                switch result {
                case .success(let sample):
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
            let midStart = ContinuousClock.now
            try await Self.orderedAudits(edges, width: width) { edge in
                try midpoint(edge.a, edge.b)
            } begin: { edge in
                if withinBudget { return true }
                failures.append(.init(time: edge.time, reason: "Interpolation audit budget exhausted"))
                try checkpoint?(.failure(failures.last!))
                return false
            } commit: { edge, result, _ in
                let checked: InterpolationSample
                do {
                    checked = try result.get()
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
            let active = time == nil ? [] : request.events.filter { $0.handDuty(at: seconds).requiresContact }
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
            guard report.kind == RecitalNativeMotionGeneration.eventVersion, let context = report.eventContext,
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
            guard context.duration.isFinite, context.duration >= window.upperBound else {
                throw Failure.input("Event context")
            }
            let times = try RecitalEventMotion.times(report.events, within: 0...context.duration)
                .filter { window.contains($0) }
            var reviewed = Set<ClosedRange<Double>>()
            for edge in report.interpolationSamples where edge.verified(for: report.events) {
                guard reviewed.insert(edge.lowerTime...edge.upperTime).inserted else {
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
                    guard sample.eventVerified(for: report.events) else {
                        closeRun()
                        rejected.append(.init(time: time, reason: "Event pose failed native geometry review"))
                        continue
                    }
                    if let previous = run.last?.time, !reviewed.contains(previous...time) {
                        closeRun()
                        rejected.append(.init(time: (previous + time) / 2,
                                              reason: "Missing or failed geometric midpoint audit"))
                    }
                    do { run.append(try validatedPose(sample)) } catch is CancellationError { throw CancellationError() }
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
                if !report.events.contains(where: { first.time <= $0.start && $0.end <= run[run.count - 1].time }) {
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
                        method: "Native hand path, verified support, posed key surfaces, skin and front rail",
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
            let contacts = try request.events.filter { $0.handDuty(at: time) != .free }.map { event in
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
                    coreNormalY: a.normal.y, nativeNormalY: b.normal.y, duty: event.handDuty(at: time),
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
                        && $0.nativeNormalDot <= -0.2 && $0.nativeNormalY <= -0.2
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
                      edges[a].verified(for: request.events),
                      edges[b].verified(for: request.events),
                      samples[i - 1].eventVerified(for: request.events),
                      samples[i].eventVerified(for: request.events),
                      samples[i + 1].eventVerified(for: request.events),
                      samples[i].originalSupportValues == nil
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
                    guard before.verified(for: request.events),
                          after.verified(for: request.events) else { continue }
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
    private func verifyCorrectedPoses(
        _ poses: [RecitalCompleteMotionDocument.Pose], request: RecitalNativeMotionGeneration.Request,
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
}
