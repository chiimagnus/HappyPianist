import Combine
import Foundation
import Practice
import RealityKit
import SwiftUI
import Testing
import UIKit
import simd
@testable import HappyPianistAVP

/// The historical file is only a failed geometry seed. Current notes, gates, caps and
/// every acceptance measurement come from this native import and current performance.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["R1_NATIVE_CONTACT_PROBE"] == "1"))
struct RecitalContactPlannerTests {
    private struct Seed: Decodable, Sendable {
        struct Binding: Decodable, Sendable {
            struct Morph: Decodable, Sendable { let mesh: String; let names: [String] }
            let joints: [RecitalCompleteMotionDocument.Binding.Joint]
            let morphs: [Morph]
        }
        let binding: Binding
        let frames: [RecitalCompleteMotionDocument.Pose]
    }

    private struct Capture: Encodable, Sendable {
        struct Part: Encodable, Sendable {
            let id: String
            let hand: String
            let positions: [[Double]]
            let triangles: [UInt32]
        }
        struct Contact: Encodable, Sendable {
            let ids: [String]
            let midi: Int
            let hand: String
            let finger: Int
            let part: Int
            let triangle: Int
            let regionTriangle: Int
            let barycentric: [Double]
            let position: [Double]
            let normal: [Double]
            let distanceMeters: Double
            let signedNormalGapMeters: Double
            let projectionInside: Bool
            let normalDot: Double
        }
        struct Parameter: Encodable, Sendable {
            let joint: String
            let axis: [Double]
            let range: [Double]
            let initial: Double
            let final: Double
        }
        struct SurfaceSupport: Encodable, Sendable {
            let vertices: [Int]
            let weights: [Double]
            init(_ value: PianoHandSurfaceConstraints.Support) {
                vertices = value.vertices; weights = value.weights
            }
        }
        struct SurfacePair: Encodable, Sendable {
            let first: Int
            let second: Int
            init(_ value: PianoHandSurfaceConstraints.Pair) {
                first = value.first; second = value.second
            }
        }
        struct SurfaceFeatures: Encodable, Sendable {
            struct Key: Encodable, Sendable {
                let surfaceIndex: Int
                let support: SurfaceSupport
                let sourceTriangles: [Int]
            }
            /// Original faces and vertices use the unchanged flattened captured part order.
            let pairs: [SurfacePair]
            let keys: [Key]
            init(_ value: PianoHandSurfaceConstraints.Learned) {
                pairs = value.pairs.map(SurfacePair.init)
                keys = value.keys.map {
                    .init(surfaceIndex: $0.surfaceIndex, support: .init($0.support), sourceTriangles: $0.sourceTriangles)
                }
            }
        }
        struct SurfaceRow: Encodable, Sendable {
            let kind: String
            let pair: SurfacePair?
            let feature: Int?
            let surface: Int?
            let support: SurfaceSupport?
            init(_ value: PianoHandSurfaceConstraints.RowID) {
                switch value {
                case .pair(let p, let ordinal):
                    kind = "pair"; pair = .init(p); feature = ordinal; surface = nil; support = nil
                case .key(let index, let material):
                    kind = "key"; pair = nil; feature = nil; surface = index; support = .init(material)
                }
            }
        }
        struct CompleteSurface: Encodable, Sendable {
            struct PairEvent: Encodable, Sendable {
                let pair: SurfacePair
                let kind: String
            }
            struct KeyWitness: Encodable, Sendable {
                let surfaceIndex: Int
                let part: Int
                let triangle: Int
                let support: SurfaceSupport
                let pointInKey: [Double]
                let depthLowerBoundMeters: Double
                let depthUpperBoundMeters: Double
            }
            struct Issue: Encodable, Sendable {
                let surfaceIndex: Int?
                let part: Int?
                let triangle: Int?
                let secondTriangle: Int?
                let vertex: Int?
                let reason: String
            }
            struct MaterialStep: Encodable, Sendable {
                let vertex: Int
                let distanceMeters: Double
                init(_ value: PianoHandSurfaceConstraints.MaterialStep) {
                    vertex = value.vertex; distanceMeters = value.distanceMeters
                }
            }
            let vertexCount: Int
            let triangleCount: Int
            let skinStatus: String
            let pairs: [PairEvent]
            let keyWitnesses: [KeyWitness]
            let issues: [Issue]
            let reviewedKeyFaceCount: Int
            let depthBoundFacetTests: Int
            let maximumMaterialStep: MaterialStep?
            let materialStepViolations: [MaterialStep]
            /// Endpoint only; this flag does not certify the path between accepted values.
            let clear: Bool
            init(_ value: PianoHandSurfaceConstraints.Trace) {
                vertexCount = value.vertexCount; triangleCount = value.triangleCount; skinStatus = value.skinStatus
                pairs = value.pairs.map { .init(pair: .init($0.pair), kind: $0.kind) }
                keyWitnesses = value.keyWitnesses.map {
                    .init(surfaceIndex: $0.surfaceIndex, part: $0.part, triangle: $0.triangle, support: .init($0.support),
                        pointInKey: [$0.pointInKey.x, $0.pointInKey.y, $0.pointInKey.z],
                        depthLowerBoundMeters: $0.depthLowerBoundMeters, depthUpperBoundMeters: $0.depthUpperBoundMeters)
                }
                issues = value.issues.map {
                    .init(surfaceIndex: $0.surfaceIndex, part: $0.part, triangle: $0.triangle,
                        secondTriangle: $0.secondTriangle, vertex: $0.vertex, reason: $0.reason)
                }
                reviewedKeyFaceCount = value.reviewedKeyFaceCount; depthBoundFacetTests = value.depthBoundFacetTests
                maximumMaterialStep = value.maximumMaterialStep.map(MaterialStep.init)
                materialStepViolations = value.materialStepViolations.map(MaterialStep.init)
                clear = value.clear
            }
        }
        struct ConstraintCorrection: Encodable, Sendable {
            let parameterIndices: [Int]
            let sourceTrial: Int
            let correction: [Double]
            let physicalRowCount: Int
            let maximumInwardProposalResidual: Double
            let iterations: Int
            /// Projected correction against its own original unscaled rows.
            let maximumLinearPhysicalBackwardError: Double
            /// Original correction QP; no optimality certificate for the composed nonlinear step.
            let maximumNormalizedKKTResidual: Double

            init(_ value: PianoHandContactSolver.ConstraintCorrectionTrace) {
                parameterIndices = value.parameterIndices
                sourceTrial = value.sourceTrial
                correction = value.correction
                physicalRowCount = value.physicalRowCount
                maximumInwardProposalResidual = value.maximumInwardProposalResidual
                iterations = value.iterations
                maximumLinearPhysicalBackwardError = value.maximumLinearPhysicalBackwardError
                maximumNormalizedKKTResidual = value.maximumNormalizedKKTResidual
            }
        }
        struct ConstraintCorrectionPath: Encodable, Sendable {
            let parameterIndices: [Int]
            /// Actual material-veto slot; distinct from the source correction QP's proposal slot.
            let sourceTrial: Int
            let totalStep: [Double]
            /// Scales the stored original-start total step, not the source QP certificate.
            let fraction: Double

            init(_ value: PianoHandContactSolver.ConstraintCorrectionPathTrace) {
                parameterIndices = value.parameterIndices
                sourceTrial = value.sourceTrial
                totalStep = value.totalStep
                fraction = value.fraction
            }
        }
        struct ConstraintTrial: Encodable, Sendable {
            let iteration: Int
            let trial: Int
            let proposedValues: [Double]
            let evaluatedValues: [Double]?
            let fractions: [Double]
            let rejectedCMCDrivers: [Int]
            let rejectedMaterialIndices: [Int]
            let rejectedMaterialDistances: [Double]
            let physicalMerits: [Double]?
            let retainedBlocks: [Bool]
            let accepted: Bool
            let rejection: String?
            let corrections: [ConstraintCorrection]
            let correctionPaths: [ConstraintCorrectionPath]
            let correctionProposals: [ConstraintCorrection]
            let correctionFailures: [String?]
            let surfaceReview: CompleteSurface?
            let surfaceAddedRows: [SurfaceRow]
            let surfaceBlocksBefore: [[Int]]
            let surfaceBlocksAfter: [[Int]]
            let surfaceDirections: [Step.Constraint]
            let surfaceRelinearizedMerits: [Double]

            init(_ value: PianoHandContactSolver.ConstraintTrialTrace) {
                iteration = value.iteration
                trial = value.trial
                proposedValues = value.proposedValues
                evaluatedValues = value.evaluatedValues
                fractions = value.fractions
                rejectedCMCDrivers = value.rejectedCMCDrivers
                rejectedMaterialIndices = value.rejectedMaterialIndices
                rejectedMaterialDistances = value.rejectedMaterialDistances
                physicalMerits = value.physicalMerits
                retainedBlocks = value.retainedBlocks
                accepted = value.accepted
                rejection = value.rejection
                corrections = value.corrections.map(ConstraintCorrection.init)
                correctionPaths = value.correctionPaths.map(ConstraintCorrectionPath.init)
                correctionProposals = value.correctionProposals.map(ConstraintCorrection.init)
                correctionFailures = value.correctionFailures
                surfaceReview = value.surfaceReview.map(CompleteSurface.init)
                surfaceAddedRows = value.surfaceAddedRows.map(SurfaceRow.init)
                surfaceBlocksBefore = value.surfaceBlocksBefore
                surfaceBlocksAfter = value.surfaceBlocksAfter
                surfaceDirections = value.surfaceDirections.map(Step.Constraint.init)
                surfaceRelinearizedMerits = value.surfaceRelinearizedMerits
            }
        }
        /// Numerical search steps only; these are not a continuous performance trajectory.
        struct Step: Encodable, Sendable {
            struct Block: Encodable, Sendable {
                let parameterIndices: [Int]
                let damping: Double
                let acceptedFraction: Double
                let backtrackingReductions: Int
                let materialStepRejections: Int
                let cmcDomainRejections: Int
                let rejectedCMCDriverIndices: [Int]
                let maximumRejectedMaterialPointIndex: Int?
                let maximumRejectedMaterialStepMeters: Double?

                init(_ value: PianoHandContactSolver.BlockStepTrace) {
                    parameterIndices = value.parameterIndices
                    damping = value.damping
                    acceptedFraction = value.acceptedFraction
                    backtrackingReductions = value.backtrackingReductions
                    materialStepRejections = value.materialStepRejections
                    cmcDomainRejections = value.cmcDomainRejections
                    rejectedCMCDriverIndices = value.rejectedCMCDriverIndices
                    maximumRejectedMaterialPointIndex = value.maximumRejectedMaterialPointIndex
                    maximumRejectedMaterialStepMeters = value.maximumRejectedMaterialStepMeters
                }
            }
            struct Constraint: Encodable, Sendable {
                let parameterIndices: [Int]
                let physicalRowCount: Int
                let physicalProgress: Double
                let phaseOneIterations: Int
                let preferenceIterations: Int
                let preferenceAccepted: Bool
                let preferenceCombinationFraction: Double?
                let preferenceCombinationObjectiveDecrease: Double?
                let preferenceFailure: String?
                let supportPlaneCount: Int
                let maximumLinearMaterialStepMeters: Double
                let maximumLinearPhysicalBackwardError: Double
                let maximumNormalizedKKTResidual: Double

                init(_ value: PianoHandContactSolver.ConstraintStepTrace) {
                    parameterIndices = value.parameterIndices
                    physicalRowCount = value.physicalRowCount
                    physicalProgress = value.physicalProgress
                    phaseOneIterations = value.phaseOneIterations
                    preferenceIterations = value.preferenceIterations
                    preferenceAccepted = value.preferenceAccepted
                    preferenceCombinationFraction = value.preferenceCombinationFraction
                    preferenceCombinationObjectiveDecrease = value.preferenceCombinationObjectiveDecrease
                    preferenceFailure = value.preferenceFailure
                    supportPlaneCount = value.supportPlaneCount
                    maximumLinearMaterialStepMeters = value.maximumLinearMaterialStepMeters
                    maximumLinearPhysicalBackwardError = value.maximumLinearPhysicalBackwardError
                    maximumNormalizedKKTResidual = value.maximumNormalizedKKTResidual
                }
            }

            let iteration: Int
            let quadraticStep: [Double]
            let quadraticIterations: Int
            let maximumNormalizedKKTResidual: Double
            let values: [Double]
            let blocks: [Block]
            let sharedBacktrackingTrials: Int
            let materialStepRejections: Int
            let cmcDomainRejections: Int
            let rejectedCMCDriverIndices: [Int]
            let maximumRejectedMaterialPointIndex: Int?
            let maximumRejectedMaterialStepMeters: Double?
            let objectiveBefore: Double
            let objectiveAfter: Double
            let constraintSteps: [Constraint]
            let constraintFailures: [String?]
            let constraintCorrections: [ConstraintCorrection]
            let correctionPaths: [ConstraintCorrectionPath]
            let surfaceReview: CompleteSurface?

            init(_ value: PianoHandContactSolver.StepTrace) {
                iteration = value.iteration
                quadraticStep = value.quadraticStep
                quadraticIterations = value.quadraticIterations
                maximumNormalizedKKTResidual = value.maximumNormalizedKKTResidual
                values = value.values
                blocks = value.blocks.map(Block.init)
                sharedBacktrackingTrials = value.sharedBacktrackingTrials
                materialStepRejections = value.materialStepRejections
                cmcDomainRejections = value.cmcDomainRejections
                rejectedCMCDriverIndices = value.rejectedCMCDriverIndices
                maximumRejectedMaterialPointIndex = value.maximumRejectedMaterialPointIndex
                maximumRejectedMaterialStepMeters = value.maximumRejectedMaterialStepMeters
                objectiveBefore = value.objectiveBefore
                objectiveAfter = value.objectiveAfter
                constraintSteps = value.constraintSteps.map(Constraint.init)
                constraintFailures = value.constraintFailures
                constraintCorrections = value.constraintCorrections.map(ConstraintCorrection.init)
                correctionPaths = value.correctionPaths.map(ConstraintCorrectionPath.init)
                surfaceReview = value.surfaceReview.map(CompleteSurface.init)
            }
        }
        struct SkinReview: Encodable, Sendable {
            struct Intersection: Encodable, Sendable {
                let firstTriangle: Int
                let secondTriangle: Int
                let kind: String
            }
            struct Issue: Encodable, Equatable, Sendable {
                let firstTriangle: Int?
                let secondTriangle: Int?
                let vertex: Int?
                let reason: String
            }
            let scope: String
            let status: String
            let metrics: [String: Int]
            let elapsedSeconds: Double
            /// Flattened original part/triangle indices, including shared-vertex pairs.
            let intersections: [Intersection]
            let issues: [Issue]

