import CryptoKit
import Foundation
import simd
import Testing
@testable import HappyPianistAVP

// Frozen v4 captures remain historical binding/publication evidence. Current shape/event
// checks use explicit unit-only v5 poses and never claim a recital or a geometry certificate.
@Suite(.serialized)
struct RecitalCompleteMotionTests {
    @Test(arguments: ["window", "dynamic"])
    func historicalLinearCMCContractCannotBeReadAsV5Motion(_ variant: String) throws {
        let fixture = try completeMotionFixture(variant)
        #expect(fixture.document.version == 4)
        #expect(fixture.document.motionContract.interpolation == "linear-position-and-morph/slerp-local-rotation")
        #expect(fixture.expected.count == (variant == "dynamic" ? 19 : 13))
        #expect(fixture.document.binding.joints.count == 61 && fixture.document.binding.morphs.count == 8)
        try fixture.document.validateAssets(fixture.assets, performanceHash: fixture.performanceHash,
                                            keyboardHash: fixture.document.hashes.geometryDocument)
        for pose in fixture.expected { try fixture.document.binding.validate(pose) }
        #expect(throws: RecitalCompleteMotionError.unreviewed) { try fixture.document.validateQuality() }
        #expect(throws: RecitalCompleteMotionError.shape) { try RecitalPerformerTrack(document: fixture.document) }
        print("R1_HISTORICAL_MOTION variant=\(variant) poses=\(fixture.expected.count) originalV4Retained=true acceptedAsV5=false")
    }

