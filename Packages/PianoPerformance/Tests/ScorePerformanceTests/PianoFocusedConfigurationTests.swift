import Foundation
import ScorePerformance
import Testing

@Test
func focusedConfigurationRequiresAValidBaselineAndDistinctTargets() throws {
    typealias Configuration = PianoPerformancePlanningConfiguration
    let hash = String(repeating: "f", count: 64)
    func config(_ ids: [String], index: Int = 0, prior: [String] = [], digest: String? = nil) -> Configuration {
        Configuration(keyboardSHA256: hash, search: .init(explorationOccurrenceIDs: ids),
            retaining: .init(index: index, explorationOccurrenceIDs: prior, canonicalPlanSHA256: digest ?? hash))
    }
    let value = config(["second", "first"], index: 7, prior: ["a", "b"])
    #expect(value.isValid)
    #expect(try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(value)) == value)
    for bad in [config(["ok"], prior: ["b", "a"]), config(["ok"], prior: ["a", "a"]),
                config(["ok"], prior: [""]), config(["ok"], prior: (0...32).map(String.init).sorted()),
                config([]), config(["id", "id"]), config(["id"], index: -1), config(["id"], index: 8),
                config(["id"], digest: hash.uppercased()), config(["id"], digest: String(repeating: "９", count: 64))] {
        #expect(!bad.isValid)
    }
}