            init(_ value: PianoSkinSurfaceReview.Report) {
                let m = value.metrics
                scope = PianoSkinSurfaceReview.scope
                status = value.status.rawValue
                metrics = ["originalVertices": m.originalVertices, "originalTriangles": m.originalTriangles,
                    "aabbCandidatePairs": m.aabbCandidatePairs, "separatedPairs": m.separatedPairs,
                    "sharedVertexPairs": m.sharedVertexPairs, "sharedEdgePairs": m.sharedEdgePairs,
                    "crossingPairs": m.crossingPairs, "coplanarOverlapPairs": m.coplanarOverlapPairs,
                    "boundaryContactPairs": m.boundaryContactPairs, "unresolvedPairs": m.unresolvedPairs]
                elapsedSeconds = m.elapsedSeconds
                intersections = value.intersections.map {
                    .init(firstTriangle: $0.firstTriangleIndex, secondTriangle: $0.secondTriangleIndex, kind: $0.kind.rawValue)
                }
                issues = value.issues.map {
                    .init(firstTriangle: $0.firstTriangleIndex, secondTriangle: $0.secondTriangleIndex,
                          vertex: $0.vertexIndex, reason: $0.reason.rawValue)
                }
            }
        }
        struct SurfaceDepthBound: Encodable, Sendable {
            let part: Int
            let midi: Int
            let depthBoundFacetTests: Int
        }
        struct Progress: Encodable, Sendable {
            let pass: Int
            let clearanceGroupCount: Int
            let materialPointCount: Int
            let iterations: Int
            let termination: String
            let values: [Double]
            let sourceMorphRows: [[Double]]
            let objective: Double
            let maximumContactDistanceMeters: Double
            let maximumNormalViolation: Double
            let minimumSearchMarginLowerBoundMeters: Double?
            let maximumClearanceDeficitMeters: Double
            let steps: [Step]
            let constraintTrials: [ConstraintTrial]
            let surfaceReview: CompleteSurface?
            let surfaceFeatures: SurfaceFeatures?
            let surfaceDepthBounds: [SurfaceDepthBound]
            let contactDistancesMeters: [Double]
            let contactProjectionsInside: [Bool]
            let violatingTriangles: Int
            let unresolvedTriangles: Int
            let skinSurfaceReview: SkinReview
        }
        struct Influence: Encodable, Sendable {
            let joint: Int
            let localPosition: [Double]
            let weight: Double

            init(_ value: PianoHandKinematics.Influence) {
                joint = value.joint
                localPosition = [value.localPosition.x, value.localPosition.y, value.localPosition.z, value.localPosition.w]
                weight = value.weight
            }
        }
        struct CMCDriver: Encodable, Sendable {
            let joint: Int
            let restLocalRotation: [Double]
            let side: String

            init(_ value: PianoCMCCorrectiveField.Driver) {
                joint = value.joint
                let q = value.restLocalRotation.vector
                restLocalRotation = [q.x, q.y, q.z, q.w]
                side = value.side == .left ? "left" : "right"
            }
        }
        struct CMCMaterial: Encodable, Sendable {
            let pointIndex: Int
            let driver: Int
            let influenceOffsets: [[[Double]]]
        }
        struct BaseJoint: Encodable, Sendable {
            let parent: Int?
            let translation: [Double]
            let rotation: [Double]
            let scale: [Double]
        }
        struct SearchGroup: Encodable, Sendable {
            let membershipIndex: Int
            let surfaceIndex: Int
        }
        struct KeyTriangles: Encodable, Sendable {
            let midi: Int
            let triangles: [[[Double]]]
        }
        struct TangentialPreference: Encodable, Sendable {
            let locationXZ: [Double]
            let scaleMeters: Double
            let referencePoint: [Double]
            let referenceNormal: [Double]
        }
        struct PadRegion: Encodable, Sendable {
            let markerName: String
            let hand: String
            let marker: [Int]
            /// Native part/vertex order is never welded; only calibration adjacency uses static signatures.
            let vertices: [[Int]]
            let triangles: [[Int]]
            let sourceTriangles: [[Int]]
            let referenceTriangle: Int
            let barycentric: [Double]

            init(_ value: RecitalContactPlanner.PadRegion) {
                markerName = value.markerName
                hand = value.hand.rawValue
                marker = [value.marker.part, value.marker.vertex]
                vertices = value.vertices.map { [$0.part, $0.vertex] }
                triangles = value.triangles.map { [$0.x, $0.y, $0.z] }
                sourceTriangles = value.sourceTriangles.map { [$0.part, $0.triangle] }
                referenceTriangle = value.referenceTriangle
                barycentric = [value.barycentric.x, value.barycentric.y, value.barycentric.z]
            }
        }
        struct PadCalibration: Encodable, Sendable {
            let markerName: String
            let faceCount: Int
            let materialVertexCount: Int
            let sortedPartTriangleUInt32LESHA256: String
        }
        struct SearchContact: Encodable, Sendable {
            let ids: [String]
            let hand: String
            let finger: Int
            let midi: Int
            let region: PadRegion
            /// Region vertex order into LastSearchInput.materialPoints' original-material prefix.
            let materialPointIndices: [Int]
        }
        struct LastSearchInput: Encodable, Sendable {
            let scope: String
            let pass: Int
            /// Native skin joint order; base-joint rotations are xyzw.
            let jointNames: [String]
            let baseJoints: [BaseJoint]
            let initialValues: [Double]
            /// Actual solver input, 16 column-major Doubles with canonical affine bottom row.
            let modelToContact: [Double]
            /// All original materials in captured parts/vertex order; virtual supports are separate surfaceFeatures.
            let originalMaterialPointCount: Int
            let materialPoints: [[Influence]]
            let cmcDrivers: [CMCDriver]
            let cmcSourceChannels: [String]
            /// Sparse by exact material index; absent means all 27 offsets are identically zero.
            let cmcMaterials: [CMCMaterial]
            let memberships: [[Int]]
            let groups: [SearchGroup]
            /// Finite contact caps and complete closed obstacle bodies retain their respective original face order.
            let caps: [KeyTriangles]
            let surfaces: [KeyTriangles]
            let contacts: [SearchContact]
            let tangentialPreferences: [TangentialPreference?]
            /// Original finite material supports supplied at this call's entry.
            let surfaceFeatures: SurfaceFeatures
        }
        struct Preparation: Encodable, Sendable {
            struct Anchor: Encodable, Sendable {
                let hand: String
                let joint: String
                let point: [Influence]
                let initial: [Double]
                let target: [Double]
                let actual: [Double]
                let actualFloat: [Double]
            }
            struct Hand: Encodable, Sendable {
                let hand: String
                let requestedLiftMeters: Double
                let initialMinimumY: Double
                let initialFloatMinimumY: Double
                let finalMinimumY: Double
                let finalFloatMinimumY: Double
            }
            struct Surface: Encodable, Sendable {
                let part: Int
                let midi: Int
                let status: String
                let violatingTriangles: Int
                let unresolvedTriangles: Int
                let depthBoundFacetTests: Int
            }
            let scope: String
            let readyForContactSearch: Bool
            let maximumIterations: Int
            let requestedClearanceMeters: Double
            let highestCapY: Double
            let sourceJointNames: [String]
            let bodySeedSourceJointTRS: [[[Double]]]
            let bodySeedMorphRows: [[Double]]
            let neutralSourceJointTRS: [[[Double]]]
            let preparedSourceJointTRS: [[[Double]]]
            let neutralMorphRows: [[Double]]
            let modelToContact: [Double]
            let jointNames: [String]
            let baseJoints: [BaseJoint]
            let parameters: [Parameter]
            let anchors: [Anchor]
            let hands: [Hand]
            let materialPointCount: Int
            /// Actual numerical search inputs; both counts are zero for target-only arm preparation.
            let clearanceGroupCount: Int
            let searchSurfaceCount: Int
            /// All posed keyboard caps checked by the independent height and whole-surface gates.
            let capCount: Int
            let iterations: Int
            let termination: String
            let objective: Double
            let maximumPointTargetDistanceMeters: Double
            let minimumSearchMarginLowerBoundMeters: Double?
            let maximumClearanceDeficitMeters: Double
            let steps: [Step]
            let surfaces: [Surface]
            let skinSurfaceReview: SkinReview

            init(_ value: RecitalContactPlanner.InitialPreparation, jointNames: [String], sourceJointNames: [String]) {
                func array(_ point: SIMD3<Double>) -> [Double] { [point.x, point.y, point.z] }
                scope = "single-24-step-fixed-finger-arm-preparation/all-original-material-2mm-trust-region/no-obstacle-search/numerical-start-not-performance-motion/full-original-hand-key-and-hand-intersection-gates"
                readyForContactSearch = value.readyForContactSearch
                maximumIterations = 24
                requestedClearanceMeters = PianoHandContactSolver.maximumMaterialStepMeters
                highestCapY = value.highestCapY
                self.sourceJointNames = sourceJointNames
                bodySeedSourceJointTRS = value.armReference.joints.map { [$0.position, $0.rotation, $0.scale] }
                bodySeedMorphRows = value.armReference.morphs
                neutralSourceJointTRS = value.neutralPose.joints.map { [$0.position, $0.rotation, $0.scale] }
                preparedSourceJointTRS = value.pose.joints.map { [$0.position, $0.rotation, $0.scale] }
                neutralMorphRows = value.neutralPose.morphs
                modelToContact = (0..<4).flatMap { index in
                    let c = value.modelToContact[index]
                    return [c.x, c.y, c.z, c.w]
                }
                self.jointNames = jointNames
                baseJoints = value.kinematics.joints.map { joint in
                    let q = joint.rotation.vector
                    return .init(parent: joint.parent, translation: array(joint.translation),
                        rotation: [q.x, q.y, q.z, q.w], scale: array(joint.scale))
                }
                parameters = value.kinematics.rotations.enumerated().map { index, variable in
                    .init(joint: jointNames[variable.joint], axis: array(variable.axis),
                        range: [variable.range.lowerBound, variable.range.upperBound], initial: 0,
                        final: value.search.values[index])
                }
                anchors = value.anchors.map {
                    .init(hand: $0.hand.rawValue, joint: $0.joint, point: $0.point.influences.map(Influence.init),
                        initial: array($0.initial), target: array($0.target), actual: array($0.actual),
                        actualFloat: array($0.actualFloat))
                }
                hands = value.hands.map {
                    .init(hand: $0.hand.rawValue, requestedLiftMeters: $0.requestedLiftMeters,
                        initialMinimumY: $0.initialMinimumY, initialFloatMinimumY: $0.initialFloatMinimumY,
                        finalMinimumY: $0.finalMinimumY, finalFloatMinimumY: $0.finalFloatMinimumY)
                }
                materialPointCount = value.clearanceGeometry.points.count
                clearanceGroupCount = value.clearanceGeometry.groups.count
                searchSurfaceCount = value.clearanceGeometry.surfaces.count
                capCount = value.capTriangles.count
                iterations = value.search.iterations
                termination = String(describing: value.search.termination)
                objective = value.search.objective
                maximumPointTargetDistanceMeters = value.search.maximumPointTargetDistanceMeters
                minimumSearchMarginLowerBoundMeters = value.search.minimumSearchMarginLowerBoundMeters
                maximumClearanceDeficitMeters = value.search.maximumClearanceDeficitMeters
                steps = value.search.steps.map(Step.init)
                skinSurfaceReview = .init(value.skinSurfaceReport)
                surfaces = value.surfaces.map { item in
                    .init(part: item.part, midi: item.midi, status: String(describing: item.report.status),
                        violatingTriangles: item.report.metrics.violatingTriangles,
                        unresolvedTriangles: item.report.metrics.unresolvedTriangles,
                        depthBoundFacetTests: item.report.metrics.depthBoundFacetTests)
                }
            }
        }
        struct Pin: Encodable, Sendable {
            let joint: String
            let position: [Float]
            let expected: [Float]
            let errorMeters: Double
        }
        let scope: String
        let performerSHA256: String
        let pianoSHA256: String
        let performanceSHA256: String
        let seedSHA256: String
        let time: Double
        let keyDepths: [Float]
        let keyLocalToPianoMatrices: [[Double]]
        let jointNames: [String]
        let jointLocalMatrices: [[Float]]
        let modelToPiano: [Float]
        let morphWeights: [String: [String: Float]]
        let sourceJointNames: [String]
        let sourceJointTRS: [[[Double]]]
        let sourceMorphRows: [[Double]]
        let bindingRestTRS: [[[Double]]]
        let initialPoseDefinition: String
        let preparation: Preparation
        let padRegionCalibration: [PadCalibration]
        let initialSourceJointTRS: [[[Double]]]
        let initialSourceMorphRows: [[Double]]
        let initialJointLocalMatrices: [[Float]]
        let initialParts: [Part]
        let parameters: [Parameter]
        let progress: [Progress]
        let lastSearchInput: LastSearchInput
        /// Final pass's actual Core result; every pass also retains its own actual trials in progress.
        let constraintTrials: [ConstraintTrial]
        let surfaceReview: CompleteSurface?
        let surfaceFeatures: SurfaceFeatures?
        let parts: [Part]
        let staticMaterialVertexIDs: [[Int]]
        let skinSurfaceReview: SkinReview
        let contacts: [Contact]
        let pins: [Pin]
        let passes: Int
        let searchIterations: Int
        let searchTermination: String
        let searchObjective: Double
        let candidateKeyboardChecksPass: Bool
        let candidateHandSurfaceChecksPass: Bool
        let candidateStaticHandChecksPass: Bool
        let candidateViolatingTriangles: Int
        let candidateUnresolvedTriangles: Int
        let surfaceDepthBounds: [SurfaceDepthBound]
        let preparationSeconds: Double
        let elapsedSeconds: Double
        let timingScope: String
    }

    private static func sameMaterial(_ lhs: PianoHandKinematics.MaterialPoint,
                                     _ rhs: PianoHandKinematics.MaterialPoint) -> Bool {
        guard lhs.influences.count == rhs.influences.count,
              zip(lhs.influences, rhs.influences).allSatisfy({ a, b in
                  a.joint == b.joint && a.weight.bitPattern == b.weight.bitPattern
                      && (0..<4).allSatisfy { a.localPosition[$0].bitPattern == b.localPosition[$0].bitPattern }
              }) else { return false }
        switch (lhs.cmcCorrection, rhs.cmcCorrection) {
        case (nil, nil): return true
        case let (a?, b?):
            return a.driver == b.driver && a.influenceOffsets.count == b.influenceOffsets.count
                && zip(a.influenceOffsets, b.influenceOffsets).allSatisfy { x, y in
                    x.count == y.count && zip(x, y).allSatisfy { p, q in
                        (0..<4).allSatisfy { p[$0].bitPattern == q[$0].bitPattern }
                    }
                }
        default: return false
        }
    }


    /// A same-chain endpoint checkpoint, not a published frame or a continuous-motion certificate.
    private struct PassCheckpoint: Encodable, Sendable {
        let scope: String
        let performanceSHA256: String
        let seedSHA256: String
        let pass: Int
        let values: [Double]
        let iterations: Int
        let termination: String
        let materialPointCount: Int
        let clearanceGroupCount: Int
        let acceptedStepCount: Int
        let sharedTrialCount: Int
        let maximumAcceptedSharedTrials: Int
        /// Lower bounds from accepted step records; failed/replanned QP calls are not all recorded here.
        let acceptedRecordQPStatistics: [String: Int]
        let maximumAcceptedKKTResidual: Double
        let objective: Double
        let coreMaximumContactDistanceMeters: Double
        let coreMaximumNormalViolation: Double
        let coreMinimumSearchMarginLowerBoundMeters: Double?
        let coreMaximumClearanceDeficitMeters: Double
        let actualFloatContacts: [Capture.Contact]
        let hasCompleteSurfaceReview: Bool
        let actualFloatSurfaceCounts: [String: Int]
        let actualFloatSkinStatus: String
        let actualFloatSkinCounts: [String: Int]
        let maximumAcceptedActualFloatMaterialStepMeters: Double?
        let surfaceFeatures: Capture.SurfaceFeatures?