    @Test func partialCoverageCannotEnterProductionEvenWithClearedQualityFlags() throws {
        let fixture = try completeMotionShapeFixture()
        #expect(throws: RecitalCompleteMotionError.unreviewed) { try fixture.document.validateQuality() }
        #expect(throws: RecitalCompleteMotionError.coverage) {
            _ = try RecitalCompleteMotion(data: fixture.data, assets: fixture.assets, performance: fixture.performance,
                performanceHash: fixture.performanceHash, keyboardHash: fixture.document.hashes.geometryDocument)
        }
        let cleanFlags = try mutateCompleteJSON(fixture.data, replacements: [
            (["review", "violations"], []), (["review", "remainingRequirements"], [])
        ])
        #expect(throws: RecitalCompleteMotionError.coverage) {
            _ = try RecitalCompleteMotion(data: cleanFlags, assets: fixture.assets, performance: fixture.performance,
                performanceHash: fixture.performanceHash, keyboardHash: fixture.document.hashes.geometryDocument)
        }
    }

    @Test(arguments: ["version", "rate", "interpolation", "hash", "sourceHashes", "jointName", "missingParent", "cycle",
                     "zeroRotation", "booleanRotation", "floatOverflow", "scale", "changedScale", "childOffset",
                     "duplicateMorphSource", "duplicateChannel", "missingMorphRow", "shortMorphRow", "morphOverflow",
                     "negativeTime", "unorderedTime", "hands", "digit", "normal", "negativeSurface",
                     "contactIDs", "contactMIDI", "contactSurface", "intervalCount", "sampleCount"])
    func malformedCompleteMotionIsRefusedBeforeNativeMutation(_ mutation: String) throws {
        let fixture = try completeMotionShapeFixture()
        let document = fixture.document
        _ = try RecitalPerformerTrack(document: document)
        let change: ([String], Any)
        switch mutation {
        case "version": change = (["version"], 3)
        case "rate": change = (["motionContract", "maximumPlaybackRate"], 2)
        case "interpolation": change = (["motionContract", "interpolation"], "linear-euler")
        case "hash": change = (["hashes", "performer"], "UNKNOWN")
        case "sourceHashes": change = (["sourceHashes"], [:])
        case "jointName": change = (["binding", "joints", "1", "name"], document.binding.joints[0].name)
        case "missingParent": change = (["binding", "joints", "1", "parent"], "absent")
        case "cycle": change = (["binding", "joints", "1", "parent"], document.binding.joints[1].name)
        case "zeroRotation": change = (["frames", "0", "joints", "0", "rotation"], [0, 0, 0, 0])
        case "booleanRotation": change = (["frames", "0", "joints", "0", "rotation", "0"], true)
        case "floatOverflow": change = (["frames", "0", "joints", "0", "position", "0"], 1e99)
        case "scale": change = (["binding", "joints", "0", "rest", "scale", "0"], 0)
        case "changedScale": change = (["frames", "0", "joints", "0", "scale", "0"], 1.1)
        case "childOffset": change = (["frames", "0", "joints", "1", "position", "0"], 0.3)
        case "duplicateMorphSource":
            let source = document.binding.morphs[0].source
            change = (["binding", "morphs", "1", "source"], ["nodeIndex": source.nodeIndex, "meshIndex": source.meshIndex, "primitiveIndex": source.primitiveIndex])
        case "duplicateChannel": change = (["binding", "morphs", "0", "names", "1"], document.binding.morphs[0].names[0])
        case "missingMorphRow": change = (["frames", "0", "morphs"], [])
        case "shortMorphRow": change = (["frames", "0", "morphs", "0"], [0])
        case "morphOverflow": change = (["frames", "0", "morphs", "0", "0"], -1e99)
        case "negativeTime": change = (["frames", "0", "time"], -1)
        case "unorderedTime": change = (["frames", "1", "time"], document.frames[0].pose.time)
        case "hands": change = (["hands", "0", "side"], "right")
        case "digit": change = (["hands", "0", "digits", "0", "number"], 2)
        case "normal": change = (["hands", "0", "digits", "0", "normalLocal"], [0, 0, 0])
        case "negativeSurface": change = (["hands", "0", "digits", "0", "surface", "source", "primitiveIndex"], -1)
        case "contactIDs":
            let id = try #require(document.frames[0].contacts[0][4]?.ids.first)
            change = (["frames", "0", "contacts", "0", "4", "ids"], [id, id])
        case "contactMIDI": change = (["frames", "0", "contacts", "0", "4", "midi"], 200)
        case "contactSurface": change = (["frames", "0", "contacts", "0", "4", "surfaceIndex"], -1)
        case "intervalCount": change = (["review", "checkedIntervals"], 0)
        default: change = (["review", "actualFrameSamples"], 0)
        }
        let data = try mutateCompleteJSON(fixture.data, replacements: [change])
        if mutation == "booleanRotation" {
            #expect(throws: DecodingError.self) {
                _ = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data)
            }
        } else {
            let expected: RecitalCompleteMotionError = [
                "jointName", "missingParent", "cycle", "zeroRotation", "floatOverflow",
                "scale", "changedScale", "childOffset"
            ].contains(mutation) ? .binding : .shape
            #expect(throws: expected) {
                let candidate = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data)
                _ = try RecitalPerformerTrack(document: candidate)
            }
        }
    }

    @Test func nearbyFrameCannotOmitTheCanonicalAttackContact() throws {
        let fixture = try completeMotionShapeFixture()
        let notes = Dictionary(uniqueKeysWithValues: fixture.performance.notes.filter { $0.hand == "left" }.map { ($0.id, $0) })
        for isAttack in [true, false] {
            let index = try #require(fixture.document.frames.indices.first { index in
                let frame = fixture.document.frames[index]
                let ids = frame.contacts[0].flatMap { $0?.ids ?? [] }
                return !ids.isEmpty && ids.allSatisfy { id in
                    guard let note = notes[id] else { return false }
                    return (isAttack ? note.attackStart : note.releaseEnd) == frame.pose.time
                }
            })
            let frame = fixture.document.frames[index]
            let time = frame.pose.time
            try fixture.document.validateContacts(frame, side: 0, musicTime: time, notes: notes)
            let changed = try mutateCompleteJSON(fixture.data, replacements: [
                (["frames", String(index), "time"], time + (isAttack ? -5e-9 : 5e-9)),
                (["frames", String(index), "contacts", "0"], Array(repeating: NSNull(), count: 5))
            ])
            let candidate = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: changed)
            _ = try RecitalPerformerTrack(document: candidate)
            let shifted = candidate.frames[index]
            try candidate.validateContacts(shifted, side: 0, musicTime: shifted.pose.time, notes: notes)
            #expect(throws: RecitalCompleteMotionError.contact) {
                try candidate.validateContacts(shifted, side: 0, musicTime: time, notes: notes)
            }
            print("R1_COMPLETE_EVENT_REFUSAL boundary=\(isAttack ? "attackStart" : "releaseEnd") frame=\(index) time=\(time)")
        }
    }

    @Test(arguments: ["performer", "rig", "piano", "performanceDocument", "geometryDocument"])
    func completeMotionRejectsAChangedActualInput(_ field: String) throws {
        let fixture = try completeMotionShapeFixture()
        try fixture.document.validateAssets(fixture.assets, performanceHash: fixture.performanceHash,
                                            keyboardHash: fixture.document.hashes.geometryDocument)
        let data = try mutateCompleteJSON(fixture.data, replacements: [(["hashes", field], String(repeating: "f", count: 64))])
        let candidate = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data)
        _ = try RecitalPerformerTrack(document: candidate)
        #expect(throws: RecitalCompleteMotionError.identity) {
            try candidate.validateAssets(fixture.assets, performanceHash: fixture.performanceHash,
                                         keyboardHash: fixture.document.hashes.geometryDocument)
        }
    }

    @Test(arguments: ["morphSource", "morphName", "surfaceSource", "surfaceIndex", "frameSurfaceIndex"])
    func completeMotionRejectsAChangedPrimitiveBinding(_ field: String) throws {
        let fixture = try completeMotionShapeFixture()
        _ = try RecitalPerformerTrack(document: fixture.document)
        try fixture.document.validateBinding(fixture.assets)
        let change: ([String], Any)
        switch field {
        case "morphSource": change = (["binding", "morphs", "0", "source", "nodeIndex"], 999)
        case "morphName": change = (["binding", "morphs", "0", "names", "0"], "not-the-authored-channel")
        case "surfaceSource": change = (["hands", "0", "digits", "0", "surface", "source", "nodeIndex"], 999)
        case "surfaceIndex": change = (["hands", "0", "digits", "0", "surface", "index"], 999_999)
        default: change = (["frames", "0", "contacts", "0", "4", "surfaceIndex"], 999_999)
        }
        let data = try mutateCompleteJSON(fixture.data, replacements: [change])
        let candidate = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data)
        #expect(throws: RecitalCompleteMotionError.binding) {
            _ = try RecitalPerformerTrack(document: candidate)
            try candidate.validateBinding(fixture.assets)
        }
    }


    @Test(arguments: ["root", "child"], [0.00005, 0.01])
    func directBindingKeepsTheAuthoredRestTolerance(_ kind: String, _ displacement: Double) throws {
        let fixture = try completeMotionShapeFixture()
        let original = fixture.document.binding
        try original.validateAssets(fixture.assets)
        let index = try #require(original.joints.firstIndex { ($0.parent == nil) == (kind == "root") })
        let joint = original.joints[index]
        var position = joint.rest.position
        position[0] += displacement
        var joints = original.joints
        joints[index] = .init(name: joint.name, parent: joint.parent,
                             rest: .init(position: position, rotation: joint.rest.rotation, scale: joint.rest.scale))
        let candidate = RecitalCompleteMotionDocument.Binding(joints: joints, morphs: original.morphs)
        _ = try candidate.jointPaths()
        // A self-consistent pose cannot redefine the independently authored rest binding.
        try candidate.validate(.init(time: 0, joints: joints.map(\.rest),
                                     morphs: candidate.morphs.map { Array(repeating: 0, count: $0.names.count) }))
        if displacement < 0.0001 {
            try candidate.validateAssets(fixture.assets)
        } else {
            #expect(throws: RecitalCompleteMotionError.binding) { try candidate.validateAssets(fixture.assets) }
        }
    }

    @Test(arguments: ["duplicateJoint", "missingParent", "cycle", "invalidRest", "duplicateMorphSource",
                     "duplicateMorphMesh", "emptyMorphMesh", "missingMorphRow", "invalidMorphSource",
                     "changedMorphSource", "emptyMorphNames", "duplicateMorphName", "changedMorphName", "reorderedMorphNames"])
    func directBindingRejectsInvalidStructureAndMorphIdentity(_ mutation: String) throws {
        let fixture = try completeMotionShapeFixture()
        let binding = fixture.document.binding
        try binding.validateAssets(fixture.assets)
        let change: ([String], Any)
        switch mutation {
        case "duplicateJoint": change = (["binding", "joints", "1", "name"], binding.joints[0].name)
        case "missingParent": change = (["binding", "joints", "1", "parent"], "absent")
        case "cycle": change = (["binding", "joints", "1", "parent"], binding.joints[1].name)
        case "invalidRest": change = (["binding", "joints", "0", "rest", "rotation"], [0, 0, 0, 0])
        case "duplicateMorphSource":
            let source = binding.morphs[0].source
            change = (["binding", "morphs", "1", "source"], ["nodeIndex": source.nodeIndex,
                       "meshIndex": source.meshIndex, "primitiveIndex": source.primitiveIndex])
        case "duplicateMorphMesh": change = (["binding", "morphs", "1", "mesh"], binding.morphs[0].mesh)
        case "emptyMorphMesh": change = (["binding", "morphs", "0", "mesh"], "")
        case "missingMorphRow": change = (["binding", "morphs"], [])
        case "invalidMorphSource": change = (["binding", "morphs", "0", "source", "primitiveIndex"], -1)
        case "changedMorphSource": change = (["binding", "morphs", "0", "source", "nodeIndex"], 999)
        case "emptyMorphNames": change = (["binding", "morphs", "0", "names"], [])
        case "duplicateMorphName": change = (["binding", "morphs", "0", "names", "1"], binding.morphs[0].names[0])
        case "changedMorphName": change = (["binding", "morphs", "0", "names", "0"], "not-the-authored-channel")
        default: change = (["binding", "morphs", "0", "names"], Array(binding.morphs[0].names.reversed()))
        }
        let data = try mutateCompleteJSON(fixture.data, replacements: [change])
        let candidate = try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data)
        // Exercise the bare-binding entry without relying on a track's validateShape call.
        #expect(throws: RecitalCompleteMotionError.binding) { try candidate.binding.validateAssets(fixture.assets) }
    }

    @Test func directBindingMatchesSourceIdentityAcrossIndependentRowOrder() throws {
        let fixture = try completeMotionShapeFixture()
        let binding = fixture.document.binding
        let reordered = RecitalCompleteMotionDocument.Binding(
            joints: Array(binding.joints.reversed()), morphs: Array(binding.morphs.reversed()))
        try reordered.validateAssets(fixture.assets)
    }

    @Test(arguments: ["attackStart", "noteOn", "noteOff", "releaseEnd"], ["before", "after", "both"])
    func exactEventFrameWinsOverNearbyFrames(_ boundary: String, _ neighbors: String) throws {
        let offsets: [Double] = neighbors == "both" ? [-5e-9, 5e-9] : [neighbors == "before" ? -5e-9 : 5e-9]
        let fixture = try completeEventFixture(boundary: boundary, offsets: offsets, includeExact: true)
        _ = try RecitalPerformerTrack(document: fixture.document)
        try fixture.document.validatePerformance(fixture.performance)
        #expect(throws: RecitalCompleteMotionError.unreviewed) { try fixture.document.validateQuality() }
    }

    @Test(arguments: ["attackStart", "noteOn", "noteOff", "releaseEnd"], [-5e-9, 5e-9])
    func nearbyEventFrameRequiresCanonicalAndOwnContacts(_ boundary: String, _ offset: Double) throws {
        let fixture = try completeEventFixture(boundary: boundary, offsets: [offset], includeExact: false)
        _ = try RecitalPerformerTrack(document: fixture.document)
        if (boundary == "attackStart" && offset < 0) || (boundary == "releaseEnd" && offset > 0) {
            #expect(throws: RecitalCompleteMotionError.contact) {
                try fixture.document.validatePerformance(fixture.performance)
            }
        } else {
            try fixture.document.validatePerformance(fixture.performance)
        }
        #expect(throws: RecitalCompleteMotionError.unreviewed) { try fixture.document.validateQuality() }
    }

    @Test(arguments: ["duplicate", "descending", "missing", "omitContact", "outsideTolerance"])
    func eventScheduleRejectsInvalidFramesAndMissingContact(_ mutation: String) throws {
        let fixture = try completeEventFixture(boundary: "attackStart", offsets: [], includeExact: true,
                                               mutation: mutation)
        if mutation == "duplicate" || mutation == "descending" {
            #expect(throws: RecitalCompleteMotionError.shape) { _ = try RecitalPerformerTrack(document: fixture.document) }
        } else {
            _ = try RecitalPerformerTrack(document: fixture.document)
            #expect(throws: RecitalCompleteMotionError.contact) { try fixture.document.validatePerformance(fixture.performance) }
        }
    }

}

