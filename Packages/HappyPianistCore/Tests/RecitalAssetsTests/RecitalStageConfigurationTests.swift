import Foundation
import Testing
import RecitalAssets

struct RecitalStageConfigurationTests {
    private func configuration(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> RecitalStageConfiguration {
        let identity = String(repeating: "a", count: 64)
        func file(_ name: String) -> [String: String] { ["file": name, "sha256": identity] }
        var value: [String: Any] = [
            "version": 1, "id": "reference", "scope": "distribution",
            "performer": ["id": "reference", "title": "Reference", "model": file("Models/performer.usdz"),
                "sourceSHA256": identity, "rig": file("rig.json"), "calibration": file("calibration.json"),
                "nativeImportContract": file("contract.json"), "binding": "verifiedNativeBinding",
                "jointCount": 61, "license": "CC0"],
            "piano": ["id": "piano", "model": file("Models/piano.usdz"), "sourceSHA256": identity,
                "geometry": file("geometry.json"), "license": "CC0"],
            "presentation": ["scale": 1.0, "yawRadians": 0.0]
        ]
        change(&value)
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try decoder.decode(RecitalStageConfiguration.self, from: JSONSerialization.data(withJSONObject: value))
    }

    @Test func displayChangesPreservePhysicalIdentityAndCalibrationChangesInvalidateIt() throws {
        let original = try configuration()
        try original.validate(allowResearchMotions: false)
        let display = try configuration { $0["presentation"] = ["scale": 0.5, "yawRadians": 1.2] }
        try display.validate(allowResearchMotions: false)
        #expect(display.physicalIdentity == original.physicalIdentity)
        let recalibrated = try configuration {
            var performer = $0["performer"] as! [String: Any]
            performer["calibration"] = ["file": "calibration.json", "sha256": String(repeating: "b", count: 64)]
            $0["performer"] = performer
        }
        #expect(recalibrated.physicalIdentity != original.physicalIdentity)
    }

    @Test func benchDepthAndSeatHeightIndependentlyInvalidateOldMotion() throws {
        let original = try configuration()
        let depth = try withBench(depth: -80, height: 480)
        let height = try withBench(depth: 0, height: 500)
        let both = try withBench(depth: -80, height: 500)
        for value in [depth, height, both] { try value.validate(allowResearchMotions: true) }
        #expect(depth.physicalIdentity == original.physicalIdentity + ":bench-v1:-80:480")
        #expect(height.physicalIdentity == original.physicalIdentity + ":bench-v1:0:500")
        #expect(both.physicalIdentity == original.physicalIdentity + ":bench-v1:-80:500")
        #expect(both.piano.geometry == original.piano.geometry)
        let hash = String(repeating: "a", count: 64)
        let oldMotion = try withBench(depth: -80, height: 500) { value in
            value["scope"] = "localResearch"
            value["researchMotions"] = [["id": "old", "title": "Old seat", "identities": [
                "score": hash, "plan": hash, "physicalConfiguration": original.physicalIdentity,
            ], "motion": ["file": "Motion/old.json", "sha256": hash]]]
        }
        #expect(throws: RecitalStageConfiguration.Failure.identity) { try oldMotion.validate(allowResearchMotions: true) }
    }

    @Test(arguments: [0, 393])
    func authoredStaticStageHasIndependentPhysicalIdentity(jointCount: Int) throws {
        let reference = try configuration()
        let hash = String(repeating: "b", count: 64)
        let preview = try configuration { value in
            var performer = value["performer"] as! [String: Any]
            performer["model"] = ["file": "static.usda", "sha256": hash]
            performer["sourceSHA256"] = hash
            performer["rig"] = nil
            performer["calibration"] = nil
            performer["nativeImportContract"] = nil
            performer["binding"] = "staticPreview"
            performer["jointCount"] = jointCount
            value["performer"] = performer
        }
        try preview.validate(allowResearchMotions: false)
        #expect(preview.piano == reference.piano)
        #expect(preview.presentation == reference.presentation)
        #expect(preview.performer.binding == .staticPreview)
        #expect(preview.physicalIdentity != reference.physicalIdentity)
    }

    @Test func zeroJointsCannotClaimVerifiedBinding() throws {
        let value = try configuration { configuration in
            var performer = configuration["performer"] as! [String: Any]
            performer["jointCount"] = 0
            configuration["performer"] = performer
        }
        #expect(throws: RecitalStageConfiguration.Failure.binding) { try value.validate(allowResearchMotions: true) }
    }

    @Test(arguments: [(-250, 350), (250, 600), (-251, 350), (251, 600), (0, 349), (0, 601)])
    func benchPlacementUsesBoundedPhysicalDimensions(depth: Int, height: Int) throws {
        let value = try withBench(depth: depth, height: height)
        if (-250...250).contains(depth) && (350...600).contains(height) {
            try value.validate(allowResearchMotions: false)
        } else {
            #expect(throws: (any Error).self) { try value.validate(allowResearchMotions: false) }
        }
    }

    private func withBench(depth: Int, height: Int,
                           change: (inout [String: Any]) -> Void = { _ in }) throws -> RecitalStageConfiguration {
        try configuration { value in
            var performer = value["performer"] as! [String: Any]
            performer["seating"] = ["depthOffsetMM": depth, "seatHeightMM": height]
            value["performer"] = performer
            change(&value)
        }
    }

    @Test(arguments: ["", "/absolute.usdz", "../outside.usdz", "a/../b.usdz", "a//b.usdz", "./model.usdz", "a\\b.usdz", "https:model.usdz"])
    func unsafeAssetPathsAreRejected(_ path: String) throws {
        let file = RecitalStageConfiguration.File(file: path, sha256: String(repeating: "a", count: 64))
        #expect(throws: RecitalStageConfiguration.Failure.path) { try file.validate() }
    }

    @Test(arguments: [0.0, -1.0, 1.0001])
    func invalidDisplayScalesAreRejected(_ scale: Double) throws {
        let value = try configuration { $0["presentation"] = ["scale": scale, "yawRadians": 0.0] }
        #expect(throws: RecitalStageConfiguration.Failure.presentation) { try value.validate(allowResearchMotions: true) }
    }

    @Test(arguments: ["NaN", "Infinity", "-Infinity"])
    func nonfiniteDisplayValuesAreRejected(_ value: String) throws {
        for property in ["scale", "yawRadians"] {
            let configuration = try configuration {
                var presentation: [String: Any] = ["scale": 1.0, "yawRadians": 0.0]
                presentation[property] = value
                $0["presentation"] = presentation
            }
            #expect(throws: RecitalStageConfiguration.Failure.presentation) { try configuration.validate(allowResearchMotions: true) }
        }
    }

    @Test func uncalibratedStaticResearchCannotClaimNativeBindingOrEnterRelease() throws {
        let preview = try configuration {
            $0["scope"] = "localResearch"
            var performer = $0["performer"] as! [String: Any]
            performer["binding"] = "staticPreview"
            performer.removeValue(forKey: "rig")
            performer.removeValue(forKey: "calibration")
            performer.removeValue(forKey: "nativeImportContract")
            $0["performer"] = performer
        }
        try preview.validate(allowResearchMotions: true)
        #expect(preview.performer.calibration == nil)
        try preview.validate(allowResearchMotions: false)
        let missingCalibration = try configuration {
            var performer = $0["performer"] as! [String: Any]
            performer.removeValue(forKey: "rig")
            performer.removeValue(forKey: "calibration")
            $0["performer"] = performer
        }
        #expect(throws: RecitalStageConfiguration.Failure.binding) {
            try missingCalibration.validate(allowResearchMotions: true)
        }
    }