        init(_ value: RecitalContactPlanner.Progress, scope: String,
             performanceSHA256: String, seedSHA256: String) {
            self.scope = scope; self.performanceSHA256 = performanceSHA256; self.seedSHA256 = seedSHA256
            pass = value.pass; values = value.values; iterations = value.iterations
            termination = String(describing: value.termination)
            materialPointCount = value.materialPointCount; clearanceGroupCount = value.clearanceGroupCount
            acceptedStepCount = value.steps.count; sharedTrialCount = value.constraintTrials.count
            maximumAcceptedSharedTrials = value.steps.map(\.sharedBacktrackingTrials).max() ?? 0
            let directions = value.steps.flatMap(\.constraintSteps)
            let corrections = value.steps.flatMap(\.constraintCorrections)
            acceptedRecordQPStatistics = [
                "quadraticIterationsLowerBound": value.steps.reduce(0) { $0 + $1.quadraticIterations },
                "phaseOneIterationsLowerBound": directions.reduce(0) { $0 + $1.phaseOneIterations },
                "preferenceIterationsLowerBound": directions.reduce(0) { $0 + $1.preferenceIterations },
                "correctionIterationsLowerBound": corrections.reduce(0) { $0 + $1.iterations },
                "directionRecords": directions.count, "correctionRecords": corrections.count,
                "maximumPhysicalRows": (directions.map(\.physicalRowCount) + corrections.map(\.physicalRowCount)).max() ?? 0
            ]
            maximumAcceptedKKTResidual = value.steps.map(\.maximumNormalizedKKTResidual).max() ?? 0
            objective = value.objective; coreMaximumContactDistanceMeters = value.maximumContactDistanceMeters
            coreMaximumNormalViolation = value.maximumNormalViolation
            coreMinimumSearchMarginLowerBoundMeters = value.minimumSearchMarginLowerBoundMeters
            coreMaximumClearanceDeficitMeters = value.maximumClearanceDeficitMeters
            actualFloatContacts = value.contacts.map(Self.contact)
            let surface = value.surfaceReview
            hasCompleteSurfaceReview = surface != nil
            actualFloatSurfaceCounts = [
                "originalVertices": surface?.vertexCount ?? 0, "originalTriangles": surface?.triangleCount ?? 0,
                "reviewedKeyFaces": surface?.reviewedKeyFaceCount ?? 0,
                "depthBoundFacetTests": surface?.depthBoundFacetTests ?? 0,
                "surfacePairs": surface?.pairs.count ?? 0, "keyWitnesses": surface?.keyWitnesses.count ?? 0,
                "surfaceIssues": surface?.issues.count ?? 0, "materialStepViolations": surface?.materialStepViolations.count ?? 0,
                "violatingTriangles": value.violatingTriangles, "unresolvedTriangles": value.unresolvedTriangles
            ]
            let metrics = value.skinSurfaceReport.metrics
            actualFloatSkinStatus = value.skinSurfaceReport.status.rawValue
            actualFloatSkinCounts = [
                "originalVertices": metrics.originalVertices, "originalTriangles": metrics.originalTriangles,
                "aabbCandidatePairs": metrics.aabbCandidatePairs, "separatedPairs": metrics.separatedPairs,
                "sharedVertexPairs": metrics.sharedVertexPairs, "sharedEdgePairs": metrics.sharedEdgePairs,
                "crossingPairs": metrics.crossingPairs, "coplanarOverlapPairs": metrics.coplanarOverlapPairs,
                "boundaryContactPairs": metrics.boundaryContactPairs, "unresolvedPairs": metrics.unresolvedPairs,
                "issues": value.skinSurfaceReport.issues.count
            ]
            maximumAcceptedActualFloatMaterialStepMeters = value.steps.compactMap {
                $0.surfaceReview?.maximumMaterialStep?.distanceMeters
            }.max()
            surfaceFeatures = value.surfaceFeatures.map(Capture.SurfaceFeatures.init)
        }

        static func contact(_ item: RecitalContactPlanner.ContactMeasurement) -> Capture.Contact {
            let contact = item.contact, p = item.position, n = item.normal
            return .init(ids: contact.ids, midi: contact.midi, hand: contact.hand.rawValue, finger: contact.finger,
                part: item.part, triangle: item.triangle, regionTriangle: item.regionTriangle,
                barycentric: [item.barycentric.x, item.barycentric.y, item.barycentric.z],
                position: [p.x, p.y, p.z], normal: [n.x, n.y, n.z],
                distanceMeters: item.distanceMeters, signedNormalGapMeters: item.signedNormalGapMeters,
                projectionInside: item.projectionInside, normalDot: item.normalDot)
        }

        func encoded() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return try encoder.encode(self)
        }