private final class CompleteMotionFixtureBundle: NSObject {}

private struct CompleteExpectedWorld: Decodable {
    struct Joint: Decodable { let name: String; let matrix: [Double] }
    let time: Double
    let joints: [Joint]
}

private struct CompleteMotionFixture {
    let data: Data
    let document: RecitalCompleteMotionDocument
    let assets: RecitalSpatialAssets
    let performance: RecitalPerformance
    let expected: [RecitalCompleteMotionDocument.Pose]
    let worlds: [CompleteExpectedWorld]?
    let performanceHash: String
}

private func completeMotionFixture(_ variant: String = "window") throws -> CompleteMotionFixture {
    func read(_ name: String, hash: String) throws -> Data {
        let bundle = Bundle(for: CompleteMotionFixtureBundle.self)
        let root = try #require(bundle.url(forResource: "RecitalCompleteMotion", withExtension: "bundle"))
        let url = root.appendingPathComponent(name + ".json")
        let data = try Data(contentsOf: url)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try #require(actual == hash, "Frozen fixture identity changed: \(name)")
        return data
    }
    let dynamic = variant == "dynamic"
    let motionHash = dynamic ? "da9b52b014bef009aa236e42e3e0bec69fef6cadce7e17a6088aef6c86e6354d" : "d065d9d270c40d238e3f035dbdcef566d675251f21ae1d9429f643b449c84c67"
    let expectedHash = dynamic ? "545e7c98893b0030b3e6c88440a3dd4464eb51796dc3369049919bedec4decd3" : "a1b24b56f30f92ddf8ab61b6828741519a3a8ba3b2bcdbc7b560f1935400bb91"
    let data = try read("complete-\(variant)-motion", hash: motionHash)
    let expected = try read("complete-\(variant)-expected", hash: expectedHash)
    let assets = try read("complete-spatial", hash: "6b284068d3fae100773e4f4b32be11a53b42c6d427b3eb534e4622aad9eecdee")
    let performanceHash = "214a9cbdca9fe0c38f471a521293a10988e24c42137ffdac204499aa07d35e6e"
    let performance = try read("complete-performance", hash: performanceHash)
    let decoder = JSONDecoder()
    let worlds: [CompleteExpectedWorld]?
    if dynamic {
        worlds = try decoder.decode([CompleteExpectedWorld].self, from: read("complete-dynamic-worlds",
            hash: "39699aa516589f0c19af0f17af3c574c6324f71467b669eb88e714d3a609ff4e"))
    } else { worlds = nil }
    return CompleteMotionFixture(data: data,
        document: try decoder.decode(RecitalCompleteMotionDocument.self, from: data),
        assets: try decoder.decode(RecitalSpatialAssets.self, from: assets),
        performance: try decoder.decode(RecitalPerformance.self, from: performance),
        expected: try decoder.decode([RecitalCompleteMotionDocument.Pose].self, from: expected),
        worlds: worlds, performanceHash: performanceHash)
}

