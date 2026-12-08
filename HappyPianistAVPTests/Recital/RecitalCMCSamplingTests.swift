import Foundation
import Practice
import simd
import Testing
@testable import HappyPianistAVP

/// Unit-only poses with the existing author-field test's nonzero CMC coordinate.
/// This fixture is not a musical trajectory or a replacement for the archived v4 captures.
@Suite(.serialized)
struct RecitalCMCSamplingTests {
    private typealias Document = RecitalCompleteMotionDocument
    private typealias Field = PianoCMCCorrectiveField
    private let motionVersion = 5
    private let interpolation = "linear-position-and-non-cmc-morph/slerp-local-rotation/pose-driven-cmc"

    private func quaternion(_ vector: SIMD3<Double>) -> simd_quatd {
        let length = simd_length(vector)
        return length == 0 ? .init(real: 1, imag: .zero)
            : .init(angle: length, axis: vector / length)
    }

    private func fixture(leftStart: SIMD3<Double> = .zero,
                         leftEnd: SIMD3<Double> = [0, 0, 0.2],
                         reverseRows: Bool = false, negateEnd: Bool = false) throws -> [String: Any] {
        let names = RecitalPerformerSkinBinding.CMCCorrectives.sourceNames
        let identity = simd_quatd(real: 1, imag: .zero)
        let author = simd_quatd(angle: 0.57, axis: simd_normalize(SIMD3<Double>(1, -2, 3)))
        func array(_ value: SIMD4<Double>) -> [Double] { [value.x, value.y, value.z, value.w] }
        func transform(_ rotation: simd_quatd, x: Double = 0) -> [String: Any] {
            ["position": [x, 0, 0], "rotation": array(rotation.vector), "scale": [1, 1, 1]]
        }
        func source(_ node: Int, _ primitive: Int) -> [String: Int] {
            ["nodeIndex": node, "meshIndex": node, "primitiveIndex": primitive]
        }
        var morphRows: [[String: Any]] = [["mesh": "face", "source": source(3, 0), "names": ["expression", "signed"]]]
        var orders: [[Int]] = []
        for index in 0..<4 {
            let order = index.isMultiple(of: 2) ? Array((0..<27).reversed()) : Array(1..<27) + [0]
            orders.append(order)
            morphRows.append(["mesh": "display-\(index)", "source": source(index < 2 ? 1 : 2, index % 2),
                              "names": order.map { names[$0] }])
        }
        let jointNames = ["root", "thumb_1_l", "thumb_1_r"]
        let joints: [[String: Any]] = jointNames.enumerated().map { index, name in
            ["name": name, "parent": index == 0 ? NSNull() : "root",
             "rest": transform(index == 0 ? identity : author)]
        }
        let leftMirror = SIMD3<Double>(1, -1, -1)
        var frames: [[String: Any]] = []
        for index in 0...1 {
            let canonical: [SIMD3<Double>] = [index == 0 ? leftStart : leftEnd,
                                            index == 0 ? .zero : [0, 0, -0.2]]
            let rotations = canonical.enumerated().map { side, value in
                author * quaternion(side == 0 ? value * leftMirror : value)
            }
            let current = rotations.map { value in
                index == 1 && negateEnd ? simd_quatd(vector: -value.vector) : value
            }
            let weights = try current.enumerated().map { side, q in
                try Field.evaluate(driver: .init(joint: side + 1, restLocalRotation: author,
                    side: side == 0 ? .left : .right), currentLocalRotation: q).weights
            }
            var morphs: [[Double]] = [index == 0 ? [-0.25, 0.5] : [-1.75, 2.25]]
            morphs += orders.enumerated().map { part, order in order.map { weights[part < 2 ? 0 : 1][$0] } }
            let poseJoints = [transform(identity, x: Double(index) * 0.01)] + current.map { transform($0) }
            frames.append(["time": Double(index), "joints": poseJoints,
                "morphs": reverseRows ? Array(morphs.reversed()) : morphs,
                "contacts": Array(repeating: Array(repeating: NSNull(), count: 5), count: 2)])
        }
        let hands: [[String: Any]] = ["left", "right"].enumerated().map { side, hand in
            ["side": hand, "digits": (1...5).map { finger -> [String: Any] in
                ["number": finger, "normalLocal": [0, 1, 0],
                 "surface": ["mesh": "display-\(side * 2)", "source": source(side + 1, 0), "index": 0]]
            }]
        }
        let digest = String(repeating: "1", count: 64)
        let hashes = Dictionary(uniqueKeysWithValues: ["performer", "rig", "piano", "performance", "geometry",
            "performanceDocument", "geometryDocument"].map { ($0, digest) })
        return ["version": motionVersion, "motionContract": ["kind": "complete-local-trs/v1",
                "maximumPlaybackRate": 1.25, "interpolation": interpolation],
            "hashes": hashes, "sourceHashes": ["unit": digest],
            "binding": ["joints": joints, "morphs": reverseRows ? Array(morphRows.reversed()) : morphRows],
            "frames": frames, "hands": hands,
            "review": ["violations": ["unit-only; not a performance"], "remainingRequirements": ["music and geometry"],
                       "checkedIntervals": 1, "actualFrameSamples": 2]]
    }

