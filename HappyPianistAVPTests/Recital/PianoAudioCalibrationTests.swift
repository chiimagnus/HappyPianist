import ScorePerformance
import AVFAudio
import Foundation
import ScorePreparation
import Testing
@testable import HappyPianistAVP

struct PianoAudioCalibrationTests {
    @Test func nativeSamplerPreservesDynamicsAndLimitsPolyphony() throws {
        let soundBank = try #require(PianoSamplerGraph.soundFontURL())
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        func render(_ events: [ScorePerformanceChannelEvent], duration: Double, name: String) throws -> AVAudioFile {
            let sequence = try RecitalMIDISequenceBuilder().buildSequence(from: events)
            let url = directory.appending(path: name + ".caf")
            _ = try PianoOfflineRenderer.render(midiData: sequence.midiData,
                minimumDuration: duration, soundFontURL: soundBank, outputURL: url)
            return try AVAudioFile(forReading: url)
        }

        func peak(_ audio: AVAudioFile, frames: AVAudioFrameCount) throws -> Float {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: frames))
            try audio.read(into: buffer, frameCount: frames)
            let channels = try #require(buffer.floatChannelData)
            var result: Float = 0
            var finite = true
            for channel in 0..<Int(audio.processingFormat.channelCount) {
                for frame in 0..<Int(buffer.frameLength) {
                    let value = channels[channel][frame]
                    finite = finite && value.isFinite
                    result = max(result, abs(value))
                }
            }
            #expect(finite)
            return result
        }

        let velocities: [UInt8] = [16, 32, 48, 64, 80, 96, 112, 127]
        var notes: [ScorePerformanceChannelEvent] = []
        for (index, velocity) in velocities.enumerated() {
            let time = Double(index) * 0.8 + 0.25
            notes.append(.init(timeSeconds: time, kind: .noteOn(midi: 60, velocity: velocity)))
            notes.append(.init(timeSeconds: time + 0.25, kind: .noteOff(midi: 60)))
        }
        let dynamic = try render(notes, duration: 7, name: "dynamics")
        var peaks: [Float] = []
        for index in velocities.indices {
            dynamic.framePosition = AVAudioFramePosition(Double(index) * 38_400 + 12_000)
            peaks.append(try peak(dynamic, frames: 24_000))
        }
        #expect(peaks.first! > 0.004)
        #expect(peaks.last! > 0.4)
        #expect(zip(peaks, peaks.dropFirst()).allSatisfy { $0.0 < $0.1 })
        #expect(peaks.last! < 0.95)

        var stress: [ScorePerformanceChannelEvent] = [
            .init(timeSeconds: 0.1, kind: .controlChange(controller: 64, value: 127))
        ]
        for index in 0..<4 {
            for note in 21...108 {
                let start = 0.25 + Double(index) * 0.23
                stress.append(.init(timeSeconds: start, kind: .noteOn(midi: note, velocity: 127)))
                stress.append(.init(timeSeconds: start + 0.15, kind: .noteOff(midi: note)))
            }
        }
        stress.append(.init(timeSeconds: 1.5, kind: .controlChange(controller: 64, value: 0)))
        let polyphonic = try render(stress, duration: 3, name: "polyphony")
        let maximum = try peak(polyphonic, frames: AVAudioFrameCount(polyphonic.length))
        #expect(maximum > 0.75)
        #expect(maximum < 0.95)
    }

    @Test func userVolumeRemainsLinearAndCanMute() {
        #expect(PianoSamplerGraph.outputVolume(for: 0) == 0)
        #expect(PianoSamplerGraph.outputVolume(for: 0.5) == PianoSamplerGraph.outputVolume(for: 1) / 2)
        #expect(PianoSamplerGraph.outputVolume(for: 1) == 0.89)
    }
}
