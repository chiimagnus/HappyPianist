import Foundation
import Testing

@MainActor
func waitForRecitalState(_ condition: @MainActor () -> Bool, timeout: Duration = .seconds(8)) async throws {
    let clock = ContinuousClock(), deadline = clock.now.advanced(by: timeout)
    while !condition(), clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    try #require(condition(), "Native state did not reach its required condition")
}
