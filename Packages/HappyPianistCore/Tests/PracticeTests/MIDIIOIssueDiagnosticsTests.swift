import Diagnostics
import MIDIIO
import Practice
import Testing
import os

private final class MIDIIORecordingReporter: DiagnosticsReporting, Sendable {
    let events = OSAllocatedUnfairLock(initialState: [DiagnosticEvent]())

    func recordSystem(_ event: DiagnosticEvent) {
        events.withLock { $0.append(event) }
    }

    func record(_ event: DiagnosticEvent) async -> DiagnosticRecordResult {
        recordSystem(event)
        return .init(persistedForExport: false)
    }
}

@Test
func nativeMIDIIssuesRetainProductDiagnosticStagesAndPersistence() {
    let reporter = MIDIIORecordingReporter()
    let cases: [(MIDIIOIssue, DiagnosticSeverity, String, String)] = [
        (.midi2PortUnavailable, .warning, "inputSubscribe", "midi2PortUnavailable"),
        (.connectSourceFailed(status: -10833), .error, "connectSource", "status=-10833"),
        (.createMIDI2PortFailed(status: -10844), .warning, "createMIDI2Port", "status=-10844"),
        (.refreshSourcesFailed(reason: "refresh"), .error, "refreshSources", "refresh"),
        (.streamOverflow(protocolName: "MIDI 2"), .error, "streamOverflow", "protocol=MIDI 2"),
        (.protocolMismatch(messageType: "channelVoice1", expected: 1, actual: 2), .warning, "protocolMismatch", "messageType=channelVoice1, expected=1, actual=2"),
        (.flushFailed(status: -10838), .error, "flush", "status=-10838"),
        (.routeFlushFailed(status: -10838), .error, "routeFlush", "status=-10838"),
        (.sendFailed(status: -10838), .error, "send", "status=-10838"),
    ]
    for (issue, _, _, _) in cases { reporter.recordMIDIIOIssue(issue) }
    let events = reporter.events.withLock { $0 }
    #expect(events.count == cases.count)
    for (event, expected) in zip(events, cases) {
        #expect(event.severity == expected.1)
        #expect(event.stage == "coreMIDI.\(expected.2)")
        #expect(event.reason == expected.3)
        #expect(event.category == .midi)
        #expect(event.code == .runtimeEvent)
        #expect(event.persistence == .systemOnly)
    }
}