        func write(to directory: URL, logReceipt: Bool) throws {
            try Task.checkCancellation()
            let bytes = try encoded()
            let url = directory.appendingPathComponent("pass-\(pass).json")
            try #require((1...6).contains(pass) && !FileManager.default.fileExists(atPath: url.path))
            try Task.checkCancellation()
            try bytes.write(to: url, options: .atomic)
            if logReceipt {
                print("R1_CONTACT_PASS pass=\(pass) path=\(url.path) bytes=\(bytes.count) sha256=\(recitalTestHash(bytes))")
            }
        }
    }

    /// Empty-contact controls exercise callback semantics only. They are not musical contact evidence.
    private static func checkPassCallbackSemantics(planner: RecitalContactPlanner, time: Double,
        emptyNotes: RecitalPerformance, initial: RecitalCompleteMotionDocument.Pose,
        armReference: RecitalCompleteMotionDocument.Pose, modelToPiano: simd_float4x4,
        performanceSHA256: String, seedSHA256: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("R1PassCallbackControls-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let scope = "empty-contact-hook-semantics/not-musical-evidence"
        let plain = try planner.solve(at: time, performance: emptyNotes, initial: initial,
            armReference: armReference, modelToPiano: modelToPiano)
        let collected = try planner.solve(at: time, performance: emptyNotes, initial: initial,
            armReference: armReference, modelToPiano: modelToPiano) { progress in
                try PassCheckpoint(progress, scope: scope, performanceSHA256: performanceSHA256,
                    seedSHA256: seedSHA256).write(to: directory, logReceipt: false)
            }
        try #require(plain.staticHandChecksPass && collected.staticHandChecksPass)
        try #require(plain.passes == 1 && collected.passes == 1)
        #expect(plain.search.values == collected.search.values)
        #expect(plain.search.termination == collected.search.termination)
        #expect(plain.search.steps == collected.search.steps)
        #expect(plain.search.constraintTrials == collected.search.constraintTrials)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(try encoder.encode(plain.search.surfaceFeatures.map(Capture.SurfaceFeatures.init))
            == encoder.encode(collected.search.surfaceFeatures.map(Capture.SurfaceFeatures.init)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["pass-1.json"])
        #expect(try Data(contentsOf: directory.appendingPathComponent("pass-1.json"))
            == PassCheckpoint(try #require(collected.progress.first), scope: scope,
                performanceSHA256: performanceSHA256, seedSHA256: seedSHA256).encoded())

        // A real filesystem error must escape solve; no successful candidate substitutes for lost evidence.
        let blocker = directory.appendingPathComponent("regular-file")
        try Data([0]).write(to: blocker, options: .atomic)
        do {
            _ = try planner.solve(at: time, performance: emptyNotes, initial: initial,
                armReference: armReference, modelToPiano: modelToPiano) { progress in
                    try PassCheckpoint(progress, scope: scope, performanceSHA256: performanceSHA256,
                        seedSHA256: seedSHA256).write(to: blocker, logReceipt: false)
                }
            Issue.record("The pass callback's filesystem error did not propagate.")
        } catch {
            #expect((error as NSError).domain == NSCocoaErrorDomain)
        }

        for cancelAfterCallback in [false, true] {
            let cancelledDirectory = directory.appendingPathComponent(cancelAfterCallback ? "after" : "before")
            try FileManager.default.createDirectory(at: cancelledDirectory, withIntermediateDirectories: false)
            let cancelled = Task.detached {
                if !cancelAfterCallback { withUnsafeCurrentTask { $0?.cancel() } }
                return try planner.solve(at: time, performance: emptyNotes, initial: initial,
                    armReference: armReference, modelToPiano: modelToPiano) { progress in
                        try PassCheckpoint(progress, scope: scope, performanceSHA256: performanceSHA256,
                            seedSHA256: seedSHA256).write(to: cancelledDirectory, logReceipt: false)
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
            }
            do {
                _ = try await withTaskCancellationHandler { try await cancelled.value } onCancel: { cancelled.cancel() }
                Issue.record("A cancelled pass callback returned a candidate.")
            } catch {
                #expect(error is CancellationError)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: cancelledDirectory.path)
                == (cancelAfterCallback ? ["pass-1.json"] : []))
        }
        print("R1_CONTACT_PASS_CONTROLS scope=\(scope) nil-equivalence=checked early-return=checked io-error=checked cancellation=checked")
    }

    private static func checkPassReceipts(_ candidate: RecitalContactPlanner.Candidate, directory: URL,
        scope: String, performanceSHA256: String, seedSHA256: String) throws {
        try #require(candidate.progress.count == candidate.passes && (1...6).contains(candidate.passes))
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(files == (1...candidate.passes).map { "pass-\($0).json" })
        for (index, progress) in candidate.progress.enumerated() {
            #expect(progress.pass == index + 1 && progress.values.count == 68)
            let surface = try #require(progress.surfaceReview)
            #expect(surface.vertexCount == progress.materialPointCount && surface.vertexCount == 64_278)
            #expect(surface.triangleCount == 119_856)
            #expect(try Data(contentsOf: directory.appendingPathComponent("pass-\(progress.pass).json"))
                == PassCheckpoint(progress, scope: scope, performanceSHA256: performanceSHA256,
                    seedSHA256: seedSHA256).encoded())
            guard index > 0 else { continue }
            let previous = try #require(candidate.progress[index - 1].surfaceFeatures)
            let learned = try #require(progress.surfaceFeatures)
            #expect(Set(previous.pairs).isSubset(of: Set(learned.pairs)))
            let keys = Dictionary(uniqueKeysWithValues: learned.keys.map {
                (PianoHandSurfaceConstraints.RowID.key(surface: $0.surfaceIndex, support: $0.support), Set($0.sourceTriangles))
            })
            for key in previous.keys {
                let retained = try #require(keys[.key(surface: key.surfaceIndex, support: key.support)])
                #expect(Set(key.sourceTriangles).isSubset(of: retained))
            }
        }
        if candidate.passes > 1 {
            let previous = try #require(candidate.progress[candidate.passes - 2].surfaceFeatures)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            #expect(try encoder.encode(Capture.SurfaceFeatures(previous))
                == encoder.encode(Capture.SurfaceFeatures(candidate.lastSearchInput.surfaceFeatures)))
        }
    }

    @MainActor private final class Frames { var count = 0 }

    private struct ProbeView: View {
        let root: Entity
        var body: some View {
            VStack {
                Text("原生双手触键 · 萨蒂首和弦 · 待验收候选")
                    .accessibilityIdentifier("R1NativeContactProbe")
                RealityView { content in content.add(root) }
            }
            .frame(width: 900, height: 650)
        }
    }

    @MainActor @Test func currentChordUsesRealSkinCapsAndNativePublisher() async throws {
        let resources = try #require(Bundle.main.resourceURL).appendingPathComponent("R1NativeIKAssets.bundle")
        let bytes = try await Task.detached(priority: .userInitiated) {
            try Dictionary(uniqueKeysWithValues: [
                "spatial-assets.json", "performance.json", "piano-geometry.json", "plan.json",
                "performer.usdz", "piano.usdz", "native-import-contract.json", "contact-seed.json"
            ].map { ($0, try Data(contentsOf: resources.appendingPathComponent($0))) })
        }.value
        func data(_ name: String) throws -> Data { try #require(bytes[name]) }
        let seedSHA = "844cd6ac4ed2759df76a950ccb31989957c796aa448cf203b6c8dca1c7959437"
        let performanceSHA = "8d7ca1ac5e5502566ffde6e848332d234892e7f21a1803a578b296c636cc93e3"
        try #require(recitalTestHash(try data("contact-seed.json")) == seedSHA)
        try #require(recitalTestHash(try data("performance.json")) == performanceSHA)
        try #require(recitalTestHash(try data("plan.json")) == "23f2e8f49e04d591c530c318fd6f959ea45c3a3507187c54533ffd37f3b0def6")
        let decoded = try await Task.detached(priority: .userInitiated) {
            let decoder = JSONDecoder()
            return (
                try decoder.decode(RecitalSpatialAssets.self, from: bytes["spatial-assets.json"]!),
                try decoder.decode(RecitalPerformance.self, from: bytes["performance.json"]!),
                try decoder.decode(RecitalPianoGeometry.self, from: bytes["piano-geometry.json"]!),
                try decoder.decode(Seed.self, from: bytes["contact-seed.json"]!),
                try RecitalNativeImportContract.verified(data: bytes["native-import-contract.json"]!,
                    expectedSHA256: "0fd8159c3f2498d994846600862c45251d06a0f171066bdb2bcb9c3da89f0c3d"),
                try decoder.decode(ScorePerformancePlan.self, from: bytes["plan.json"]!))
        }.value
        let (assets, performance, geometry, seed, contract, plan) = decoded
        try #require(plan.physicalKeyValidationIssues.isEmpty)
        try #require(plan.id.rawValue == performance.source.nativePlanID)
        let planning = try #require(plan.physicalKeyPlan?.planning)
        try #require(planning.configuration == performance.source.jointPlanning)
        try #require(planning.configuration.algorithmID == "r1-bimanual-fingering-v2" && planning.configuration.candidateIndex == 7)
        try #require(plan.noteEvents.count == 455 && plan.physicalKeyPlan?.strokes.count == 455)
        try #require(performance.notes.count == 455 && performance.pedals.count == 157)
        try #require(recitalTestHash(try data("performer.usdz")) == assets.performer.sha256)
        try #require(recitalTestHash(try data("piano.usdz")) == assets.piano.sha256)
        try #require(assets.performerSourceSha256 == "a7894a0dd3005e755dd2c0fef29c7640272dfee48a3ee41ece3affdf2d3e0b2a")
        try #require(performance.source.sha256 == "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085")
        let performer = try await Entity(contentsOf: resources.appendingPathComponent("performer.usdz"))
        let piano = try await Entity(contentsOf: resources.appendingPathComponent("piano.usdz"))
        performer.stopAllAnimations(recursive: true)
        let prepared = try contract.prepare(performer, assets: assets)
        try #require(prepared.models.count == 1 && prepared.partCount == 22 && prepared.morphGroupCount == 8)
        let model = try #require(prepared.models.first?.entity)
        let nativeRest = Dictionary(uniqueKeysWithValues: zip(model.jointNames, model.jointTransforms))
        let sourceBinding = RecitalCompleteMotionDocument.Binding(joints: assets.joints.map {
            .init(name: $0.name, parent: $0.parent,
                rest: .init(position: $0.translation.map(Double.init),
                    rotation: $0.rotation.map(Double.init), scale: $0.scale.map(Double.init)))
        }, morphs: [])
        let sourcePaths = try sourceBinding.jointPaths()
        let binding = RecitalCompleteMotionDocument.Binding(joints: try sourceBinding.joints.enumerated().map { index, joint in
            let actual = try #require(nativeRest[sourcePaths[index]])
            let q = actual.rotation.vector
            return .init(name: joint.name, parent: joint.parent,
                rest: .init(position: [Double(actual.translation.x), Double(actual.translation.y), Double(actual.translation.z)],
                    rotation: [Double(q.x), Double(q.y), Double(q.z), Double(q.w)],
                    scale: [Double(actual.scale.x), Double(actual.scale.y), Double(actual.scale.z)]))
        }, morphs: assets.meshes.filter { !$0.morphChannels.isEmpty }.map {
            .init(mesh: $0.nativeID, source: $0.source, names: $0.morphChannels.map(\.name))
        })
        let publisher = try RecitalPerformerPose(imported: prepared, assets: assets, binding: binding)
        let seedFrame = try #require(seed.frames.last)
        let seedIndexes = Dictionary(uniqueKeysWithValues: seed.binding.joints.enumerated().map { ($0.element.name, $0.offset) })
        try #require(Set(seedIndexes.keys) == Set(binding.joints.map(\.name)))
        let aliases = [
            "Performer_Skin_P0": "GEO-body_male_realistic005",
            "Performer_Skin_P1": "GEO-body_male_realistic005_1",
            "Performer_Hand_l_P0": "Hand__-_Realistic",
            "Performer_Hand_l_P1": "Hand__-_Realistic_1",
            "Performer_Hand_r_P0": "Hand__-_Realistic001",
            "Performer_Hand_r_P1": "Hand__-_Realistic001_1",
            "Performer_Brow_l_P0": "Performer_Brow_l",
            "Performer_Brow_r_P0": "Performer_Brow_r"
        ]
        let morphs = try binding.morphs.map { row -> [Double] in
            let alias = try #require(aliases[row.mesh])
            let old = try #require(seed.binding.morphs.firstIndex { $0.mesh == alias })
            try #require(seed.binding.morphs[old].names == row.names)
            return seedFrame.morphs[old]
        }
        let time = 1.8333333333333335
        let currentNotes = performance.notes.filter { abs($0.time - time) < 1e-9 }
        try #require(currentNotes.count == 3 && Set(currentNotes.map(\.midi)) == Set([59, 62, 66]))
        try #require(currentNotes.allSatisfy { $0.hand == "right" })
        try #require(currentNotes.sorted { $0.midi < $1.midi }.map(\.finger) == [1, 3, 5])
        var maximumSeedOffsetDifference = 0.0
        let initialJoints = try binding.joints.map { joint -> RecitalCompleteMotionDocument.JointTransform in
            let old = seedFrame.joints[try #require(seedIndexes[joint.name])]
            let offsetDifference = simd_distance(SIMD3(old.position), SIMD3(joint.rest.position))
            let scaleDifference = simd_reduce_max(simd_abs(SIMD3(old.scale) - SIMD3(joint.rest.scale)))
            if joint.parent != nil {
                maximumSeedOffsetDifference = max(maximumSeedOffsetDifference, offsetDifference)
                try #require(offsetDifference < 0.000002)
            }
            try #require(scaleDifference < 0.000002)
            return .init(position: joint.parent == nil ? old.position : joint.rest.position,
                rotation: old.rotation, scale: joint.rest.scale)
        }
        let bodySeed = RecitalCompleteMotionDocument.Pose(time: time, joints: initialJoints, morphs: morphs)
        try binding.validate(bodySeed)
        let performerBinding = try await publisher.skinBinding(for: model)
        let skin = performerBinding.skin
        let cmc = try RecitalPerformerSkinBinding.CMCCorrectives(performer: performerBinding)
        await #expect(throws: RecitalCompleteMotionError.binding) {
            try await publisher.skinBinding(for: ModelEntity())
        }
        let keyboard = try await RecitalPianoContactSurface(piano: piano, geometry: geometry)
        let depths = try RecitalPianoMotion(performance: performance).keyDepths(at: time)
        for key in geometry.keys {
            let entity = try #require(piano.findEntity(named: key.node))
            entity.orientation = simd_quatf(angle: key.maxAngle * depths[key.midi - 21], axis: [1, 0, 0])
        }
        let stage = Entity(), scene = Entity()
        scene.addChild(piano)
        scene.addChild(performer)
        scene.scale = .init(repeating: 0.6)
        scene.orientation = simd_quatf(angle: .pi / 3, axis: [1, 0, 0])
        scene.position = SIMD3<Float>(0, 0, 0.12) - scene.orientation.act(SIMD3<Float>(0, 0.76, 0.12) * 0.6)
        stage.addChild(scene)
        let light = DirectionalLight()
        light.light.intensity = 2_000
        light.look(at: [0, 0, 0], from: [-2, 4, 3], relativeTo: nil)
        stage.addChild(light)
        let windowScene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIHostingController(rootView: ProbeView(root: stage))
        window.frame = CGRect(x: 0, y: 0, width: 900, height: 650)
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            stage.children.removeAll()
        }
        try await waitForRecitalState({ model.scene != nil }, timeout: .seconds(20))
        let frames = Frames()
        let actualScene = try #require(model.scene)
        let subscription = actualScene.subscribe(to: SceneEvents.Update.self) { _ in
            Task { @MainActor in frames.count += 1 }
        }
        defer { subscription.cancel() }
        let pins = Dictionary(uniqueKeysWithValues: zip(binding.joints.map(\.name), sourcePaths).map { name, path in
            (name, model.pins.set(named: "r1_contact_\(name)", skeletalJointName: path))
        })
        defer { for name in pins.keys { model.pins.remove(named: "r1_contact_\(name)") } }
        let preparationModelToPiano = model.transformMatrix(relativeTo: piano)
        let preparationStarted = ContinuousClock.now
        let preparationWork = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let planner = try RecitalContactPlanner(performer: performerBinding, piano: keyboard)
            let result = try planner.prepareInitial(at: time, performance: performance,
                body: bodySeed, modelToPiano: preparationModelToPiano)
            return (planner, result)
        }
        let (planner, preparation) = try await withTaskCancellationHandler {
            try await preparationWork.value
        } onCancel: {
            preparationWork.cancel()
        }
        try Task.checkCancellation()
        let preparationElapsed = preparationStarted.duration(to: .now)
        let preparationSeconds = Double(preparationElapsed.components.seconds)
            + Double(preparationElapsed.components.attoseconds) / 1e18
        let timingScope = "wall/preparationSeconds=planner-construction-neutral-shape-and-single-24-step-target-arm-approach-with-all-material-2mm-and-full-surface-review/elapsedSeconds=planner.solve-only/excludes-asset-import-scene-readback-input-checks-publication"
        // Reviewed C4 native materials: all ordered original faces independently reproduced from raw buffers.
        // These are probe expectations, never production region-selection data.
        let expectedRegions: [(String, Int, String)] = [
            ("thumb_tip_l", 918, "36537ef0562dfd85978f9dcbe5c8c0890595028ffb9dfb369edd16080f499c9e"),
            ("index_tip_l", 1027, "a15fbb0ecd964ba4c039165fc2ec4a9a4fbe54491164c2cf160092916093eab0"),
            ("middle_tip_l", 1172, "c939df1a485388d318a798ec620dc9b5b6ad49679a28560daf5624aa40db7f16"),
            ("ring_tip_l", 1194, "9e9e1141cc303a1691c2aae6c69550f031b2b28e050f17f62aff261a981272bf"),
            ("little_tip_l", 1365, "88d0243351b0f9c4f076b90cd33f2040990b8c90fb6118516e86f4d7d9fae43a"),
            ("thumb_tip_r", 918, "09d513a1241dbe79a01da77af738d01d115ec6704a4ec52b8e91f1a283cb3b15"),
            ("index_tip_r", 1027, "2d9f0bfb1f41784d73a7c8d46f6945cac22e9c186d72b11aae7ff76c32e42b33"),
            ("middle_tip_r", 1172, "893183c732854c180321e2cad1fb21b494e42b56639babc555df676c413b29f6"),
            ("ring_tip_r", 1194, "1d810a111bcadfeace47b8ceb72f98706a01c2a97ea54d5b0484394db06aadc4"),
            ("little_tip_r", 1365, "2c20caa8fb1aed570d70102cb32ce5fc0da62ce5e9cde9f9ba35ebc25f1ffde6")
        ]
        try #require(planner.padRegions.count == expectedRegions.count)
        let padCalibration = try expectedRegions.map { name, faceCount, expectedSHA -> Capture.PadCalibration in
            let region = try #require(planner.padRegions[name])
            var bytes = Data()
            for face in region.sourceTriangles {
                for value in [face.part, face.triangle] {
                    var integer = UInt32(value).littleEndian
                    withUnsafeBytes(of: &integer) { bytes.append(contentsOf: $0) }
                }
            }
            let sha = recitalTestHash(bytes)
            print("R1_PAD_REGION name=\(name) faces=\(region.sourceTriangles.count) vertices=\(region.vertices.count) sha256=\(sha)")
            try #require(region.sourceTriangles.count == faceCount && sha == expectedSHA)
            return .init(markerName: name, faceCount: region.sourceTriangles.count,
                materialVertexCount: region.vertices.count, sortedPartTriangleUInt32LESHA256: sha)
        }
        let initial = preparation.pose
        let fingerNames = Set(["l", "r"].flatMap { side in
            ["thumb", "index", "middle", "ring", "little"].flatMap { digit in
                (1...3).map { "\(digit)_\($0)_\(side)" }
            }
        })
        let preparedArmNames = Set(preparation.kinematics.rotations.map {
            skin.joints[$0.joint].name.split(separator: "/").last!.description
        })
        let armNames = Set(["l", "r"].flatMap { side in ["upperarm", "forearm", "hand"].map { "\($0)_\(side)" } })
        #expect(preparedArmNames.isSubset(of: armNames))
        #expect(preparation.kinematics.rotations.allSatisfy { $0.range == (-0.18...0.18) })
        for index in binding.joints.indices {
            #expect(initial.joints[index].position == bodySeed.joints[index].position)
            #expect(initial.joints[index].scale == bodySeed.joints[index].scale)
            if fingerNames.contains(binding.joints[index].name) {
                #expect(initial.joints[index].rotation == binding.joints[index].rest.rotation)
            } else if !preparedArmNames.contains(binding.joints[index].name) {
                #expect(initial.joints[index].rotation == bodySeed.joints[index].rotation)
            }
        }
        let fixedJoint = try #require(binding.joints.firstIndex { $0.parent != nil })
        for changesScale in [false, true] {
            var invalid = bodySeed.joints
            let old = invalid[fixedJoint]
            var position = old.position, scale = old.scale
            if changesScale { scale[0] += 0.000001 } else { position[0] += 0.000001 }
            invalid[fixedJoint] = .init(position: position, rotation: old.rotation, scale: scale)
            let frame = RecitalCompleteMotionDocument.Pose(time: time, joints: invalid, morphs: bodySeed.morphs)
            #expect(throws: RecitalCompleteMotionError.binding) {
                try planner.prepareInitial(at: time, performance: performance, body: frame, modelToPiano: preparationModelToPiano)
            }
            #expect(throws: RecitalCompleteMotionError.binding) {
                try planner.solve(at: time, performance: performance, initial: frame,
                    armReference: bodySeed, modelToPiano: preparationModelToPiano)
            }
        }
        let handMeshes: Set<String> = ["Performer_Hand_l_P0", "Performer_Hand_l_P1",
            "Performer_Hand_r_P0", "Performer_Hand_r_P1"]
        var neutralHandRows = 0
        for index in binding.morphs.indices {
            if handMeshes.contains(binding.morphs[index].mesh) {
                #expect(initial.morphs[index].count == 27)
                #expect(initial.morphs[index].allSatisfy { $0 == 0 })
                neutralHandRows += 1
            } else {
                #expect(initial.morphs[index] == bodySeed.morphs[index])
            }
        }
        #expect(neutralHandRows == 4)
        let active = try planner.contacts(at: time, performance: performance)
        #expect(Set(active.flatMap(\.ids)) == Set(currentNotes.map(\.id)))
        let held = try #require(currentNotes.first)
        func withNotes(_ notes: [RecitalPerformance.Note]) -> RecitalPerformance {
            .init(performanceSchemaVersion: performance.performanceSchemaVersion, id: performance.id,
                leadInSeconds: performance.leadInSeconds, duration: performance.duration, source: performance.source,
                notes: notes, pedals: performance.pedals, measures: performance.measures)
        }
        let oneNote = withNotes([held])
        let begin = try #require(held.attackStart), end = try #require(held.releaseEnd)
        for value in [begin, begin + (end - begin) / 2, end] {
            #expect(try planner.contacts(at: value, performance: oneNote).flatMap(\.ids) == [held.id])
        }
        if begin > 0 { #expect(try planner.contacts(at: begin.nextDown, performance: oneNote).isEmpty) }
        if end < performance.duration { #expect(try planner.contacts(at: end.nextUp, performance: oneNote).isEmpty) }
        let emptyNotes = withNotes([])
        #expect(try planner.contacts(at: time, performance: emptyNotes).isEmpty)
        func expectMorphRows(_ rows: [[Double]]) throws {
            let groups = Array(try #require(model.components[BlendShapeWeightsComponent.self]).weightSet)
            #expect(groups.count == binding.morphs.count)
            for (rowIndex, row) in binding.morphs.enumerated() {
                let spec = try #require(assets.meshes.first { $0.source == row.source })
                let group = try #require(groups.first { $0.id.hasPrefix(spec.nativeID + "/") })
                let expected = Dictionary(uniqueKeysWithValues: zip(spec.morphChannels.map(\.nativeName), rows[rowIndex].map(Float.init)))
                #expect(Dictionary(uniqueKeysWithValues: zip(group.weightNames, group.weights)) == expected)
            }
        }
        let distinctMorphs = binding.morphs.enumerated().map { row, morph in
            morph.names.indices.map { Double((row + 1) * 100 + $0) / 100_000 }
        }
        let distinctPose = RecitalCompleteMotionDocument.Pose(time: time,
            joints: binding.joints.map(\.rest), morphs: distinctMorphs)
        try publisher.apply(distinctPose)
        try expectMorphRows(distinctMorphs)
        let mappedDistinct = try performerBinding.morphWeights(for: distinctPose)
        let observedDistinct = try RecitalSkinSurface.Pose(model: model).morphWeights
        #expect(mappedDistinct == observedDistinct)
        try publisher.apply(initial)
        try expectMorphRows(initial.morphs)

        func expectRejectedMorphs(_ rows: [[Double]]) throws {
            let beforeJoints = model.jointTransforms.map(\.matrix)
            let beforeMorphs = try RecitalSkinSurface.Pose(model: model).morphWeights
            let invalid = RecitalCompleteMotionDocument.Pose(time: time,
                joints: binding.joints.map(\.rest), morphs: rows)
            #expect(throws: RecitalCompleteMotionError.shape) { try publisher.apply(invalid) }
            #expect(throws: RecitalCompleteMotionError.shape) { try performerBinding.morphWeights(for: invalid) }
            #expect(model.jointTransforms.map(\.matrix) == beforeJoints)
            #expect(try RecitalSkinSurface.Pose(model: model).morphWeights == beforeMorphs)
        }
        let lastMorphRow = initial.morphs.count - 1
        try expectRejectedMorphs(Array(initial.morphs.dropLast()))
        try expectRejectedMorphs(initial.morphs + [[]])
        var shortRow = initial.morphs
        shortRow[lastMorphRow].removeLast()
        try expectRejectedMorphs(shortRow)
        var extraChannel = initial.morphs
        extraChannel[lastMorphRow].append(0)
        try expectRejectedMorphs(extraChannel)
        for value in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude] {
            var invalid = initial.morphs
            invalid[lastMorphRow][invalid[lastMorphRow].count - 1] = value
            try expectRejectedMorphs(invalid)
        }
        let initialFrame = frames.count
        try await waitForRecitalState({ frames.count >= initialFrame + 3 }, timeout: .seconds(20))
        let initialNative = try RecitalSkinSurface.Pose(model: model, relativeTo: piano)
        let inputWeights = initialNative.morphWeights
        let modelToPiano = initialNative.modelToOutput
        let mappedInitial = try performerBinding.morphWeights(for: initial)
        try #require(mappedInitial == inputWeights)
        try #require(modelToPiano == preparationModelToPiano)
        let initialNativeIndexes = Dictionary(uniqueKeysWithValues: initialNative.jointNames.enumerated().map { ($0.element, $0.offset) })
        try #require(preparation.skinPose.morphWeights == initialNative.morphWeights)
        for (index, name) in preparation.skinPose.jointNames.enumerated() {
            let observedIndex = try #require(initialNativeIndexes[name])
            try #require(preparation.skinPose.jointTransforms[index] == initialNative.jointTransforms[observedIndex])
        }

        // All actual material vertices must agree with the independent Float skin path.
        let comparison = try await Task.detached(priority: .userInitiated) {
            let nativeIndexes = Dictionary(uniqueKeysWithValues: initialNative.jointNames.enumerated().map { ($0.element, $0.offset) })
            let sourceIndexes = Dictionary(uniqueKeysWithValues: sourcePaths.enumerated().map { ($0.element, $0.offset) })
            let actual = try skin.deform(initialNative)
            let materials = try skin.materialPoints(morphWeights: inputWeights, cmcCorrections: cmc.materialCorrections)
            let originalPoints = materials.flatMap { $0 }
            let preparationPoints = preparation.clearanceGeometry.points
            let exactPreparationMaterials = originalPoints.count == preparationPoints.count
                && zip(originalPoints, preparationPoints).allSatisfy { Self.sameMaterial($0, $1) }
            try #require(exactPreparationMaterials)
            try #require(originalPoints.count == 64_278)
            try #require(preparation.clearanceGeometry.surfaces.isEmpty)
            try #require(preparation.clearanceGeometry.groups.isEmpty)
            try #require(preparation.search.minimumSearchMarginLowerBoundMeters == nil,
                "No preparation obstacle query was executed; nil is not a collision-clearance certificate.")
            try #require(preparation.search.maximumClearanceDeficitMeters == 0)
            try #require(skin.parts.count == 4 && keyboard.keys.map(\.midi) == Array(21...108))
            try #require(preparation.capTriangles.count == keyboard.keys.count)
            try #require(preparation.capTriangles.allSatisfy { !$0.isEmpty })
            try #require(preparation.surfaces.count == skin.parts.count * keyboard.keys.count)
            for part in skin.parts.indices {
                let reviewed = preparation.surfaces.filter { $0.part == part }
                try #require(reviewed.map(\.midi) == keyboard.keys.map(\.midi),
                    "Each original hand part must be reviewed against all 88 actual keys after preparation.")
            }
            try #require(actual.count == skin.parts.count)
            for (observed, source) in zip(actual, skin.parts) {
                try #require(observed.id == source.id && observed.hand == source.hand)
                try #require(observed.triangles == source.triangles && observed.positions.count == source.positions.count)
            }
            let joints = try skin.joints.map { joint -> PianoHandKinematics.Joint in
                let source = initial.joints[try #require(sourceIndexes[joint.name])]
                return .init(parent: joint.parent, translation: SIMD3(source.position),
                    rotation: simd_quatd(vector: SIMD4(source.rotation)), scale: SIMD3(source.scale))
            }
            try #require(nativeIndexes.count == joints.count)
            let kinematics = try PianoHandKinematics(joints: joints, rotations: [], cmcDrivers: cmc.drivers)
            let result = try kinematics.evaluate(values: [], points: materials.flatMap { $0 })
            var offset = 0, error = 0.0
            for surface in actual {
                for p in surface.positions {
                    let source = result.pointPositions[offset]
                    let output = modelToPiano * SIMD4<Float>(SIMD3<Float>(source), 1)
                    error = max(error, Double(simd_distance(p, SIMD3(output.x, output.y, output.z))))
                    offset += 1
                }
            }
            try #require(offset == 64_278)
            let review = try planner.reviewSkinSurfaces(actual)
            try #require(skin.materialVertexIDs.map(\.count) == skin.parts.map { $0.positions.count })
            try #require(Set(skin.materialVertexIDs.flatMap { $0 }).count == 59_932)
            try #require(review.metrics.originalVertices == 64_278 && review.metrics.originalTriangles == 119_856)
            try #require(review.status == preparation.skinSurfaceReport.status)
            try #require(review.intersections == preparation.skinSurfaceReport.intersections)
            try #require(Capture.SkinReview(review).issues == Capture.SkinReview(preparation.skinSurfaceReport).issues)
            return (error: error, surfaces: actual, materials: materials)
        }.value
        let materialError = comparison.error
        #expect(materialError < 0.000002)
        print("R1_CONTACT_INPUT materialVertices=64278 maxMaterialDifferenceMeters=\(materialError) maxSeedOffsetDifferenceMeters=\(maximumSeedOffsetDifference) nativeParts=\(prepared.partCount) nativeMorphGroups=\(prepared.morphGroupCount)")

        let preparationURL = FileManager.default.temporaryDirectory.appendingPathComponent("R1ContactPreparation.json")
        let preparationCaptureWork = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let capture = Capture.Preparation(preparation, jointNames: skin.joints.map(\.name),
                sourceJointNames: binding.joints.map(\.name))
            let bytes = try JSONEncoder().encode(capture)
            try Task.checkCancellation()
            try bytes.write(to: preparationURL, options: .atomic)
            return (capture: capture, bytes: bytes.count, sha256: recitalTestHash(bytes))
        }
        let preparationReceipt = try await withTaskCancellationHandler {
            try await preparationCaptureWork.value
        } onCancel: {
            preparationCaptureWork.cancel()
        }
        try Task.checkCancellation()
        let preparationCapture = preparationReceipt.capture
        let preparationReady = preparation.readyForContactSearch
        print("R1_CONTACT_PREPARATION path=\(preparationURL.path) bytes=\(preparationReceipt.bytes) sha256=\(preparationReceipt.sha256) ready=\(preparationReady) seconds=\(preparationSeconds) termination=\(preparation.search.termination) maximumAnchorErrorMeters=\(preparation.search.maximumPointTargetDistanceMeters)")
        let visible = Double(ProcessInfo.processInfo.environment["R1_NATIVE_CONTACT_VISIBLE_SECONDS"] ?? "0") ?? 0
        #expect(preparationReady,
            "The fixed-finger arm preparation failed its real target/height/full-surface checks; no contact solve or old-pose fallback is permitted.")
        if !preparationReady {
            if visible > 0 { try await Task.sleep(for: .seconds(min(visible, 60))) }
            return
        }

        let callbackControls = Task.detached(priority: .userInitiated) {
            try await Self.checkPassCallbackSemantics(planner: planner, time: time, emptyNotes: emptyNotes,
                initial: initial, armReference: preparation.armReference, modelToPiano: modelToPiano,
                performanceSHA256: performanceSHA, seedSHA256: seedSHA)
        }
        try await withTaskCancellationHandler { try await callbackControls.value } onCancel: { callbackControls.cancel() }
        let start = ContinuousClock.now
        let work = Task.detached(priority: .userInitiated) {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("R1ContactPasses-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let scope = "solver-pass/actual-Float-endpoint/not-native-published-or-continuous"
            let candidate = try planner.solve(at: time, performance: performance, initial: initial,
                armReference: preparation.armReference, modelToPiano: modelToPiano) { progress in
                    do {
                        try PassCheckpoint(progress, scope: scope, performanceSHA256: performanceSHA,
                            seedSHA256: seedSHA).write(to: directory, logReceipt: true)
                    } catch {
                        print("R1_CONTACT_PASS_EVIDENCE_FAILURE pass=\(progress.pass) error=\(error)")
                        throw error
                    }
                }
            try Self.checkPassReceipts(candidate, directory: directory, scope: scope,
                performanceSHA256: performanceSHA, seedSHA256: seedSHA)
            return candidate
        }
        let candidate = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
        let elapsed = start.duration(to: .now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        try Task.checkCancellation()
        let sourceIndexes = Dictionary(uniqueKeysWithValues: sourcePaths.enumerated().map { ($0.element, $0.offset) })
        for parameter in candidate.kinematics.rotations {
            let name = skin.joints[parameter.joint].name
            guard armNames.contains(name.split(separator: "/").last!.description) else { continue }
            let source = try #require(sourceIndexes[name])
            let q = candidate.kinematics.joints[parameter.joint].rotation.vector
            #expect([q.x, q.y, q.z, q.w] == bodySeed.joints[source].rotation)
            #expect(parameter.range == (-0.18...0.18))
        }
        try publisher.apply(candidate.pose)
        let publishFrame = frames.count
        try await waitForRecitalState({ frames.count >= publishFrame + 3 }, timeout: .seconds(20))
        let observed = try RecitalSkinSurface.Pose(model: model, relativeTo: piano)
        let actualSkin = try await Task.detached(priority: .userInitiated) { try skin.deform(observed) }.value
        let observedIndexes = Dictionary(uniqueKeysWithValues: observed.jointNames.enumerated().map { ($0.element, $0.offset) })
        var worldMatrices: [simd_float4x4] = []
        for joint in skin.joints {
            let local = observed.jointTransforms[try #require(observedIndexes[joint.name])]
            worldMatrices.append(joint.parent.map { worldMatrices[$0] * local } ?? local)
        }
        let pinResults = try skin.joints.enumerated().map { index, joint -> Capture.Pin in
            let shortName = try #require(joint.name.split(separator: "/").last).description
            let p = try #require(pins[shortName]?.position(relativeTo: piano))
            let expected4 = observed.modelToOutput * worldMatrices[index][3]
            let expected = SIMD3(expected4.x, expected4.y, expected4.z)
            return .init(joint: shortName, position: [p.x, p.y, p.z],
                expected: [expected.x, expected.y, expected.z], errorMeters: Double(simd_distance(p, expected)))
        }
        #expect(pinResults.count == 61)
        #expect((pinResults.map(\.errorMeters).max() ?? .infinity) < 0.000004)
        var maximumPublishedMatrixDifference = 0.0
        for (index, name) in candidate.skinPose.jointNames.enumerated() {
            let actual = observed.jointTransforms[try #require(observedIndexes[name])]
            for column in 0..<4 {
                maximumPublishedMatrixDifference = max(maximumPublishedMatrixDifference,
                    Double(simd_reduce_max(simd_abs(actual[column] - candidate.skinPose.jointTransforms[index][column]))))
            }
        }
        #expect(maximumPublishedMatrixDifference == 0)
        #expect(observed.morphWeights == candidate.skinPose.morphWeights)
        #expect(observed.modelToOutput == candidate.skinPose.modelToOutput)
        let publishedMeasurements = try await Task.detached(priority: .userInitiated) {
            try RecitalContactPlanner.measureContacts(candidate.contacts.map(\.contact),
                skin: skin, surfaces: actualSkin, caps: candidate.lastSearchInput.posedKeys.map(\.cap))
        }.value
        for (planned, published) in zip(candidate.contacts, publishedMeasurements) {
            #expect(planned.part == published.part && planned.triangle == published.triangle)
            #expect(planned.regionTriangle == published.regionTriangle && planned.barycentric == published.barycentric)
            #expect(planned.position == published.position && planned.normal == published.normal)
            #expect(planned.distanceMeters == published.distanceMeters)
        }
        let publishedSkinReview = try await Task.detached(priority: .userInitiated) {
            try planner.reviewSkinSurfaces(actualSkin)
        }.value
        #expect(publishedSkinReview.status == candidate.skinSurfaceReport.status)
        #expect(publishedSkinReview.intersections == candidate.skinSurfaceReport.intersections)
        #expect(Capture.SkinReview(publishedSkinReview).metrics == Capture.SkinReview(candidate.skinSurfaceReport).metrics)
        #expect(Capture.SkinReview(publishedSkinReview).issues == Capture.SkinReview(candidate.skinSurfaceReport).issues)
        for invalid in ["missingPart", "partOrder", "partID", "hand", "vertexCount", "triangleOrder"] {
            var surfaces = actualSkin
            let source = surfaces[0]
            switch invalid {
            case "missingPart": surfaces.removeLast()
            case "partOrder": surfaces.swapAt(0, 1)
            case "partID": surfaces[0] = .init(id: "wrong", hand: source.hand, positions: source.positions, triangles: source.triangles)
            case "hand": surfaces[0] = .init(id: source.id, hand: .right, positions: source.positions, triangles: source.triangles)
            case "vertexCount": surfaces[0] = .init(id: source.id, hand: source.hand, positions: Array(source.positions.dropLast()), triangles: source.triangles)
            default:
                var triangles = source.triangles
                triangles.swapAt(0, 1)
                surfaces[0] = .init(id: source.id, hand: source.hand, positions: source.positions, triangles: triangles)
            }
            #expect(throws: RecitalContactPlanner.Failure.self) { try planner.reviewSkinSurfaces(surfaces) }
        }
        let actualContacts = publishedMeasurements.map(PassCheckpoint.contact)
        var maximumKeyMatrixDifference = 0.0
        let keyMatrices = try geometry.keys.map { key -> [Double] in
            let matrix = try #require(piano.findEntity(named: key.node)).transformMatrix(relativeTo: piano)
            let spec = keyboard.keys[key.midi - 21]
            let expected = spec.restTransform * simd_float4x4(simd_quatf(angle: spec.maxAngle * depths[key.midi - 21], axis: [1, 0, 0]))
            for column in 0..<4 {
                maximumKeyMatrixDifference = max(maximumKeyMatrixDifference,
                    Double(simd_reduce_max(simd_abs(matrix[column] - expected[column]))))
            }
            return (0..<4).flatMap { i in [Double(matrix[i].x), Double(matrix[i].y), Double(matrix[i].z), Double(matrix[i].w)] }
        }
        #expect(maximumKeyMatrixDifference < 0.000001)
        print("R1_CONTACT_KEY_READBACK maximumMatrixDifference=\(maximumKeyMatrixDifference)")
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("R1ContactCandidateSkin.json")
        let receipt = try await Task.detached(priority: .userInitiated) {
            let searchInput = candidate.lastSearchInput
            let clearance = searchInput.clearanceGeometry
            let lastProgress = try #require(candidate.progress.last)
            let jointNames = skin.joints.map(\.name)
            try #require(candidate.skinPose.jointNames == jointNames)
            try #require(candidate.kinematics.joints.count == jointNames.count)
            try #require(zip(candidate.kinematics.joints, skin.joints).allSatisfy { $0.parent == $1.parent })
            try cmc.validate(candidate.pose)
            let publishedWeights = try performerBinding.morphWeights(for: candidate.pose)
            try #require(candidate.skinPose.morphWeights == publishedWeights)
            try #require(candidate.kinematics.cmcDrivers.count == 2)
            let finalCorePositions = try candidate.kinematics.positions(values: candidate.search.values,
                points: Array(clearance.points.prefix(64_278)))
            var maximumDynamicMaterialError = 0.0
            for (point, actual) in zip(finalCorePositions, actualSkin.flatMap(\.positions)) {
                let output = searchInput.modelToContact * SIMD4(point, 1)
                maximumDynamicMaterialError = max(maximumDynamicMaterialError,
                    simd_distance(SIMD3(output.x, output.y, output.z), SIMD3<Double>(actual)))
            }
            try #require(maximumDynamicMaterialError < 0.000002)
            print("R1_CMC_MATERIAL dynamicPoints=\(clearance.points.filter { $0.cmcCorrection != nil }.count) maxDifferenceMeters=\(maximumDynamicMaterialError)")
            try #require(lastProgress.pass == candidate.passes)
            try #require(lastProgress.materialPointCount == clearance.points.count)
            try #require(lastProgress.clearanceGroupCount == clearance.groups.count)
            let expectedInitial = candidate.progress.dropLast().last?.values ?? candidate.initialValues
            try #require(searchInput.initialValues.map(\.bitPattern) == expectedInitial.map(\.bitPattern))
            try #require(searchInput.initialValues.count == candidate.kinematics.rotations.count)
            try #require(keyboard.keys.map(\.midi) == Array(21...108))
            let posedKeys = searchInput.posedKeys
            try #require(clearance.surfaces.count == keyboard.keys.count)
            try #require(posedKeys.map(\.midi) == keyboard.keys.map(\.midi))
            func sameTriangle(_ lhs: PianoContactGeometry.Triangle, _ rhs: PianoContactGeometry.Triangle) -> Bool {
                (0..<3).allSatisfy { lhs.a[$0].bitPattern == rhs.a[$0].bitPattern
                    && lhs.b[$0].bitPattern == rhs.b[$0].bitPattern && lhs.c[$0].bitPattern == rhs.c[$0].bitPattern }
            }
            for index in posedKeys.indices {
                let posed = posedKeys[index], original = keyboard.keys[index]
                try #require(posed.depth.bitPattern == depths[index].bitPattern)
                try #require(!posed.triangles.isEmpty && posed.triangles.count == original.triangles.count,
                    "Every original key face, including sides, bottom and separate closed components, must enter the obstacle input.")
                try #require(posed.capTriangles.count == original.capTriangleIndices.count)
                try #require(zip(posed.capTriangles, original.capTriangleIndices).allSatisfy {
                    sameTriangle($0.0, posed.triangles[$0.1])
                }, "Finite contact caps must remain the exact subset of this same posed complete key body.")
                let vertices = posed.triangles.flatMap { [$0.a, $0.b, $0.c] }
                let minimum = vertices.dropFirst().reduce(vertices[0]) { simd_min($0, $1) }
                let maximum = vertices.dropFirst().reduce(vertices[0]) { simd_max($0, $1) }
                try #require(clearance.surfaces[index].minimum == minimum && clearance.surfaces[index].maximum == maximum,
                    "Obstacle broad phase must span the complete posed key in all three axes.")
            }
            try #require(comparison.materials.count == skin.parts.count)
            try #require(comparison.surfaces.count == skin.parts.count && actualSkin.count == skin.parts.count)
            let originalCount = comparison.materials.reduce(0) { $0 + $1.count }
            try #require(originalCount == 64_278 && clearance.points.count == originalCount)
            var offset = 0
            for part in skin.parts.indices {
                let original = comparison.materials[part]
                let before = comparison.surfaces[part], after = actualSkin[part], source = skin.parts[part]
                try #require(before.id == source.id && after.id == source.id)
                try #require(before.hand == source.hand && after.hand == source.hand)
                try #require(before.triangles == source.triangles && after.triangles == source.triangles)
                try #require(original.count == source.positions.count)
                try #require(before.positions.count == original.count && after.positions.count == original.count)
                let prefix = clearance.points[offset..<(offset + original.count)]
                let identical = zip(original, prefix).allSatisfy { Self.sameMaterial($0, $1) }
                try #require(identical, "Last search must retain the exact native material prefix, including w and weight bits.")
                offset += original.count
            }
            try #require(clearance.points.allSatisfy { point in
                !point.influences.isEmpty && point.influences.allSatisfy { influence in
                    jointNames.indices.contains(influence.joint) && influence.weight.isFinite
                        && influence.weight >= 0 && (0..<4).allSatisfy { influence.localPosition[$0].isFinite }
                }
            })
            let allOriginalIndices = Set(0..<originalCount)
            for surface in clearance.surfaces.indices {
                let originals = clearance.groups.filter { $0.surfaceIndex == surface }.flatMap(\.pointIndices)
                    .filter { $0 < originalCount }
                try #require(originals.count == originalCount && Set(originals) == allOriginalIndices,
                    "Contact search must retain every original material point in each of the 88 key constraint sets.")
            }

            // ponytail: 同一组原材料成员跨 88 键共享；只压缩完全相同的原序数组，有限面支撑单独保存。
            var memberships: [[Int]] = []
            var membershipIndexes: [[Int]: Int] = [:]
            let groups = try clearance.groups.map { group -> Capture.SearchGroup in
                try #require(clearance.surfaces.indices.contains(group.surfaceIndex))
                try #require(!group.pointIndices.isEmpty && group.pointIndices.allSatisfy { clearance.points.indices.contains($0) })
                let index: Int
                if let existing = membershipIndexes[group.pointIndices] {
                    index = existing
                } else {
                    index = memberships.count
                    memberships.append(group.pointIndices)
                    membershipIndexes[group.pointIndices] = index
                }
                return .init(membershipIndex: index, surfaceIndex: group.surfaceIndex)
            }
            try #require(searchInput.tangentialPreferences.count == candidate.contacts.count)
            let preferences = try searchInput.tangentialPreferences.enumerated().map { index, preference -> Capture.TangentialPreference? in
                guard let preference else { return nil }
                let midi = candidate.contacts[index].contact.midi
                let cap = posedKeys[midi - 21].cap
                let reference = try #require(try cap.verticalContact(at: [preference.locationXZ.x, 0, preference.locationXZ.y]))
                try #require(preference.scaleMeters == PianoHandContactSolver.contactDistanceScaleMeters)
                return .init(locationXZ: [preference.locationXZ.x, preference.locationXZ.y],
                    scaleMeters: preference.scaleMeters,
                    referencePoint: [reference.point.x, reference.point.y, reference.point.z],
                    referenceNormal: [reference.geometricNormal.x, reference.geometricNormal.y, reference.geometricNormal.z])
            }
            try #require(searchInput.contacts.count == candidate.contacts.count)
            var partOffsets: [Int] = [], partOffset = 0
            for part in skin.parts { partOffsets.append(partOffset); partOffset += part.positions.count }
            let searchContacts = try searchInput.contacts.map { input -> Capture.SearchContact in
                let contact = input.contact, region = contact.region
                try RecitalContactPlanner.validatePadRegion(region, skin: skin)
                try #require(input.materialPointIndices == region.vertices.map { partOffsets[$0.part] + $0.vertex })
                try #require(input.materialPointIndices.allSatisfy { $0 >= 0 && $0 < originalCount })
                return .init(ids: contact.ids, hand: contact.hand.rawValue, finger: contact.finger, midi: contact.midi,
                    region: .init(region), materialPointIndices: input.materialPointIndices)
            }
            let searchCapture = Capture.LastSearchInput(
                scope: "last-pass-only/actual-native-search-input/full-original-materials-and-finite-supports/finite-contact-caps-and-complete-key-bodies/no-continuous-path-acceptance", pass: candidate.passes,
                jointNames: jointNames,
                baseJoints: candidate.kinematics.joints.map { joint in
                    let q = joint.rotation.vector
                    return .init(parent: joint.parent,
                        translation: [joint.translation.x, joint.translation.y, joint.translation.z],
                        rotation: [q.x, q.y, q.z, q.w], scale: [joint.scale.x, joint.scale.y, joint.scale.z])
                },
                initialValues: searchInput.initialValues,
                modelToContact: (0..<4).flatMap { i in
                    let c = searchInput.modelToContact[i]
                    return [c.x, c.y, c.z, c.w]
                },
                originalMaterialPointCount: originalCount,
                materialPoints: clearance.points.map { $0.influences.map(Capture.Influence.init) },
                cmcDrivers: candidate.kinematics.cmcDrivers.map(Capture.CMCDriver.init),
                cmcSourceChannels: RecitalPerformerSkinBinding.CMCCorrectives.sourceNames,
                cmcMaterials: clearance.points.enumerated().compactMap { index, point in
                    guard let correction = point.cmcCorrection else { return nil }
                    return .init(pointIndex: index, driver: correction.driver,
                        influenceOffsets: correction.influenceOffsets.map { row in row.map { [$0.x, $0.y, $0.z, $0.w] } })
                },
                memberships: memberships, groups: groups,
                caps: posedKeys.map { key in
                    .init(midi: key.midi, triangles: key.capTriangles.map {
                        [[$0.a.x, $0.a.y, $0.a.z], [$0.b.x, $0.b.y, $0.b.z], [$0.c.x, $0.c.y, $0.c.z]]
                    })
                }, surfaces: posedKeys.map { key in
                    .init(midi: key.midi, triangles: key.triangles.map {
                        [[$0.a.x, $0.a.y, $0.a.z], [$0.b.x, $0.b.y, $0.b.z], [$0.c.x, $0.c.y, $0.c.z]]
                    })
                }, contacts: searchContacts, tangentialPreferences: preferences, surfaceFeatures: .init(searchInput.surfaceFeatures))
            let capture = Capture(scope: "current-score/native-published-single-frame/keyboard-and-original-hand-intersections/no-body-or-performance-acceptance",
                performerSHA256: assets.performer.sha256, pianoSHA256: assets.piano.sha256,
                performanceSHA256: performanceSHA, seedSHA256: seedSHA, time: time,
                keyDepths: depths, keyLocalToPianoMatrices: keyMatrices, jointNames: observed.jointNames,
                jointLocalMatrices: observed.jointTransforms.map { m in (0..<4).flatMap { i in [m[i].x, m[i].y, m[i].z, m[i].w] } },
                modelToPiano: (0..<4).flatMap { i in [modelToPiano[i].x, modelToPiano[i].y, modelToPiano[i].z, modelToPiano[i].w] },
                morphWeights: observed.morphWeights, sourceJointNames: binding.joints.map(\.name),
                sourceJointTRS: candidate.pose.joints.map { [$0.position, $0.rotation, $0.scale] },
                sourceMorphRows: candidate.pose.morphs,
                bindingRestTRS: binding.joints.map { [$0.rest.position, $0.rest.rotation, $0.rest.scale] },
                initialPoseDefinition: "native-binding-rest-fingers/bounded-arm-preparation-with-original-body-reference/dynamic-author-rest-relative-27-CMC-source-field/canonical-named-Float-morph-accumulation/raw-prepared-pose-before-contact-all-joint-normalization",
                preparation: preparationCapture, padRegionCalibration: padCalibration,
                initialSourceJointTRS: initial.joints.map { [$0.position, $0.rotation, $0.scale] },
                initialSourceMorphRows: initial.morphs,
                initialJointLocalMatrices: initialNative.jointTransforms.map { m in (0..<4).flatMap { i in [m[i].x, m[i].y, m[i].z, m[i].w] } },
                initialParts: comparison.surfaces.map { .init(id: $0.id, hand: $0.hand.rawValue,
                    positions: $0.positions.map { [Double($0.x), Double($0.y), Double($0.z)] }, triangles: $0.triangles) },
                parameters: candidate.kinematics.rotations.enumerated().map { index, parameter in
                    .init(joint: skin.joints[parameter.joint].name,
                        axis: [parameter.axis.x, parameter.axis.y, parameter.axis.z],
                        range: [parameter.range.lowerBound, parameter.range.upperBound],
                        initial: candidate.initialValues[index], final: candidate.search.values[index])
                },
                progress: candidate.progress.map { item in
                    .init(pass: item.pass, clearanceGroupCount: item.clearanceGroupCount,
                        materialPointCount: item.materialPointCount, iterations: item.iterations,
                        termination: String(describing: item.termination), values: item.values,
                        sourceMorphRows: item.sourceMorphRows, objective: item.objective,
                        maximumContactDistanceMeters: item.maximumContactDistanceMeters,
                        maximumNormalViolation: item.maximumNormalViolation,
                        minimumSearchMarginLowerBoundMeters: item.minimumSearchMarginLowerBoundMeters,
                        maximumClearanceDeficitMeters: item.maximumClearanceDeficitMeters,
                        steps: item.steps.map(Capture.Step.init),
                        constraintTrials: item.constraintTrials.map(Capture.ConstraintTrial.init),
                        surfaceReview: item.surfaceReview.map(Capture.CompleteSurface.init),
                        surfaceFeatures: item.surfaceFeatures.map(Capture.SurfaceFeatures.init),
                        surfaceDepthBounds: item.surfaceDepthBounds.map {
                            .init(part: $0.part, midi: $0.midi, depthBoundFacetTests: $0.depthBoundFacetTests)
                        },
                        contactDistancesMeters: item.contacts.map(\.distanceMeters),
                        contactProjectionsInside: item.contacts.map(\.projectionInside),
                        violatingTriangles: item.violatingTriangles, unresolvedTriangles: item.unresolvedTriangles,
                        skinSurfaceReview: .init(item.skinSurfaceReport))
                },
                lastSearchInput: searchCapture,
                constraintTrials: candidate.search.constraintTrials.map(Capture.ConstraintTrial.init),
                surfaceReview: candidate.search.surfaceReview.map(Capture.CompleteSurface.init),
                surfaceFeatures: candidate.search.surfaceFeatures.map(Capture.SurfaceFeatures.init),
                parts: actualSkin.map { .init(id: $0.id, hand: $0.hand.rawValue,
                    positions: $0.positions.map { [Double($0.x), Double($0.y), Double($0.z)] }, triangles: $0.triangles) },
                staticMaterialVertexIDs: skin.materialVertexIDs, skinSurfaceReview: .init(publishedSkinReview),
                contacts: actualContacts, pins: pinResults, passes: candidate.passes,
                searchIterations: candidate.search.iterations, searchTermination: String(describing: candidate.search.termination),
                searchObjective: candidate.search.objective, candidateKeyboardChecksPass: candidate.keyboardContactChecksPass,
                candidateHandSurfaceChecksPass: candidate.handSurfaceChecksPass,
                candidateStaticHandChecksPass: candidate.staticHandChecksPass,
                candidateViolatingTriangles: candidate.surfaces.reduce(0) { $0 + $1.report.metrics.violatingTriangles },
                candidateUnresolvedTriangles: candidate.surfaces.reduce(0) { $0 + $1.report.metrics.unresolvedTriangles },
                surfaceDepthBounds: candidate.surfaces.map {
                    .init(part: $0.part, midi: $0.midi, depthBoundFacetTests: $0.report.metrics.depthBoundFacetTests)
                },
                preparationSeconds: preparationSeconds, elapsedSeconds: seconds, timingScope: timingScope)
            let encoded = try JSONEncoder().encode(capture)
            try encoded.write(to: output, options: .atomic)
            return (bytes: encoded.count, sha256: recitalTestHash(encoded),
                violations: capture.candidateViolatingTriangles, unresolved: capture.candidateUnresolvedTriangles)
        }.value
        print("R1_CONTACT_CAPTURE path=\(output.path) bytes=\(receipt.bytes) sha256=\(receipt.sha256)")
        print("R1_CONTACT_RESULT passes=\(candidate.passes) termination=\(candidate.search.termination) preparationSeconds=\(preparationSeconds) seconds=\(seconds) timingScope=\(timingScope) violations=\(receipt.violations) unresolved=\(receipt.unresolved) publishedMatrixDifference=\(maximumPublishedMatrixDifference) contacts=\(actualContacts.map { [$0.distanceMeters, $0.normalDot, $0.projectionInside ? 1 : 0] })")

        // Every accepted numerical endpoint uses the actual same-source Float full surface gate.
        // This does not certify the FK/CMC or native interpolation path between those endpoints.
        for pass in candidate.progress {
            #expect(pass.materialPointCount == 64_278)
            for step in pass.steps {
                #expect(step.surfaceReview?.clear == true)
                #expect(step.surfaceReview?.vertexCount == 64_278 && step.surfaceReview?.triangleCount == 119_856)
                #expect((step.surfaceReview?.maximumMaterialStep?.distanceMeters ?? .infinity) <= 0.002)
                #expect(step.sharedBacktrackingTrials <= 16)
            }
            #expect(pass.constraintTrials.allSatisfy { !$0.accepted || $0.surfaceReview?.clear == true })
        }

        // Malformed transactions must leave the complete last native pose untouched.
        let before = model.jointTransforms.map(\.matrix)
        var invalid = candidate.pose.joints
        let original = invalid[0]
        invalid[0] = .init(position: [.nan, 0, 0], rotation: original.rotation, scale: original.scale)
        #expect(throws: RecitalCompleteMotionError.binding) {
            try publisher.apply(.init(time: time, joints: invalid, morphs: candidate.pose.morphs))
        }
        #expect(model.jointTransforms.map(\.matrix) == before)
        #expect(try RecitalSkinSurface.Pose(model: model).morphWeights == observed.morphWeights)
        var invalidMorphs = candidate.pose.morphs
        let lastRow = invalidMorphs.count - 1
        invalidMorphs[lastRow][invalidMorphs[lastRow].count - 1] = .nan
        try expectRejectedMorphs(invalidMorphs)
        #expect(model.jointTransforms.map(\.matrix) == before)
        try expectMorphRows(candidate.pose.morphs)

        print("R1_SKIN_SURFACE_RESULT status=\(publishedSkinReview.status.rawValue) metrics=\(Capture.SkinReview(publishedSkinReview).metrics) seconds=\(publishedSkinReview.metrics.elapsedSeconds)")
        let handSurfaceChecksPass = candidate.handSurfaceChecksPass
        #expect(handSurfaceChecksPass, "Candidate remains failed until every original hand surface passes crossing, coplanar-overlap and unresolved checks.")
        #expect(candidate.staticHandChecksPass == (candidate.keyboardContactChecksPass && handSurfaceChecksPass))
        let keyboardChecksPass = candidate.keyboardContactChecksPass
        #expect(keyboardChecksPass, "Candidate remains failed until finite contact and every original hand/key face pass.")
        #expect(actualContacts.allSatisfy {
            $0.projectionInside && $0.distanceMeters < 0.0004 && $0.normalDot <= -0.2 + 1e-8 && $0.normal[1] <= -0.2
        })
        if visible > 0 { try await Task.sleep(for: .seconds(min(visible, 60))) }
    }
}


