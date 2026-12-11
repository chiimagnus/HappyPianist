import Foundation
import Practice
import RealityKit
import simd
import Testing
@testable import HappyPianistAVP

struct RecitalNativeHandRigTests {
    @Test func sharedPartKeepsOriginalTrianglesAndBoundaryWeightsForBothHands() throws {
        let points: [SIMD3<Float>] = [[-2,0,0],[-1,0,0],[-1,1,0],[0,0,0],[1,0,0],[1,1,0],[2,0,0]]
        let triangles: [UInt32] = [0,1,2,1,3,2,3,4,5,4,6,5]
        let joints = [1,1,1,0,2,2,2].map { RecitalSkinSurface.Influence(joint: $0, weight: 1) }
        let left = try #require(try RecitalSkinSurface.extractHand(nativePart: .init(modelID: "body", partID: "skin"), hand: .left, region: [1],
            positions: points, triangles: triangles, influences: joints, width: 1, morphGroupID: nil, morphs: []))
        let right = try #require(try RecitalSkinSurface.extractHand(nativePart: .init(modelID: "body", partID: "skin"), hand: .right, region: [2],
            positions: points, triangles: triangles, influences: joints, width: 1, morphGroupID: nil, morphs: []))
        #expect(left.source?.part == .init(modelID: "body", partID: "skin"))
        #expect(right.source?.part == left.source?.part)
        #expect(left.source?.vertexCount == 7 && left.source?.triangleCount == 4)
        #expect(left.source?.triangleIndices == [0,1])
        #expect(right.source?.triangleIndices == [2,3])
        #expect(left.source?.vertexIndices == [0,1,2,3])
        #expect(left.influences.map(\.joint) == [1,1,1,0])
        #expect(right.source?.vertexIndices == [3,4,5,6])
    }

    @MainActor @Test func actualNativeRainAnatomicalChainPreservesRestAndMovesHand() async throws {
        let stage = try await RecitalStageResources.bundled()
        let url = try #require(stage.rigURL)
        let semantics = try JSONDecoder().decode(RecitalNativeHandRig.Semantics.self, from: Data(contentsOf: url))
        let performer = try await Entity(contentsOf: stage.performerURL)
        let piano = try await Entity(contentsOf: stage.pianoURL)
        let root = Entity()
        root.addChild(performer); root.addChild(piano)
        var queue = [performer]
        var models: [ModelEntity] = []
        while let entity = queue.popLast() {
            if let model = entity as? ModelEntity, model.jointNames.count == stage.configuration.performer.jointCount { models.append(model) }
            queue += entity.children
        }
        #expect(models.count == 1)
        let model = try #require(models.first)
        let rig = try RecitalNativeHandRig.capture(model: model, relativeTo: piano,
            semantics: semantics, modelSHA256: stage.configuration.performer.model.sha256)
        let pads = try rig.fingerPads()
        #expect(pads.count == 10)
        #expect(Set(pads.flatMap(\.sourceFaces)).count == pads.flatMap(\.sourceFaces).count)
        #expect(pads.map { $0.sourceFaces.count } == [91,72,67,70,77,91,72,67,70,77])
        #expect(try rig.fingerPads().map(\.sourceFaces) == pads.map(\.sourceFaces))
        try assertNativeMaterialIdentity(rig: rig, model: model, pads: pads)
        let keyboard = try await RecitalPianoContactSurface(piano: piano, geometry: stage.geometry)
        for side in RecitalSkinSurface.Hand.allCases {
            let parameters = try rig.researchParameters(for: side)
            #expect(parameters.count == 27)
            let kinematics = try rig.kinematics(parameters: parameters)
            let zero = Array(repeating: 0.0, count: parameters.count)
            for pad in pads where pad.hand == side {
                let key = try keyboard.posedKey(midi: side == .left ? 43 : 60, depth: 0)
                let contact = pad.contact(cap: key.cap)
                #expect(contact.triangles == pad.triangles)
                let predicted = try kinematics.positions(values: zero, points: contact.vertices)
                let observed = try rig.skin.deform(rig.rest)
                let actual = pad.vertices.map { SIMD3<Double>(observed[$0.part].positions[$0.index]) }
                let transformed = predicted.map { point -> SIMD3<Double> in
                    let p = rig.modelToContact * SIMD4(point, 1)
                    return [p.x, p.y, p.z]
                }
                #expect(zip(transformed, actual).map { simd_distance($0.0, $0.1) }.max()! < 0.00002)
                let sample = try pad.measure(surfaces: observed, cap: key.cap)
                #expect(pad.triangles.indices.contains(sample.triangleIndex))
            }
        }
        print("RAIN_NATIVE_PADS", pads.map { ($0.hand.rawValue, $0.finger, $0.sourceFaces.count) })
        let rest = try rig.skin.deform(rig.rest)
        let firstPad = try #require(pads.first)
        let firstVertex = try #require(firstPad.vertices.first)
        let cap = try keyboard.posedKey(midi: 60, depth: 0).cap
        for mismatch in ["hand", "part", "vertex", "missingSource"] {
            var surfaces = rest
            let surface = surfaces[firstVertex.part]
            let source = try #require(surface.source)
            var indices = source.vertexIndices
            if mismatch == "vertex" { indices[firstVertex.index] = (firstVertex.sourceIndex + 1) % source.vertexCount }
            let changed = RecitalSkinSurface.Part.Source(
                part: mismatch == "part" ? .init(modelID: source.part.modelID, partID: source.part.partID + "-other") : source.part,
                vertexCount: source.vertexCount, triangleCount: source.triangleCount,
                vertexIndices: indices, triangleIndices: source.triangleIndices)
            surfaces[firstVertex.part] = .init(id: surface.id, hand: mismatch == "hand" ? .right : surface.hand,
                positions: surface.positions, triangles: surface.triangles,
                source: mismatch == "missingSource" ? nil : changed)
            #expect(throws: RecitalNativeHandRig.Failure.invalidFingerPad(firstPad.hand, firstPad.finger)) {
                try firstPad.measure(surfaces: surfaces, cap: cap)
            }
        }
        var uncalibrated = rig.skin.parts
        uncalibrated[firstVertex.part].source = nil
        let uncalibratedRig = try RecitalNativeHandRig(semantics: semantics,
            skin: RecitalSkinSurface(joints: rig.skin.joints, parts: uncalibrated), rest: rig.rest)
        #expect(throws: RecitalNativeHandRig.Failure.invalidFingerPad(.left, 1)) { try uncalibratedRig.fingerPads() }
        try assertIndividualNativeFingers(rig: rig, model: model, piano: piano, pads: pads, rest: rest)
        try exportNativePadGeometry(rig: rig, pads: pads, surfaces: rest)
        #expect(Set(rest.map(\.hand)) == Set(RecitalSkinSurface.Hand.allCases))
        let material = try rig.materialPoints()
        let flat = material.flatMap { $0 }
        let chain = semantics.left
        let shoulder = chain.arm[0], elbow = chain.arm[1], wrist = chain.arm[2]
        let upper = try rig.position(joint: shoulder), fore = try rig.position(joint: elbow), hand = try rig.position(joint: wrist)
        let axis = simd_normalize(simd_cross(fore - upper, hand - fore))
        let parameters: [RecitalNativeHandRig.Parameter] = [
            .init(joint: shoulder, axis: try rig.localAxis(joint: shoulder, modelAxis: [0,0,1]), range: -0.6...0.6),
            .init(joint: elbow, axis: try rig.localAxis(joint: elbow, modelAxis: axis), range: -0.6...0.6)
        ]
        let k = try rig.kinematics(parameters: parameters)
        let zero = try k.evaluate(values: [0,0], points: flat)
        let replay = try rig.skin.deform(rig.nativePose(worlds: zero.worldMatrices))
        let original = rest.flatMap(\.positions)
        #expect(original.count > 1000)
        #expect(zip(original, replay.flatMap(\.positions)).map { simd_distance($0.0, $0.1) }.max()! < 0.00001)
        let e = try k.evaluate(values: [0.12,0.08], points: flat)
        let pose = try rig.nativePose(worlds: e.worldMatrices)
        model.jointTransforms = pose.jointTransforms.map { Transform(matrix: $0) }
        let actual = try rig.skin.deform(.init(model: model, relativeTo: piano))
        let predicted = e.pointPositions.map { p -> SIMD3<Float> in
            let q = rig.modelToContact * SIMD4(p,1)
            return SIMD3<Float>(Float(q.x),Float(q.y),Float(q.z))
        }
        let observed = actual.flatMap(\.positions)
        let error = zip(predicted, observed).map { simd_distance($0.0, $0.1) }.max()!
        #expect(error < 0.00002)
        let leftMovement = zip(rest, actual).filter { $0.0.hand == .left }
            .flatMap { zip($0.0.positions, $0.1.positions).map { simd_distance($0.0, $0.1) } }.max()!
        let rightMovement = zip(rest, actual).filter { $0.0.hand == .right }
            .flatMap { zip($0.0.positions, $0.1.positions).map { simd_distance($0.0, $0.1) } }.max()!
        #expect(leftMovement > 0.005)
        #expect(rightMovement < 0.00001)
        print("RAIN_NATIVE_SEMANTIC", rig.skin.parts.map { ($0.hand.rawValue, $0.positions.count, $0.triangles.count/3) },
              "errorM",error,"leftMovementM",leftMovement,"rightMovementM",rightMovement)
    }

    @MainActor private func assertNativeMaterialIdentity(rig: RecitalNativeHandRig, model: ModelEntity,
                                                        pads: [RecitalNativeHandRig.FingerPad]) throws {
        let contents = try #require(model.model).mesh.contents
        let allParts = try RecitalSkinSurface.capture(model: model)
        #expect(allParts.parts.isEmpty)
        #expect(allParts.geometry.count == contents.models.reduce(0) { $0 + $1.parts.count })
        for geometry in allParts.geometry {
            let originalModel = try #require(contents.models.first { $0.id == geometry.modelID })
            let original = try #require(originalModel.parts.first { $0.id == geometry.partID })
            if let originalSkin = original.jointInfluences {
                let skin = try #require(geometry.skin)
                let native = originalSkin.influences.elements
                #expect(skin.influencesPerVertex * geometry.positions.count == native.count)
                #expect(skin.influences.count == native.count)
                #expect(zip(skin.influences, native).allSatisfy { $0.joint == $1.jointIndex && $0.weight == $1.weight })
            } else { #expect(geometry.skin == nil) }
        }
        for part in rig.skin.parts {
            let source = try #require(part.source)
            let originalModel = try #require(contents.models.first { $0.id == source.part.modelID })
            let original = try #require(originalModel.parts.first { $0.id == source.part.partID })
            let positions = original.positions.elements
            let triangles = try #require(original.triangleIndices).elements
            let influences = try #require(original.jointInfluences).influences.elements
            #expect(source.vertexCount == positions.count && source.triangleCount == triangles.count / 3)
            #expect(part.influencesPerVertex == influences.count / positions.count)
            for (compact, native) in source.vertexIndices.enumerated() {
                #expect(part.positions[compact] == positions[native])
                for slot in 0..<part.influencesPerVertex {
                    let copied = part.influences[compact * part.influencesPerVertex + slot]
                    let actual = influences[native * part.influencesPerVertex + slot]
                    #expect(copied.joint == actual.jointIndex && copied.weight == actual.weight)
                }
            }
            for (compact, native) in source.triangleIndices.enumerated() {
                let mapped = (0..<3).map { source.vertexIndices[Int(part.triangles[compact * 3 + $0])] }
                #expect(mapped == (0..<3).map { Int(triangles[native * 3 + $0]) })
            }
        }
        #expect(rig.skin.parts.filter { $0.hand == .left }.map { $0.source?.part }
                == rig.skin.parts.filter { $0.hand == .right }.map { $0.source?.part })
        for pad in pads {
            #expect((1...5).contains(pad.finger))
            #expect(pad.sourceFaces.count == pad.triangles.count)
            for (face, triangle) in zip(pad.sourceFaces, pad.triangles) {
                let originalModel = try #require(contents.models.first { $0.id == face.part.modelID })
                let original = try #require(originalModel.parts.first { $0.id == face.part.partID })
                let indices = try #require(original.triangleIndices).elements
                let corners = [triangle.x, triangle.y, triangle.z].map { pad.vertices[$0] }
                #expect(corners.allSatisfy { $0.sourcePart == face.part })
                #expect(corners.map(\.sourceIndex) == (0..<3).map { Int(indices[face.triangle * 3 + $0]) })
                for vertex in corners {
                    let part = rig.skin.parts[vertex.part]
                    #expect(part.hand == pad.hand && part.id == vertex.partID)
                    #expect(part.source?.vertexIndices[vertex.index] == vertex.sourceIndex)
                }
            }
        }
    }

    @MainActor private func assertIndividualNativeFingers(rig: RecitalNativeHandRig, model: ModelEntity, piano: Entity,
        pads: [RecitalNativeHandRig.FingerPad], rest: [RecitalSkinSurface.Surface]) throws {
        let nativeRest = model.jointTransforms
        defer { model.jointTransforms = nativeRest }
        var maximumError: Float = 0
        var minimumMovement: Float = .infinity
        for pad in pads {
            let parameters = try rig.researchParameters(for: pad.hand)
            let distal = try #require(rig.semantics.chain(pad.hand).digits[pad.finger - 1].last)
            let parameter = try #require(parameters.firstIndex { $0.joint == distal })
            var values = Array(repeating: 0.0, count: parameters.count)
            values[parameter] = 0.08
            let evaluated = try rig.kinematics(parameters: parameters).evaluate(values: values, points: pad.material)
            let pose = try rig.nativePose(worlds: evaluated.worldMatrices)
            model.jointTransforms = pose.jointTransforms.map { Transform(matrix: $0) }
            let native = try rig.skin.deform(.init(model: model, relativeTo: piano))
            for (index, vertex) in pad.vertices.enumerated() {
                let transformed = rig.modelToContact * SIMD4(evaluated.pointPositions[index], 1)
                let expected = SIMD3<Float>(Float(transformed.x), Float(transformed.y), Float(transformed.z))
                maximumError = max(maximumError, simd_distance(expected, native[vertex.part].positions[vertex.index]))
            }
            let moved = pad.vertices.map { simd_distance(rest[$0.part].positions[$0.index], native[$0.part].positions[$0.index]) }.max()!
            minimumMovement = min(minimumMovement, moved)
            let other = zip(rest, native).filter { $0.0.hand != pad.hand }
                .flatMap { zip($0.0.positions, $0.1.positions).map { simd_distance($0.0, $0.1) } }.max()!
            #expect(other < 0.00002)
            #expect(try rig.fingerPads().map(\.sourceFaces) == pads.map(\.sourceFaces))
        }
        #expect(maximumError < 0.00002)
        #expect(minimumMovement > 0.0001)
        print("RAIN_NATIVE_TEN_DIGITS", "errorM", maximumError, "minimumMovementM", minimumMovement)
    }

    private func exportNativePadGeometry(rig: RecitalNativeHandRig, pads: [RecitalNativeHandRig.FingerPad],
                                         surfaces: [RecitalSkinSurface.Surface]) throws {
        guard let path = ProcessInfo.processInfo.environment["HAPPYPIANIST_NATIVE_PAD_OUTPUT"] else { return }
        let rows: [[String: Any]] = surfaces.map { surface in
            ["id": surface.id, "hand": surface.hand.rawValue,
             "positions": surface.positions.map { [Double($0.x), Double($0.y), Double($0.z)] },
             "triangles": surface.triangles.map(Int.init),
             "sourceModelID": surface.source!.part.modelID, "sourcePartID": surface.source!.part.partID,
             "sourceVertexIndices": surface.source!.vertexIndices, "sourceTriangleIndices": surface.source!.triangleIndices]
        }
        let regions: [[String: Any]] = pads.map { pad in
            ["hand": pad.hand.rawValue, "finger": pad.finger,
             "faces": pad.sourceFaces.map { ["modelID": $0.part.modelID, "partID": $0.part.partID, "triangle": $0.triangle] },
             "vertices": pad.vertices.map { ["part": $0.part, "index": $0.index, "sourceIndex": $0.sourceIndex] },
             "triangles": pad.triangles.map { [$0.x, $0.y, $0.z] }]
        }
        var joints: [[String: Any]] = []
        for hand in RecitalSkinSurface.Hand.allCases {
            let chain = rig.semantics.chain(hand)
            for (finger, names) in ([chain.arm] + chain.digits).enumerated() {
                for name in names {
                    let modelPoint = try rig.position(joint: name)
                    let p = rig.modelToContact * SIMD4(modelPoint, 1)
                    joints.append(["hand": hand.rawValue, "finger": finger, "name": name, "position": [p.x,p.y,p.z]])
                }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: ["surfaces":rows,"pads":regions,"joints":joints], options:[.sortedKeys])
        try data.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        print("RAIN_NATIVE_PAD_GEOMETRY", path, "bytes", data.count)
    }

    @Test func alteredSideDigitOrMissingCalibrationIsRejectedByTheStageHash() async throws {
        let stageURL = try #require(RecitalStageResources.bundledConfigurationURL)
        let stage = try await RecitalStageResources.bundled()
        let root = FileManager.default.temporaryDirectory.appending(path: "native-rig-identity-" + UUID().uuidString)
        try FileManager.default.copyItem(at: stageURL.deletingLastPathComponent(), to: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let configuration = root.appending(path: stageURL.lastPathComponent)
        let rigReference = try #require(stage.configuration.performer.rig)
        let rigURL = try rigReference.resolvedURL(relativeTo: root)
        let original = try Data(contentsOf: rigURL)
        for mismatch in ["side", "digit"] {
            var json = try #require(try JSONSerialization.jsonObject(with: original) as? [String: Any])
            if mismatch == "side" {
                let left = json["left"]
                json["left"] = json["right"]
                json["right"] = left
            } else {
                var left = try #require(json["left"] as? [String: Any])
                var digits = try #require(left["digits"] as? [[String]])
                digits.swapAt(0, 1)
                left["digits"] = digits
                json["left"] = left
            }
            try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: rigURL)
            #expect(throws: RecitalArchiveError.hashMismatch(rigURL.lastPathComponent)) {
                try RecitalStageResources.resolve(configurationURL: configuration, allowResearch: true)
            }
        }
        try original.write(to: rigURL)
        let calibration = try #require(stage.configuration.performer.calibration)
        try FileManager.default.removeItem(at: calibration.resolvedURL(relativeTo: root))
        #expect(throws: (any Error).self) {
            try RecitalStageResources.resolve(configurationURL: configuration, allowResearch: true)
        }
    }
}
