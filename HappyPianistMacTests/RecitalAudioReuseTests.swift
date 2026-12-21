import Foundation
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct RecitalAudioReuseTests {
    @Test func sameAcousticsReuseTheFileButResetClockAndReleaseItAfterSwitch() async throws {
        let score = try await loadFrozenScore()
        let midi = score.audioSequence.midiData
        let first = RecitalAudioPlayer(playbackRate: .half)
        let firstFormat = try await first.prepare(midiData: midi, minimumDuration: score.duration)
        try await first.seek(to: 0.2)
        #expect(await first.snapshot().seconds > 0)
        var retained = await first.preparedRender
        let url = try #require(retained?.url)
        await first.close()
        #expect(FileManager.default.fileExists(atPath: url.path))

        let next = RecitalAudioPlayer(playbackRate: .reduced)
        let reused = try await next.prepare(midiData: midi, minimumDuration: score.duration, reusing: retained)
        #expect(await next.preparedRender === retained)
        #expect(reused.frameCount == firstFormat.frameCount)
        #expect(await next.snapshot().seconds == 0)
        #expect(await !next.hasOutputGraph)

        _ = try await next.prepare(midiData: midi, minimumDuration: score.duration + 1, reusing: retained)
        let changedURL = try #require(await next.preparedRender?.url)
        #expect(changedURL != url)
        retained = nil
        #expect(!FileManager.default.fileExists(atPath: url.path))
        await next.close()
        #expect(!FileManager.default.fileExists(atPath: changedURL.path))
    }

    @Test func aMissingRenderIsRegeneratedAndCancelledPreparationDoesNotClaimIt() async throws {
        let score = try await loadFrozenScore(alternate: true)
        let midi = score.audioSequence.midiData
        let first = RecitalAudioPlayer()
        _ = try await first.prepare(midiData: midi, minimumDuration: score.duration)
        let retained = try #require(await first.preparedRender)
        await first.close()
        try FileManager.default.removeItem(at: retained.url)

        let next = RecitalAudioPlayer()
        _ = try await next.prepare(midiData: midi, minimumDuration: score.duration, reusing: retained)
        #expect(await next.preparedRender?.url != retained.url)

        let cancelled = RecitalAudioPlayer()
        await #expect(throws: CancellationError.self) {
            try await Task {
                withUnsafeCurrentTask { $0?.cancel() }
                _ = try await cancelled.prepare(midiData: midi, minimumDuration: score.duration,
                    reusing: await next.preparedRender)
            }.value
        }
        #expect(await cancelled.preparedRender == nil)
        await next.close()
    }

    private func loadFrozenScore(alternate: Bool = false) async throws -> LoadedRecital {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let fixture = try await makeRecitalLibraryFixture(at: directory, using: loader, alternate: alternate, withPedal: false)
        let program = try await loader.load(fixture.entry)
        try fixture.requireFrozenPlan(in: program)
        return program
    }
}