/// Only schema, source bindings and musical event identities are under test here.
/// All joint poses are the authored rest and all CMC rows are neutral. Original failed
/// review flags and partial coverage stay intact; these poses are not geometry-accepted motion.
private func completeMotionShapeFixture() throws -> CompleteMotionFixture {
    let original = try completeMotionFixture()
    var object = try #require(JSONSerialization.jsonObject(with: original.data) as? [String: Any])
    object["version"] = 5
    object["motionContract"] = ["kind": "complete-local-trs/v1", "maximumPlaybackRate": 1.25,
        "interpolation": "linear-position-and-non-cmc-morph/slerp-local-rotation/pose-driven-cmc"]
    var frames = try #require(object["frames"] as? [[String: Any]])
    let rest: [[String: Any]] = original.document.binding.joints.map {
        ["position": $0.rest.position, "rotation": $0.rest.rotation, "scale": $0.rest.scale]
    }
    for index in frames.indices {
        frames[index]["joints"] = rest
        var morphs = original.document.frames[index].pose.morphs
        for row in original.document.binding.morphs.indices
            where original.document.binding.morphs[row].names.contains(where: { $0.hasPrefix("CMC_SourceDetail_") }) {
            morphs[row] = Array(repeating: 0, count: morphs[row].count)
        }
        frames[index]["morphs"] = morphs
    }
    object["frames"] = frames
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    return CompleteMotionFixture(data: data,
        document: try JSONDecoder().decode(RecitalCompleteMotionDocument.self, from: data),
        assets: original.assets, performance: original.performance, expected: [], worlds: nil,
        performanceHash: original.performanceHash)
}

