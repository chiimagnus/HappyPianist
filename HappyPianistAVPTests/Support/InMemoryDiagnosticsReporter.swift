import Diagnostics
@testable import HappyPianistAVP

actor InMemoryDiagnosticsReporter: DiagnosticsReporting {
    private(set) var events: [DiagnosticEvent] = []
    private let persistResult: Bool

    init(persistResult: Bool = true) {
        self.persistResult = persistResult
    }

    func record(_ event: DiagnosticEvent) -> DiagnosticRecordResult {
        events.append(event)
        return DiagnosticRecordResult(
            persistedForExport: event.persistence == .exportable && persistResult
        )
    }

    func waitForEvents(until condition: @Sendable ([DiagnosticEvent]) -> Bool) async -> [DiagnosticEvent] {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while !condition(events), clock.now < deadline {
            do {
                try await Task.sleep(for: .milliseconds(1))
            } catch {
                break
            }
        }
        return events
    }

    func events(at stage: String, count: Int = 1) async -> [DiagnosticEvent] {
        let snapshot = await waitForEvents { $0.filter { $0.stage == stage }.count >= count }
        return snapshot.filter { $0.stage == stage }
    }
}
