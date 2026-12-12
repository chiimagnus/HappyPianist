import Foundation

public struct PracticeSequencerSequence: Sendable {
    public let midiData: Data
    public let durationSeconds: TimeInterval
    public let events: [PracticeSequencerMIDIEvent]
    public let outputApproximations: [PerformanceOutputApproximation]

    public init(
        midiData: Data,
        durationSeconds: TimeInterval,
        events: [PracticeSequencerMIDIEvent],
        outputApproximations: [PerformanceOutputApproximation] = []
    ) {
        self.midiData = midiData
        self.durationSeconds = durationSeconds
        self.events = events
        self.outputApproximations = outputApproximations
    }
}