    private func document(_ object: [String: Any]) throws -> Document {
        try JSONDecoder().decode(Document.self, from: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    }

    private func assets(_ document: Document, swapHandIDs: Bool = false) throws -> RecitalSpatialAssets {
        let digest = String(repeating: "1", count: 64)
        let meshes: [[String: Any]] = document.binding.morphs.enumerated().map { index, row in
            let nativeID: String
            if row.source.nodeIndex == 3 { nativeID = "Performer_Face" }
            else {
                let left = (row.source.nodeIndex == 1) != swapHandIDs
                nativeID = "Performer_Hand_\(left ? "l" : "r")_P\(row.source.primitiveIndex)"
            }
            return ["name": row.mesh, "nativeID": nativeID,
                "source": ["nodeIndex": row.source.nodeIndex, "meshIndex": row.source.meshIndex,
                           "primitiveIndex": row.source.primitiveIndex],
                "vertices": 3, "triangles": 1,
                "morphChannels": row.names.map { ["name": $0, "nativeName": "native_\($0)"] }]
        }
        let joints: [[String: Any]] = document.binding.joints.map {
            ["name": $0.name, "parent": $0.parent.map { $0 as Any } ?? NSNull(),
             "translation": $0.rest.position, "rotation": $0.rest.rotation, "scale": $0.rest.scale]
        }
        let file: [String: Any] = ["file": "unit-only", "sha256": digest]
        let value: [String: Any] = ["version": 2, "units": "metres", "upAxis": "Y", "pianistDirection": "+Z",
            "performer": file, "piano": file, "geometry": file, "performerSourceSha256": digest,
            "rigSourceSha256": digest, "pianoSourceSha256": digest, "meshes": meshes, "joints": joints]
        return try JSONDecoder().decode(RecitalSpatialAssets.self,
            from: JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]))
    }

    @Test func sourceCMCIsDerivedAfterRotationInterpolation() throws {
        // Both signs fit the existing Planner thumb-z range; this is still a unit pose fixture.
        for z in [0.2, -0.2] {
        let document = try document(fixture(leftEnd: [0, 0, z]))
        let track = try RecitalPerformerTrack(document: document)
        try document.validateBinding(assets(document))
        var allFloatFieldsMatch = true, maximumDoubleDifference = 0.0
        for time in [0.25, 0.5, 0.75] {
            let pose = try #require(try track.pose(at: time))
            try document.binding.validate(pose)
            #expect(pose.joints[0].position == [0.01 * time, 0, 0])
            #expect(pose.morphs[0] == [(1-time) * -0.25 + time * -1.75, (1-time) * 0.5 + time * 2.25])
            for row in 1...4 {
                let side = row <= 2 ? 0 : 1, joint = side + 1
                let weights = try Field.evaluate(driver: .init(joint: joint,
                    restLocalRotation: .init(vector: SIMD4(document.binding.joints[joint].rest.rotation)),
                    side: side == 0 ? .left : .right),
                    currentLocalRotation: .init(vector: SIMD4(pose.joints[joint].rotation))).weights
                for (index, name) in document.binding.morphs[row].names.enumerated() {
                    let channel = try #require(RecitalPerformerSkinBinding.CMCCorrectives.sourceNames.firstIndex(of: name))
                    allFloatFieldsMatch = allFloatFieldsMatch && Float(pose.morphs[row][index]).bitPattern == Float(weights[channel]).bitPattern
                    maximumDoubleDifference = max(maximumDoubleDifference, abs(pose.morphs[row][index] - weights[channel]))
                }
            }
        }
        #expect(allFloatFieldsMatch)
        let middle = try #require(try track.pose(at: 0.5))
        let channels = document.binding.morphs[1].names.indices.filter { document.binding.morphs[1].names[$0].hasSuffix("2") }
        let actualMarginal = channels.reduce(0.0) { $0 + middle.morphs[1][$1] }
        let linearMarginal = channels.reduce(0.0) {
            $0 + 0.5 * (document.frames[0].pose.morphs[1][$1] + document.frames[1].pose.morphs[1][$1])
        }
        // Independent second Bernstein moment, after summing the x/y tensor factors.
        let u = (z * 0.5 + 0.8) / 1.6
        let expectedMarginal = u * u - 0.25
        #expect(abs(actualMarginal - expectedMarginal) < 1e-12)
        #expect(abs(linearMarginal - expectedMarginal - 0.00390625) < 1e-12)
        print("R1_CMC_SAMPLING version=\(motionVersion) z=\(z) allFloatFieldsMatch=\(allFloatFieldsMatch) maximumDoubleDifference=\(maximumDoubleDifference) actualMarginal=\(actualMarginal) linearMarginal=\(linearMarginal)")
        }
    }

    @Test func largerCoreFieldCaseDoesNotClaimThePlannerParameterDomain() throws {
        let document = try document(fixture(leftEnd: [0.12, -0.37, 0.55]))
        let track = try RecitalPerformerTrack(document: document)
        let middle = try #require(try track.pose(at: 0.5))
        let channels = document.binding.morphs[1].names.indices.filter { document.binding.morphs[1].names[$0].hasSuffix("2") }
        let actual = channels.reduce(0.0) { $0 + middle.morphs[1][$1] }
        let linear = channels.reduce(0.0) { $0 + 0.5 * (document.frames[0].pose.morphs[1][$1] + document.frames[1].pose.morphs[1][$1]) }
        let expected = 0.671875 * 0.671875 - 0.25
        #expect(abs(actual - expected) < 1e-12)
        #expect(abs(linear - expected - 0.029541015625) < 1e-12)
    }

    @Test func rowsAndQuaternionSignsPreserveTheSameCMCField() throws {
        let ordinary = try RecitalPerformerTrack(document: document(fixture()))
        let permuted = try RecitalPerformerTrack(document: document(fixture(reverseRows: true, negateEnd: true)))
        let a = try #require(try ordinary.pose(at: 0.37)), b = try #require(try permuted.pose(at: 0.37))
        #expect(a.morphs.map { $0.map(Float.init) } == b.morphs.reversed().map { $0.map(Float.init) })
        for (x, y) in zip(a.joints, b.joints) {
            #expect(abs(abs(simd_dot(simd_quatd(vector: SIMD4(x.rotation)), simd_quatd(vector: SIMD4(y.rotation)))) - 1) < 1e-12)
        }
    }

    @Test func endpointsRemainExactAndLegacyContractIsRejected() throws {
        let document = try document(fixture())
        let track = try RecitalPerformerTrack(document: document)
        for (time, index) in [(-1.0, 0), (0, 0), (1, 1), (2, 1)] {
            let actual = try #require(try track.pose(at: time)), expected = document.frames[index].pose
            #expect(actual.time.bitPattern == expected.time.bitPattern)
            #expect(actual.morphs.map { $0.map(\.bitPattern) } == expected.morphs.map { $0.map(\.bitPattern) })
            #expect(actual.joints.map { $0.rotation.map(\.bitPattern) } == expected.joints.map { $0.rotation.map(\.bitPattern) })
            #expect(actual.joints.map { $0.position.map(\.bitPattern) } == expected.joints.map { $0.position.map(\.bitPattern) })
            #expect(actual.joints.map { $0.scale.map(\.bitPattern) } == expected.joints.map { $0.scale.map(\.bitPattern) })
        }
        for time in [Double.nan, .infinity, -.infinity] { #expect(try track.pose(at: time) == nil) }
        var old = try fixture()
        old["version"] = 4
        old["motionContract"] = ["kind": "complete-local-trs/v1", "maximumPlaybackRate": 1.25,
                                "interpolation": "linear-position-and-morph/slerp-local-rotation"]
        #expect(throws: RecitalCompleteMotionError.shape) { try RecitalPerformerTrack(document: self.document(old)) }
    }

    @Test func validEndpointsCanHaveAnOutOfDomainSLERPMidpoint() throws {
        let document = try document(fixture(leftStart: [0.79, 0.79, 0.79], leftEnd: [0.79, -0.79, -0.79]))
        let track = try RecitalPerformerTrack(document: document)
        _ = try #require(try track.pose(at: 0)); _ = try #require(try track.pose(at: 1))
        do {
            _ = try track.pose(at: 0.5)
            Issue.record("The SLERP midpoint must report the actual CMC domain error")
        } catch Field.Failure.outOfDomain(let value) {
            #expect(value.x > Field.halfExtent)
        }
    }

    @Test(arguments: ["wrongWeight", "missingDriver", "missingChannel", "unknownCMCRow", "sharedInstance", "splitInstance"])
    func invalidCMCBindingOrEndpointIsRejected(_ mutation: String) throws {
        _ = try RecitalPerformerTrack(document: document(fixture()))
        var value = try fixture()
        var binding = value["binding"] as! [String: Any]
        var rows = binding["morphs"] as! [[String: Any]]
        var frames = value["frames"] as! [[String: Any]]
        var hands = value["hands"] as! [[String: Any]]
        switch mutation {
        case "wrongWeight":
            var morphs = frames[0]["morphs"] as! [[Double]]; morphs[1][0] += 0.01; frames[0]["morphs"] = morphs
        case "missingDriver":
            var joints = binding["joints"] as! [[String: Any]]; joints[1]["name"] = "absent"; binding["joints"] = joints
        case "missingChannel":
            var names = rows[1]["names"] as! [String]; names.removeLast(); rows[1]["names"] = names
            for index in frames.indices {
                var morphs = frames[index]["morphs"] as! [[Double]]; morphs[1].removeLast(); frames[index]["morphs"] = morphs
            }
        case "unknownCMCRow":
            rows[1]["source"] = ["nodeIndex": 9, "meshIndex": 9, "primitiveIndex": 0]
        case "sharedInstance":
            hands[1]["digits"] = hands[0]["digits"]
        default:
            var digits = hands[0]["digits"] as! [[String: Any]]
            var surface = digits[0]["surface"] as! [String: Any]
            surface["source"] = ["nodeIndex": 9, "meshIndex": 9, "primitiveIndex": 0]
            digits[0]["surface"] = surface; hands[0]["digits"] = digits
        }
        binding["morphs"] = rows; value["binding"] = binding; value["frames"] = frames; value["hands"] = hands
        #expect(throws: (any Error).self) { try RecitalPerformerTrack(document: self.document(value)) }
    }

    @Test func sourceHandLabelsMustMatchTheActualNativePrimitiveIdentity() throws {
        let document = try document(fixture(reverseRows: true))
        _ = try RecitalPerformerTrack(document: document)
        try document.validateBinding(assets(document))
        #expect(throws: RecitalCompleteMotionError.binding) { try document.validateBinding(assets(document, swapHandIDs: true)) }
    }

    @Test func cancelledSamplingThrowsAndAFreshSampleStillWorks() async throws {
        let track = try RecitalPerformerTrack(document: document(fixture()))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try track.pose(at: 0.5)
        }
        do {
            _ = try await cancelled.value
            Issue.record("Cancelled sampled motion unexpectedly returned a pose")
        } catch is CancellationError {}
        _ = try #require(try await Task { try track.pose(at: 0.5) }.value)
    }
}