@Suite struct RecitalPadRegionTests {
    private typealias Planner = RecitalContactPlanner
    private typealias Skin = RecitalSkinSurface
    private struct Fixture {
        let skin: Skin
        let rest: [PianoHandKinematics.Joint]
        let names: [String]

        func regions() throws -> [String: Planner.PadRegion] {
            try Planner.calibratePadRegions(skin: skin, rest: rest, jointNames: names)
        }
    }

    /// Two original parts meet along a UV seam. Other fully distal faces are dorsal,
    /// proximal, or disconnected, so distal influence alone cannot define a pad.
    private func fixture(change: String = "") throws -> Fixture {
        var joints: [Skin.Joint] = [.init(name: "root", parent: nil, inverseBind: matrix_identity_float4x4)]
        var rest: [PianoHandKinematics.Joint] = [
            .init(parent: nil, translation: .zero, rotation: simd_quatd(vector: [0, 0, 0, 1]), scale: .one)
        ]
        var names = ["root"], parts: [Skin.Part] = []
        let marker = SIMD3<Float>(0, 0.03125, -0.0078125)
        for side in ["l", "r"] {
            let hand: Skin.Hand = side == "l" ? .left : .right
            var p0: [SIMD3<Float>] = [], p1: [SIMD3<Float>] = []
            var t0: [UInt32] = [], t1: [UInt32] = []
            var w0: [Skin.Influence] = [], w1: [Skin.Influence] = []
            for (digitIndex, digit) in ["thumb", "index", "middle", "ring", "little"].enumerated() {
                let distal = joints.count, tip = distal + 1
                let q = side == "l" ? SIMD4<Double>(0, 0, 0, 1) : SIMD4<Double>(0, 1, 0, 0)
                let translation = SIMD3<Double>(Double(digitIndex) * 0.125, side == "l" ? 0 : 1, 0)
                var world = simd_float4x4(simd_quatf(vector: SIMD4<Float>(q)))
                world.columns.3 = SIMD4(SIMD3<Float>(translation), 1)
                var tipWorld = world
                tipWorld.columns.3 = world * SIMD4(marker, 1)
                names += ["\(digit)_3_\(side)", "\(digit)_tip_\(side)"]
                joints += [
                    .init(name: names[distal], parent: 0, inverseBind: simd_inverse(world)),
                    .init(name: names[tip], parent: distal, inverseBind: simd_inverse(tipWorld))
                ]
                rest += [
                    .init(parent: 0, translation: translation, rotation: simd_quatd(vector: q), scale: .one),
                    .init(parent: distal, translation: SIMD3<Double>(marker),
                        rotation: simd_quatd(vector: [0, 0, 0, 1]), scale: .one)
                ]
                func transformed(_ point: SIMD3<Float>) -> SIMD3<Float> {
                    let p = world * SIMD4(point, 1)
                    return [p.x, p.y, p.z]
                }
                let a = marker, b = marker + SIMD3<Float>(0.015625, 0, 0)
                let c = marker + SIMD3<Float>(0, 0.015625, 0), d = b + SIMD3<Float>(0, 0.015625, 0)
                let base0 = UInt32(p0.count)
                p0 += [a, c, b].map(transformed)
                t0 += [base0, base0 + 1, base0 + 2]
                for _ in 0..<3 { w0 += [.init(joint: distal, weight: 1), .init(joint: 999, weight: 0)] }
                let base1 = UInt32(p1.count)
                let disconnected = [a, c, b].map { $0 + SIMD3<Float>(0.0625, 0, 0) }
                let dorsal = [a, c, b].map { SIMD3<Float>($0.x, $0.y, -$0.z) }
                let proximal = [a, c, b].map { $0 - SIMD3<Float>(0, 0.09375, 0) }
                let points = [b, c, d] + disconnected + dorsal + proximal
                p1 += points.map(transformed)
                for triangle in 0..<4 {
                    let start = base1 + UInt32(triangle * 3)
                    t1 += [start, start + 1, start + 2]
                }
                for _ in points { w1 += [.init(joint: distal, weight: 1), .init(joint: 777, weight: 0)] }
            }
            var offsets = Array(repeating: SIMD3<Float>.zero, count: p1.count)
            if side == "l" {
                if change == "position" { p1[0].x += 0.000001 }
                if change == "weight" {
                    w1[0] = .init(joint: 1, weight: 0.999999)
                    w1[1] = .init(joint: 2, weight: 0.000001)
                }
                if change == "morph" { offsets[0].x = 0.000001 }
                if change == "normal" { t0.swapAt(1, 2) }
                if change == "missing-marker" { names[2] = "missing"; joints[2] = .init(name: "missing", parent: 1, inverseBind: joints[2].inverseBind) }
                if change == "missing-distal" { names[1] = "missing"; joints[1] = .init(name: "missing", parent: 0, inverseBind: joints[1].inverseBind) }
                if change == "misplaced-marker" {
                    rest[2] = .init(parent: 1, translation: [0, 0.125, 0],
                        rotation: rest[2].rotation, scale: rest[2].scale)
                }
            }
            if change == "pinched-marker" && side == "l" {
                // A second valid palmar component touches only the same marker material class.
                let base = UInt32(p0.count)
                p0 += [p0[0], p0[1] + SIMD3<Float>(0, 0.03125, 0), p0[2] + SIMD3<Float>(0.03125, 0, 0)]
                t0 += [base, base + 1, base + 2]
                for _ in 0..<3 { w0 += [.init(joint: 1, weight: 1), .init(joint: 999, weight: 0)] }
            }
            let morphName = change == "morph-name" && side == "l" ? "different-shape" : "shape-A"
            parts += [
                .init(id: "hand-\(side)-P0", hand: hand, positions: p0, triangles: t0, influences: w0,
                    influencesPerVertex: 2, morphGroupID: "\(side)-P0",
                    morphs: [.init(name: "shape-A", offsets: Array(repeating: .zero, count: p0.count)),
                             .init(name: "shape-B", offsets: Array(repeating: .zero, count: p0.count))]),
                .init(id: "hand-\(side)-P1", hand: hand, positions: p1, triangles: t1, influences: w1,
                    influencesPerVertex: 2, morphGroupID: "\(side)-P1",
                    morphs: [.init(name: "shape-B", offsets: Array(repeating: .zero, count: p1.count)),
                             .init(name: morphName, offsets: offsets)])
            ]
        }
        return .init(skin: try Skin(joints: joints, parts: parts), rest: rest, names: names)
    }

