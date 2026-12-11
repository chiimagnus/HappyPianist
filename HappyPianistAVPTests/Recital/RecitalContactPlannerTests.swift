import Combine
import Foundation
import Practice
import RealityKit
import SwiftUI
import Testing
import UIKit
import simd
@testable import HappyPianistAVP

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
