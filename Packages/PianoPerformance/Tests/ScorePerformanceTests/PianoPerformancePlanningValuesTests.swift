import Foundation
import ScorePerformance
import Testing

private let keyboardSHA = String(repeating: "a", count: 64)

@Test
func planningConfigurationKeepsTheArchivedEncodingAndVersionsTheCurrentSearch() throws {
    let configuration = PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let frozen = #"{"algorithmID":"r1-bimanual-fingering-v2","candidateIndex":0,"keyboardSHA256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","leadInSeconds":1,"mechanicalTiming":{"attackSeconds":0.035,"releaseSeconds":0.045},"motionLimits":{"maximumHandSpanMeters":0.2},"search":{"changedHeuristicHandCost":0.5,"explorationOccurrenceIDs":[],"maximumCandidates":8,"maximumStates":128,"maximumStatesPerHandConfiguration":16,"maximumTransitions":5000000}}"#
    let archive = try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self, from: Data(frozen.utf8))
    #expect(try encoder.encode(archive) == Data(frozen.utf8))
    #expect(archive.isValid)
    #expect(archive.algorithmID != configuration.algorithmID)
    #expect(archive.search == configuration.search)
    #expect(archive.mechanicalTiming == configuration.mechanicalTiming)
    #expect(PianoPerformancePlanningConfiguration.currentAlgorithmID == "r1-bimanual-fingering-v3")
    #expect(configuration.isValid)
    let unknown = frozen.replacingOccurrences(of: "-v2", with: "-unknown")
    #expect(try !JSONDecoder().decode(PianoPerformancePlanningConfiguration.self, from: Data(unknown.utf8)).isValid)
}

@Test
func genericParametersStayIndependentOfTheArchivedV2AcceptanceDomain() {
    let timing = PianoMechanicalTiming(attackSeconds: 0.04, releaseSeconds: 0.06)
    let motion = PianoFingeringMotionLimits(maximumHandSpanMeters: 0.25)
    #expect(timing.attackSeconds == 0.04)
    #expect(timing.releaseSeconds == 0.06)
    #expect(motion.maximumHandSpanMeters == 0.25)
    #expect(!PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA, mechanicalTiming: timing).isValid)
    #expect(!PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA, motionLimits: motion).isValid)
    #expect(!PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA,
        leadInSeconds: PianoMechanicalTiming.r1.attackSeconds.nextDown).isValid)
    #expect(PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA,
        leadInSeconds: PianoMechanicalTiming.r1.attackSeconds).isValid)
    #expect(PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA,
        leadInSeconds: PianoMechanicalTiming.r1.attackSeconds.nextUp).isValid)
}