    @Test(arguments: ["rig", "calibration"])
    func verifiedPartialModelsRequireTheirOwnBindingNotTheOtherCalibration(omitted: String) throws {
        let original = try configuration()
        let partial = try configuration {
            var performer = $0["performer"] as! [String: Any]
            performer.removeValue(forKey: omitted)
            $0["performer"] = performer
        }
        try partial.validate(allowResearchMotions: false)
        #expect(partial.performer.binding == .verifiedNativeBinding)
        #expect(partial.physicalIdentity != original.physicalIdentity)
    }

    @Test func researchMotionRequiresExplicitResearchScope() throws {
        let hash = String(repeating: "a", count: 64)
        let physical = try configuration().physicalIdentity
        let candidate: [String: Any] = ["id": "candidate", "title": "Candidate",
            "identities": ["score": hash, "plan": hash, "physicalConfiguration": physical],
            "motion": ["file": "Motion/candidate.json", "sha256": hash]]
        let value = try configuration { $0["researchMotions"] = [candidate] }
        #expect(throws: RecitalStageConfiguration.Failure.researchMotion) { try value.validate(allowResearchMotions: true) }
        let research = try configuration {
            $0["scope"] = "localResearch"
            $0["researchMotions"] = [candidate]
        }
        try research.validate(allowResearchMotions: true)
        #expect(research.researchMotions?.first?.matches(score: hash, plan: hash) == true)
        #expect(research.researchMotions?.first?.matches(score: hash, plan: String(repeating: "b", count: 64)) == false)
        #expect(throws: RecitalStageConfiguration.Failure.researchMotion) { try research.validate(allowResearchMotions: false) }
        let duplicated = try configuration {
            $0["scope"] = "localResearch"
            $0["researchMotions"] = [candidate, candidate]
        }
        #expect(throws: RecitalStageConfiguration.Failure.identity) { try duplicated.validate(allowResearchMotions: true) }
    }

    @Test func symlinksCannotEscapeTheConfiguredAssetRoot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "recital-stage-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let outside = root.deletingLastPathComponent().appending(path: "recital-outside-\(UUID()).usdz")
        try Data("outside asset".utf8).write(to: outside)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        try FileManager.default.createSymbolicLink(at: root.appending(path: "escape"), withDestinationURL: root.deletingLastPathComponent())
        let file = RecitalStageConfiguration.File(file: "escape/\(outside.lastPathComponent)", sha256: String(repeating: "a", count: 64))
        #expect(throws: RecitalStageConfiguration.Failure.path) { _ = try file.resolvedURL(relativeTo: root) }
    }
}