    @Test func mirroredDigitsKeepOriginalFacesAndMaterialVerticesAcrossUVSeams() throws {
        let value = try fixture(), regions = try value.regions()
        #expect(regions.count == 10)
        for side in ["l", "r"] {
            let part = side == "l" ? 0 : 2
            for (digit, name) in ["thumb", "index", "middle", "ring", "little"].enumerated() {
                let region = try #require(regions["\(name)_tip_\(side)"])
                #expect(region.sourceTriangles == [
                    .init(part: part, triangle: digit), .init(part: part + 1, triangle: digit * 4)
                ])
                #expect(region.vertices.count == 6) // Four static classes, six original native vertices.
                #expect(region.referenceTriangle == 0 && region.barycentric == [1, 0, 0])
                #expect(region.marker == .init(part: part, vertex: digit * 3))
                try Planner.validatePadRegion(region, skin: value.skin)
            }
        }
    }

    @Test(arguments: ["position", "weight", "morph", "morph-name"])
    func staticMaterialDifferencesCannotBeWeldedEvenWithZeroMorphWeights(_ change: String) throws {
        let value = try fixture(change: change), regions = try value.regions()
        let region = try #require(regions["thumb_tip_l"])
        #expect(region.sourceTriangles == [.init(part: 0, triangle: 0)])
        #expect(region.vertices.count == 3)
        #expect(regions["thumb_tip_r"]?.sourceTriangles.count == 2)
    }

    @Test(arguments: ["missing-marker", "missing-distal", "misplaced-marker", "normal", "pinched-marker"])
    func missingMarkersAndEmptyPalmarSeedAreRejected(_ change: String) throws {
        let value = try fixture(change: change)
        #expect(throws: Planner.Failure.self) { try value.regions() }
    }

    @Test func mismatchedJointOrderAndParentIdentityAreRejected() throws {
        let value = try fixture()
        var names = value.names
        names.swapAt(1, 3)
        #expect(throws: Planner.Failure.self) {
            try Planner.calibratePadRegions(skin: value.skin, rest: value.rest, jointNames: names)
        }
        var rest = value.rest
        rest[2] = .init(parent: 0, translation: rest[2].translation, rotation: rest[2].rotation, scale: rest[2].scale)
        #expect(throws: Planner.Failure.self) {
            try Planner.calibratePadRegions(skin: value.skin, rest: rest, jointNames: value.names)
        }
    }

    @Test(arguments: ["part", "vertex", "face", "index", "corner-order", "duplicate-face",
                       "unused-vertex", "reference", "barycentric", "hand", "marker-material"])
    func malformedRegionIdentityIsRejectedBeforeIndexing(_ change: String) throws {
        let value = try fixture(), valid = try #require(value.regions()["thumb_tip_l"])
        var vertices = valid.vertices, triangles = valid.triangles, faces = valid.sourceTriangles
        var marker = valid.marker, reference = valid.referenceTriangle, barycentric = valid.barycentric
        var hand = valid.hand
        switch change {
        case "part": vertices[0] = .init(part: 999, vertex: 0)
        case "vertex": vertices[0] = .init(part: 0, vertex: 999)
        case "face": faces[0] = .init(part: 0, triangle: 999)
        case "index": triangles[0].x = 999
        case "corner-order": let x = triangles[0].x; triangles[0].x = triangles[0].y; triangles[0].y = x
        case "duplicate-face": faces[1] = faces[0]
        case "unused-vertex": vertices.append(.init(part: 0, vertex: 3))
        case "reference": reference = 999
        case "barycentric": barycentric.x = .nan
        case "hand": hand = .right
        case "marker-material": marker = .init(part: 0, vertex: 3)
        default: Issue.record("Unexpected malformed fixture")
        }
        let invalid = Planner.PadRegion(markerName: valid.markerName, hand: hand, marker: marker,
            vertices: vertices, triangles: triangles, sourceTriangles: faces,
            referenceTriangle: reference, barycentric: barycentric)
        #expect(throws: Planner.Failure.self) { try Planner.validatePadRegion(invalid, skin: value.skin) }
    }

    private func cap() throws -> PianoContactGeometry.KeyCap {
        try PianoContactGeometry.KeyCap(triangles: [
            .init([-0.5, 0, -0.5], [-0.5, 0, 0.5], [0.5, 0, -0.5]),
            .init([0.5, 0, -0.5], [-0.5, 0, 0.5], [0.5, 0, 0.5])
        ])
    }

    @Test func actualFloatSurfaceSelectsAnotherOriginalFaceThroughTheSoleCoreQuery() throws {
        let value = try fixture(), region = try #require(value.regions()["thumb_tip_l"])
        let contact = Planner.Contact(ids: ["note"], hand: .left, finger: 1, midi: 60, region: region)
        let surfaces = value.skin.parts.enumerated().map { index, part -> Skin.Surface in
            var positions = part.positions
            if index == 0 {
                positions[0] = [-0.25, 0.02, -0.25]
                positions[1] = [0.25, 0.02, -0.25]
                positions[2] = [-0.25, 0.02, 0.25]
            } else if index == 1 {
                positions[0] = [-0.25, 0.02, 0.25]
                positions[1] = [0.25, 0.02, -0.25]
                positions[2] = [0.25, 0.005, 0.25]
            }
            return .init(id: part.id, hand: part.hand, positions: positions, triangles: part.triangles)
        }
        let cap = try cap()
        let measured = try #require(Planner.measureContacts([contact], skin: value.skin, surfaces: surfaces,
            caps: Array(repeating: cap, count: 88)).first)
        let direct = try PianoHandContactSolver.measureContact(
            vertices: region.vertices.map { SIMD3<Double>(surfaces[$0.part].positions[$0.vertex]) },
            triangles: region.triangles, cap: cap)
        #expect(measured.regionTriangle == 1 && measured.part == 1 && measured.triangle == 0)
        #expect(measured.barycentric == [0, 0, 1])
        #expect(measured.position == direct.capContact.skinPoint && measured.normal == direct.normal)
        #expect(measured.distanceMeters == Double(Float(0.005)))
        #expect(measured.distanceMeters == direct.capContact.distanceMeters)
        #expect(measured.signedNormalGapMeters == direct.capContact.signedNormalGapMeters)
        #expect(measured.projectionInside && measured.normalDot < -0.99)
        #expect(region.referenceTriangle == 0) // The author anchor never became the physical witness.
    }

    @Test(arguments: ["surface-id", "surface-hand", "surface-face-order", "surface-count",
                       "surface-vertex-count", "surface-nonfinite", "caps", "finger", "hand", "midi"])
    func nativeSurfaceAndMusicalIdentityMismatchesAreRejected(_ change: String) throws {
        let value = try fixture(), region = try #require(value.regions()["thumb_tip_l"])
        var surfaces = value.skin.parts.map {
            Skin.Surface(id: $0.id, hand: $0.hand, positions: $0.positions, triangles: $0.triangles)
        }
        var id = surfaces[0].id, hand = surfaces[0].hand
        var positions = surfaces[0].positions, triangles = surfaces[0].triangles
        if change == "surface-id" { id = "other" }
        if change == "surface-hand" { hand = .right }
        if change == "surface-face-order" { triangles.swapAt(0, 1) }
        if change == "surface-vertex-count" { positions.removeLast() }
        if change == "surface-nonfinite" { positions[0].x = .nan }
        surfaces[0] = .init(id: id, hand: hand, positions: positions, triangles: triangles)
        if change == "surface-count" { surfaces.removeLast() }
        let contact = Planner.Contact(ids: ["note"], hand: change == "hand" ? .right : .left,
            finger: change == "finger" ? 2 : 1, midi: change == "midi" ? 200 : 60, region: region)
        let caps = Array(repeating: try cap(), count: change == "caps" ? 87 : 88)
        #expect(throws: Planner.Failure.self) {
            try Planner.measureContacts([contact], skin: value.skin, surfaces: surfaces, caps: caps)
        }
    }
}