@Test
func motionInitializationDoesNotBecomeDecodeRepair() throws {
    #expect(PianoFingeringMotionLimits(maximumHandSpanMeters: -1).maximumHandSpanMeters == 0)
    #expect(PianoFingeringMotionLimits(maximumHandSpanMeters: .nan).maximumHandSpanMeters == 0)
    #expect(PianoFingeringMotionLimits(maximumHandSpanMeters: .infinity).maximumHandSpanMeters == 0)
    #expect(PianoFingeringMotionLimits(maximumHandSpanMeters: -.infinity).maximumHandSpanMeters == 0)
    let negative = try JSONDecoder().decode(PianoFingeringMotionLimits.self,
        from: Data(#"{"maximumHandSpanMeters":-1}"#.utf8))
    #expect(negative.maximumHandSpanMeters == -1)
    let negativeZero = try JSONDecoder().decode(PianoFingeringMotionLimits.self,
        from: Data(#"{"maximumHandSpanMeters":-0.0}"#.utf8))
    #expect(negativeZero.maximumHandSpanMeters.bitPattern == 0x8000_0000_0000_0000)
    let decoder = JSONDecoder()
    decoder.nonConformingFloatDecodingStrategy = .convertFromString(
        positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
    let nan = try decoder.decode(PianoFingeringMotionLimits.self,
        from: Data(#"{"maximumHandSpanMeters":"NaN"}"#.utf8))
    #expect(nan.maximumHandSpanMeters.isNaN)
}

@Test
func searchInitializationSortsWhileDecodeRetainsDeclaredOrder() throws {
    let initialized = PianoFingeringSearchOptions(explorationOccurrenceIDs: ["z", "a"])
    #expect(initialized.explorationOccurrenceIDs == ["a", "z"])
    var encoded = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(initialized)) as? [String: Any])
    encoded["explorationOccurrenceIDs"] = ["z", "a"]
    let decoded = try JSONDecoder().decode(PianoFingeringSearchOptions.self,
        from: JSONSerialization.data(withJSONObject: encoded))
    #expect(decoded.explorationOccurrenceIDs == ["z", "a"])
    #expect(initialized.isValid && decoded.isValid)
    #expect(!PianoFingeringSearchOptions(explorationOccurrenceIDs: ["", "a"]).isValid)
    #expect(!PianoFingeringSearchOptions(explorationOccurrenceIDs: ["a", "a"]).isValid)
    #expect(PianoFingeringSearchOptions(explorationOccurrenceIDs: (0..<32).map(String.init)).isValid)
    #expect(!PianoFingeringSearchOptions(explorationOccurrenceIDs: (0..<33).map(String.init)).isValid)
}

private struct SearchBoundary: Sendable {
    let name: String
    let options: PianoFingeringSearchOptions
    let accepted: Bool
}

@Test(arguments: [
    SearchBoundary(name: "states-zero", options: .init(maximumStates: 0), accepted: false),
    SearchBoundary(name: "states-one", options: .init(maximumStates: 1, maximumStatesPerHandConfiguration: 1, maximumCandidates: 1), accepted: true),
    SearchBoundary(name: "states-maximum", options: .init(maximumStates: 1024), accepted: true),
    SearchBoundary(name: "states-over", options: .init(maximumStates: 1025), accepted: false),
    SearchBoundary(name: "per-hand-zero", options: .init(maximumStatesPerHandConfiguration: 0), accepted: false),
    SearchBoundary(name: "per-hand-one", options: .init(maximumStatesPerHandConfiguration: 1), accepted: true),
    SearchBoundary(name: "per-hand-maximum", options: .init(maximumStatesPerHandConfiguration: 128), accepted: true),
    SearchBoundary(name: "per-hand-over", options: .init(maximumStatesPerHandConfiguration: 129), accepted: false),
    SearchBoundary(name: "candidates-zero", options: .init(maximumCandidates: 0), accepted: false),
    SearchBoundary(name: "candidates-one", options: .init(maximumCandidates: 1), accepted: true),
    SearchBoundary(name: "candidates-maximum", options: .init(maximumCandidates: 128), accepted: true),
    SearchBoundary(name: "candidates-over", options: .init(maximumCandidates: 129), accepted: false),
    SearchBoundary(name: "transitions-zero", options: .init(maximumTransitions: 0), accepted: false),
    SearchBoundary(name: "transitions-one", options: .init(maximumTransitions: 1), accepted: true),
    SearchBoundary(name: "transitions-maximum", options: .init(maximumTransitions: 50_000_000), accepted: true),
    SearchBoundary(name: "transitions-over", options: .init(maximumTransitions: 50_000_001), accepted: false),
    SearchBoundary(name: "cost-negative", options: .init(changedHeuristicHandCost: -0.01), accepted: false),
    SearchBoundary(name: "cost-zero", options: .init(changedHeuristicHandCost: 0), accepted: true),
    SearchBoundary(name: "cost-negative-zero", options: .init(changedHeuristicHandCost: -0.0), accepted: true),
    SearchBoundary(name: "cost-nan", options: .init(changedHeuristicHandCost: .nan), accepted: false),
    SearchBoundary(name: "cost-infinity", options: .init(changedHeuristicHandCost: .infinity), accepted: false),
    SearchBoundary(name: "cost-minus-infinity", options: .init(changedHeuristicHandCost: -.infinity), accepted: false),
])
private func searchLimitsKeepTheirExistingBoundaryAcceptance(boundary: SearchBoundary) {
    #expect(boundary.options.isValid == boundary.accepted, Comment(rawValue: boundary.name))
}

@Test(arguments: [-1, 0, 7, 8])
func archivedCandidateIndexMustSelectAnExistingBudgetedCandidate(index: Int) {
    let configuration = PianoPerformancePlanningConfiguration(keyboardSHA256: keyboardSHA, candidateIndex: index)
    #expect(configuration.isValid == [0, 7].contains(index))
}

@Test
func orderSelectionPreservesOptionalEncodingAndRawValues() throws {
    let fallback = ScorePerformanceOrderSelection(requested: .performed, applied: .written,
        approximationReason: "unresolved-navigation")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    #expect(try encoder.encode(fallback) == Data(#"{"applied":"written","approximationReason":"unresolved-navigation","requested":"performed"}"#.utf8))
    let written = ScorePerformanceOrderSelection(requested: .written, applied: .written)
    #expect(try encoder.encode(written) == Data(#"{"applied":"written","requested":"written"}"#.utf8))
    #expect(try JSONDecoder().decode(ScorePerformanceOrderSelection.self, from: encoder.encode(fallback)) == fallback)
}