private func mutateCompleteJSON(_ data: Data, replacements: [([String], Any)]) throws -> Data {
    func replace(_ object: Any, path: ArraySlice<String>, value: Any) -> Any {
        guard let key = path.first else { return value }
        if var array = object as? [Any], let index = Int(key) {
            array[index] = replace(array[index], path: path.dropFirst(), value: value)
            return array
        }
        var dictionary = object as! [String: Any]
        dictionary[key] = replace(dictionary[key]!, path: path.dropFirst(), value: value)
        return dictionary
    }
    var object = try JSONSerialization.jsonObject(with: data)
    for (path, value) in replacements { object = replace(object, path: path[...], value: value) }
    return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
}


// These unit-only schedules isolate event-frame selection. Their repeated poses never
// represent an actual full-song trajectory; the original failed review remains intact.
private func completeEventFixture(boundary: String, offsets: [Double], includeExact: Bool,
                                  mutation: String? = nil) throws
    -> (document: RecitalCompleteMotionDocument, performance: RecitalPerformance) {
    let source = try completeMotionShapeFixture()
    let contact = try #require(source.document.frames.flatMap(\.contacts).flatMap { $0 }.compactMap { $0 }.first)
    let note = try #require(source.performance.notes.first { contact.ids.contains($0.id) })
    let start = try #require(note.attackStart), end = try #require(note.releaseEnd)
    let finger = note.finger
    try #require((1...5).contains(finger))
    let events = ["attackStart": start, "noteOn": note.time, "noteOff": note.release, "releaseEnd": end]
    let target = try #require(events[boundary])
    try #require(start > 1e-6 && start < note.time && note.time < note.release && note.release < end)
    let duration = end + 1
    var times = [0.0, duration] + events.filter { includeExact || $0.key != boundary }.map(\.value)
    times += offsets.map { target + $0 }
    times.sort()
    if mutation == "duplicate" { times.insert(target, at: try #require(times.firstIndex(of: target))) }
    if mutation == "descending" { times.swapAt(0, 1) }
    if mutation == "missing" { times.removeAll { $0 == target } }
    if mutation == "outsideTolerance" { times = times.map { $0 == target ? target - 15e-9 : $0 } }
    var object = try #require(JSONSerialization.jsonObject(with: source.data) as? [String: Any])
    let original = try #require((object["frames"] as? [[String: Any]])?.first)
    object["frames"] = times.map { time -> [String: Any] in
        var frame = original
        frame["time"] = time
        var contacts: [[Any]] = Array(repeating: Array(repeating: NSNull(), count: 5), count: 2)
        if start <= time && time <= end && !(mutation == "omitContact" && time == target) {
            contacts[note.hand == "left" ? 0 : 1][finger - 1] = [
                "ids": [note.id], "midi": note.midi, "rest": contact.rest,
                "surfaceIndex": contact.surfaceIndex
            ]
        }
        frame["contacts"] = contacts
        return frame
    }
    var review = try #require(object["review"] as? [String: Any])
    review["checkedIntervals"] = times.count - 1
    review["actualFrameSamples"] = times.count
    object["review"] = review
    let document = try JSONDecoder().decode(RecitalCompleteMotionDocument.self,
        from: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    let performance = RecitalPerformance(performanceSchemaVersion: source.performance.performanceSchemaVersion,
        id: "event-selection-unit-only", leadInSeconds: source.performance.leadInSeconds, duration: duration,
        source: source.performance.source, notes: [note], pedals: [], measures: [])
    return (document, performance)
}
