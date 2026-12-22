import Foundation
import RecitalAssets
import Testing

struct RecitalHandRigSemanticsTests {
    @Test(arguments: ["complete", "missingDigit", "duplicateJoint", "unrelatedModel"])
    func verifiesTheHandChainsWithoutAStageOrFootCalibration(condition: String) throws {
        let digest = String(repeating: "4", count: 64)
        func chain(_ side: String) -> [String: Any] {
            [
                "arm": ["\(side)/upper", "\(side)/lower", "\(side)/wrist"],
                "digits": (1...5).map { finger in
                    (1...3).map { joint in "\(side)/finger-\(finger)-\(joint)" }
                }
            ]
        }
        var right = chain("right")
        if condition == "missingDigit" { right["digits"] = [["joint-1", "joint-2", "joint-3"]] }
        if condition == "duplicateJoint" { right["arm"] = ["right/upper", "right/upper", "right/wrist"] }
        let asset = ["version": 1, "modelSHA256": digest, "left": chain("left"), "right": right] as [String: Any]
        let semantics = try JSONDecoder().decode(RecitalHandRigSemantics.self,
            from: JSONSerialization.data(withJSONObject: asset))
        let selected = condition == "unrelatedModel" ? String(repeating: "5", count: 64) : digest
        if condition == "complete" {
            try semantics.validate(modelSHA256: selected)
        } else {
            #expect(throws: (any Error).self) { try semantics.validate(modelSHA256: selected) }
        }
    }
}