@Suite struct RecitalContactLandingTests {
    private typealias Triangle = PianoContactGeometry.Triangle
    private typealias Input = RecitalContactPlanner.LandingInput

    private func rectangle(x: ClosedRange<Double>, z: ClosedRange<Double>, y: Double) -> [Triangle] {
        let a = SIMD3(x.lowerBound, y, z.lowerBound), b = SIMD3(x.lowerBound, y, z.upperBound)
        let c = SIMD3(x.upperBound, y, z.upperBound), d = SIMD3(x.upperBound, y, z.lowerBound)
        return [.init(a, b, c), .init(a, c, d)]
    }

    private func input(_ hand: RecitalSkinSurface.Hand, _ cap: Int, _ z: Double,
                       halfWidth: Double = 0.008, back: Double = 0.005, front: Double = 0.015) -> Input {
        let pad = SIMD3<Double>(0, 0, z)
        return .init(hand: hand, capIndex: cap, restPad: pad,
            footprint: [pad + [-halfWidth, 0, -back], pad + [halfWidth, 0, front]])
    }

    private func plan(_ inputs: [Input], _ triangles: [[Triangle]]) throws
        -> [PianoHandContactSolver.TangentialPreference] {
        let caps = try triangles.map { try PianoContactGeometry.KeyCap(triangles: $0) }
        let result = try RecitalContactPlanner.tangentialPreferences(inputs, caps: caps, triangles: triangles)
        #expect(result.count == inputs.count)
        for (value, input) in zip(result, inputs) {
            let cap = caps[input.capIndex]
            let reference = try #require(try cap.verticalContact(at: [value.locationXZ.x, 0, value.locationXZ.y]))
            #expect(reference.point.x == value.locationXZ.x)
            #expect(reference.point.z == value.locationXZ.y)
            #expect(value.scaleMeters == PianoHandContactSolver.contactDistanceScaleMeters)
        }
        return result
    }

