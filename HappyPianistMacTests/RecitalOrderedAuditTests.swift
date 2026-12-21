import Testing
@testable import HappyPianistMac

struct RecitalOrderedAuditTests {
    private typealias Generation = RecitalNativeMotionGeneration

    @Test
    func concurrentAuditsCommitOnlyTheAdmittedOrderedPrefix() async throws {
        enum Probe: Error { case failed }
        for width in [1, 3, 16] {
            var pending = [Int]()
            var committed = [Int]()
            try await Generation.Engine.orderedAudits(Array(0..<10), width: width) { i in
                if i == 2 { throw Probe.failed }
                return i * i
            } begin: { i in
                #expect(pending.isEmpty)
                guard i < 6 else { return false }
                pending.append(i)
                return true
            } commit: { i, result in
                #expect(pending == [i])
                pending.removeAll()
                committed.append((try? result.get()) ?? -1)
            }
            #expect(pending.isEmpty)
            #expect(committed == [0, 1, -1, 9, 16, 25])
        }
    }

    @Test
    func cancellationDuringBudgetRefusalDoesNotReturnNormally() async throws {
        for stop in [0, 1, 3] {
            let commits = try await Task.detached {
                var written = [Int]()
                do {
                    try await Generation.Engine.orderedAudits(Array(0..<4), width: 2) { $0 } begin: { i in
                        if i != stop { return true }
                        withUnsafeCurrentTask { $0?.cancel() }
                        return false
                    } commit: { i, _ in
                        written.append(i)
                    }
                    Issue.record("A cancelled budget refusal must not produce a normal ending")
                } catch is CancellationError {}
                return written
            }.value
            #expect(commits == Array(0..<stop))
        }
    }

    @Test
    func cancellationInCommitStopsBeforeAnotherAttemptOrSuccess() async throws {
        for (count, stop) in [(1, 0), (3, 0), (4, 1)] {
            let (attempts, commits) = try await Task.detached {
                var began = [Int](), written = [Int]()
                do {
                    try await Generation.Engine.orderedAudits(Array(0..<count), width: 2) { $0 } begin: { i in
                        began.append(i)
                        return true
                    } commit: { i, _ in
                        written.append(i)
                        if i == stop { withUnsafeCurrentTask { $0?.cancel() } }
                    }
                    Issue.record("A cancelled final commit must not produce a successful ending")
                } catch is CancellationError {}
                return (began, written)
            }.value
            #expect(attempts == Array(0...stop))
            #expect(commits == attempts)
        }
    }

    @Test
    func checkpointWriteFailureStopsLaterAuditCommits() async {
        enum Probe: Error { case writeFailed }
        var attempts = [Int](), commits = [Int]()
        do {
            try await Generation.Engine.orderedAudits(Array(0..<12), width: 4) { $0 } begin: { i in
                attempts.append(i)
                return true
            } commit: { i, _ in
                if i == 1 { throw Probe.writeFailed }
                commits.append(i)
            }
            Issue.record("Missing checkpoint error")
        } catch {
            #expect(error is Probe)
        }
        #expect(attempts == [0, 1])
        #expect(commits == [0])
    }
}