    @Test func equalSpatialErrorsHaveEqualCostOnDifferentWidthCaps() throws {
        let faces = [
            rectangle(x: -0.005...0.005, z: 0...0.09, y: 0.012),
            rectangle(x: -0.01135...0.01135, z: 0...0.09, y: 0)
        ]
        let caps = try faces.map { try PianoContactGeometry.KeyCap(triangles: $0) }
        let preferences = try plan([input(.left, 0, 0.05, halfWidth: 0.003),
            input(.right, 1, 0.05, halfWidth: 0.003)], faces)
        #expect(preferences[0].locationXZ == preferences[1].locationXZ)
        let kinematics = try PianoHandKinematics(joints: [
            .init(parent: nil, translation: .zero, rotation: simd_quatd(angle: 0, axis: [1, 0, 0]),
                scale: .init(repeating: 1))
        ], rotations: [])
        var costs: [Double] = []
        for (cap, preference) in zip(caps, preferences) {
            let reference = try #require(try cap.verticalContact(at:
                [preference.locationXZ.x, 0, preference.locationXZ.y]))
            let point = reference.point + SIMD3<Double>(0, 0.001, 0.003)
            let vertices = [point + [-0.001, 0, -0.001], point + [0.001, 0, -0.001], point].map {
                PianoHandKinematics.MaterialPoint(influences: [.init(joint: 0, localPosition: SIMD4($0, 1), weight: 1)])
            }
            let result = try PianoHandContactSolver.solve(kinematics: kinematics, initial: [],
                contacts: [.init(vertices: vertices, barycentric: [0, 0, 1], cap: cap,
                    tangentialPreference: preference)], maximumIterations: 0)
            #expect(result.termination == .iterationLimit)
            #expect(abs(result.maximumContactDistanceMeters - 0.001) < 1e-12)
            costs.append(result.objective)
        }
        // ponytail: 同一1mm法向、3mm切向位移在黑白键帽上有相同代价；固定姿态仍未通过触键门。
        #expect(abs(costs[0] - costs[1]) < 1e-12)
        #expect(abs(costs[0] - 31.25) < 1e-10)
    }

    @Test func whiteContactsCoordinateRestOffsetsBeyondRaisedShortCaps() throws {
        let faces = [
            rectangle(x: -0.01135...0.01135, z: 0...0.15, y: 0),
            rectangle(x: 0.01215...0.03485, z: 0...0.15, y: 0),
            rectangle(x: -0.014 ... -0.004, z: 0...0.09, y: 0.012),
            rectangle(x: 0.0095...0.0195, z: 0...0.09, y: 0.012)
        ]
        let values = try plan([input(.left, 0, 0.08), input(.left, 1, 0.12)], faces)
        #expect(values[0].locationXZ.y >= 0.095)
        #expect(values[1].locationXZ.y <= 0.135)
        #expect(abs(values[1].locationXZ.y - values[0].locationXZ.y - 0.04) < 1e-12)
    }

    @Test func blackContactsUseTheirOwnFiniteCapsForMultipleFingers() throws {
        let faces = (0..<3).map { index in
            rectangle(x: (Double(index) * 0.02)...(Double(index) * 0.02 + 0.01), z: 0...0.09, y: 0.012)
        }
        let inputs = [0.04, 0.045, 0.06].enumerated().map {
            input(.right, $0.offset, $0.element, halfWidth: 0.003, back: 0.004, front: 0.01)
        }
        let values = try plan(inputs, faces)
        #expect(values.allSatisfy { $0.locationXZ.y >= 0.004 && $0.locationXZ.y <= 0.08 })
        #expect(abs(values[2].locationXZ.y - values[0].locationXZ.y - 0.02) < 1e-12)
    }

    @Test func mixedContactsKeepDifferentWhiteAndBlackLandingRanges() throws {
        let faces = [
            rectangle(x: -0.01135...0.01135, z: 0...0.15, y: 0),
            rectangle(x: -0.014 ... -0.004, z: 0...0.09, y: 0.012)
        ]
        let values = try plan([input(.left, 0, 0.12),
            input(.left, 1, 0.04, halfWidth: 0.003, back: 0.004, front: 0.01)], faces)
        #expect(values[0].locationXZ.y >= 0.095)
        #expect(values[1].locationXZ.y < 0.09)
        #expect(abs(values[0].locationXZ.y - values[1].locationXZ.y - 0.08) < 1e-12)
    }

    @Test func disjointHandIntervalsStaySoftAndOtherHandDoesNotMoveThem() throws {
        let faces = [rectangle(x: -0.01135...0.01135, z: 0...0.15, y: 0)]
        let alone = try plan([input(.left, 0, 0), input(.left, 0, 1)], faces)
        let together = try plan([input(.left, 0, 0), input(.left, 0, 1), input(.right, 0, -10)], faces)
        #expect(alone[0].locationXZ.y == 0.005)
        #expect(abs(alone[1].locationXZ.y - 0.135) < 1e-12)
        #expect(together[0].locationXZ == alone[0].locationXZ)
        #expect(together[1].locationXZ == alone[1].locationXZ)
        #expect(together[0].scaleMeters == alone[0].scaleMeters)
        #expect(together[1].scaleMeters == alone[1].scaleMeters)
    }

    @Test func concaveCapUsesOnlyAnActuallyCoveredFallback() throws {
        let faces = rectangle(x: 0...0.01, z: 0...0.01, y: 0)
            + rectangle(x: 0.01...0.02, z: 0...0.01, y: 0)
            + rectangle(x: 0...0.01, z: 0.01...0.02, y: 0)
        let pad = SIMD3<Double>(0, 0, 0)
        let values = try plan([.init(hand: .left, capIndex: 0, restPad: pad,
            footprint: [[-0.005, 0, -0.005]])], [faces])
        #expect(values[0].locationXZ != SIMD2<Double>(0.015, 0.015))
        #expect(values[0].locationXZ.x < 0.01 || values[0].locationXZ.y < 0.01)
    }

    @Test func dominantFootprintExcludesWeakRemoteInfluenceButCollisionRetainsIt() throws {
        typealias Point = PianoHandKinematics.MaterialPoint
        func material(_ position: SIMD3<Double>, _ weights: [(Int, Double)]) -> Point {
            .init(influences: weights.map { .init(joint: $0.0, localPosition: SIMD4(position, 1), weight: $0.1) })
        }
        let points = [
            material([-0.006, 0.01, 0.05], [(1, 1)]),
            material([0.006, 0.01, 0.06], [(2, 1)]),
            material([0.2, -0.001, 0.05], [(0, 0.999), (1, 0.001)]),
            material([0.01, 0.01, 0.06], [(0, 0.45), (1, 0.3), (1, 0.25)])
        ]
        let indices = try RecitalContactPlanner.footprintIndices(points, affectedJoints: [1, 2])
        #expect(indices == [0, 1, 3])
        let joints: [PianoHandKinematics.Joint] = (0..<3).map { index in
            .init(parent: index == 0 ? nil : 0, translation: .zero,
                rotation: simd_quatd(angle: 0, axis: [1, 0, 0]), scale: .init(repeating: 1))
        }
        let kinematics = try PianoHandKinematics(joints: joints, rotations: [])
        let positions = try kinematics.positions(values: [], points: points)
        let capFaces = rectangle(x: -0.01135...0.01135, z: 0...0.15, y: 0)
        let landing = try plan([.init(hand: .left, capIndex: 0, restPad: [0, 0.01, 0.05],
            footprint: indices.map { positions[$0] })], [capFaces])
        #expect(abs(landing[0].locationXZ.x + 0.002) < 1e-12)
        let a = SIMD3<Double>(-0.3, 0, 0), b = SIMD3<Double>(-0.3, 0, 0.1)
        let c = SIMD3<Double>(0.3, 0, 0.1), d = SIMD3<Double>(0.3, 0, 0)
        let e = a - SIMD3<Double>(0, 0.02, 0), f = b - SIMD3<Double>(0, 0.02, 0)
        let g = c - SIMD3<Double>(0, 0.02, 0), h = d - SIMD3<Double>(0, 0.02, 0)
        let body = try PianoContactGeometry.ClosedSurface(triangles: [
            .init(a, b, c), .init(a, c, d), .init(e, g, f), .init(e, h, g),
            .init(a, e, f), .init(a, f, b), .init(d, c, g), .init(d, g, h),
            .init(a, d, h), .init(a, h, e), .init(b, f, g), .init(b, g, c)
        ])
        let search = try PianoHandContactSolver.solve(kinematics: kinematics, initial: [], contacts: [],
            clearanceGeometry: .init(points: points,
                groups: [.init(pointIndices: Array(points.indices), surfaceIndex: 0)], surfaces: [body]),
            maximumIterations: 24)
        #expect(search.termination == .noEffectiveStep)
        let remotePoint = try body.signedDistance(to: positions[2])
        #expect(abs(remotePoint.signedDistanceMeters + 0.001) < 1e-12)
        #expect(search.maximumClearanceDeficitMeters > 0.001)
        #expect(points[2].influences[1].weight == 0.001)
    }

    @Test func emptyAndMalformedLandingInputsHaveExplicitContracts() throws {
        #expect(try RecitalContactPlanner.tangentialPreferences([], caps: [], triangles: []).isEmpty)
        let faces = rectangle(x: -0.01...0.01, z: 0...0.1, y: 0)
        let cap = try PianoContactGeometry.KeyCap(triangles: faces)
        for value in [
            Input(hand: .left, capIndex: 1, restPad: .zero, footprint: [.zero]),
            Input(hand: .left, capIndex: 0, restPad: .zero, footprint: []),
            Input(hand: .left, capIndex: 0, restPad: [.nan, 0, 0], footprint: [.zero]),
            Input(hand: .left, capIndex: 0, restPad: .zero, footprint: [[0, .infinity, 0]])
        ] {
            #expect(throws: RecitalContactPlanner.Failure.self) {
                try RecitalContactPlanner.tangentialPreferences([value], caps: [cap], triangles: [faces])
            }
        }
    }
}
