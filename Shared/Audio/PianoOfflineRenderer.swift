import AudioToolbox
import AVFAudio
import Foundation
import MIDIFile

struct PianoAudioFormat: Sendable {
    let sampleRate: Double
    let channels: UInt32
    let frameCount: Int64

    var duration: Double { Double(frameCount) / sampleRate }
}

enum PianoOfflineRenderError: LocalizedError {
    case missingSoundFont, invalidInput, renderFailed, unfinishedTail

    var errorDescription: String? {
        switch self {
        case .missingSoundFont: "钢琴音源缺失，请重新安装应用。"
        case .invalidInput: "演奏数据或音频输出位置无效。"
        case .renderFailed: "无法生成演奏音频。"
        case .unfinishedTail: "演奏音频未能自然结束。"
        }
    }
}

/// Renders the original MIDI order through one sample clock on the piano sampler.
/// Seeking and resuming then play the resulting file, rather than retriggering a note.
enum PianoOfflineRenderer {
    private struct SamplerEvent {
        let frame: AUEventSampleTime
        let bytes: [UInt8]
    }

    private static func samplerEvents(_ midiData: Data, sampleRate: Double) throws -> [SamplerEvent] {
        // RecitalMIDISequenceBuilder already composed the music's tempo changes
        // into one seconds-based performance track at 60 BPM.
        let midi = try MIDIFileReader().read(midiData)
        guard midi.format == .simultaneousTracks, case let .ticksPerQuarter(ticksPerSecond) = midi.division,
              midi.tracks.count == 2, midi.tracks[0].count == 2, midi.tracks[0][0].tick == 0,
              midi.tracks[0][0].message == .tempo(microsecondsPerQuarter: 1_000_000)
        else { throw PianoOfflineRenderError.invalidInput }
        return try midi.tracks[1].dropLast().map { event in
            guard case let .channel(message) = event.message,
                  let frame = AUEventSampleTime(exactly: (Double(event.tick) * sampleRate / Double(ticksPerSecond)).rounded())
            else { throw PianoOfflineRenderError.invalidInput }
            var bytes = [message.status, message.data1]
            if let value = message.data2 { bytes.append(value) }
            return .init(frame: frame, bytes: bytes)
        }
    }

    static func render(midiData: Data, minimumDuration: Double,
                       soundFontURL: URL, outputURL: URL) throws -> PianoAudioFormat {
        let sampleRate = 48_000.0
        let blockSize: AVAudioFrameCount = 1024
        let tailLimit = 30 * Int64(sampleRate)
        guard minimumDuration.isFinite, minimumDuration > 0,
              minimumDuration <= Double(Int64(UInt32.max) - tailLimit) / sampleRate,
              !midiData.isEmpty, !FileManager.default.fileExists(atPath: outputURL.path),
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
        else { throw PianoOfflineRenderError.invalidInput }
        try Task.checkCancellation()

        let graph = try PianoSamplerGraph.offline(format: format, maximumFrameCount: blockSize)
        defer { graph.engine.stop() }
        try PianoSamplerGraph.loadSoundBank(graph.sampler, soundFontURL)
        graph.engine.prepare()
        try graph.engine.start()
        let samplerRate = graph.sampler.outputFormat(forBus: 0).sampleRate
        guard let scheduleMIDI = graph.sampler.auAudioUnit.scheduleMIDIEventBlock,
              let buffer = AVAudioPCMBuffer(pcmFormat: graph.engine.manualRenderingFormat, frameCapacity: blockSize)
        else { throw PianoOfflineRenderError.renderFailed }
        let events = try samplerEvents(midiData, sampleRate: samplerRate)
        var nextEvent = events.startIndex

        let minimumFrames = Int64((minimumDuration * sampleRate).rounded(.up))
        let maximumFrames = minimumFrames + tailLimit
        var written: Int64 = 0
        var quietFrames: Int64 = 0
        var stalled = 0
        var complete = false
        defer { if !complete { try? FileManager.default.removeItem(at: outputURL) } }
        do {
            var fileSettings = format.settings
            fileSettings[AVLinearPCMIsNonInterleaved] = false
            let output = try AVAudioFile(forWriting: outputURL, settings: fileSettings,
                                         commonFormat: .pcmFormatFloat32, interleaved: false)
            while written < maximumFrames {
                try Task.checkCancellation()
                let count = AVAudioFrameCount(min(Int64(blockSize), maximumFrames - written))
                // The converter can pull ahead of the 48 kHz output block. Queue
                // one more block in the sampler's own clock, without restamping it.
                let horizon = Double(written + Int64(count) + Int64(blockSize)) * samplerRate / sampleRate
                while nextEvent < events.endIndex, Double(events[nextEvent].frame) < horizon {
                    let event = events[nextEvent]
                    event.bytes.withUnsafeBufferPointer { bytes in
                        scheduleMIDI(event.frame, 0, bytes.count, bytes.baseAddress!)
                    }
                    // A temporary render retry must not enqueue these events again.
                    nextEvent += 1
                }
                switch try graph.engine.renderOffline(count, to: buffer) {
                case .success:
                    guard buffer.frameLength == count, let channels = buffer.floatChannelData
                    else { throw PianoOfflineRenderError.renderFailed }
                    stalled = 0
                    var peak: Float = 0
                    for channel in 0..<Int(format.channelCount) {
                        for frame in 0..<Int(count) {
                            let value = channels[channel][frame]
                            guard value.isFinite else { throw PianoOfflineRenderError.renderFailed }
                            peak = max(peak, abs(value))
                        }
                    }
                    try output.write(from: buffer)
                    written += Int64(count)
                    // ponytail: 原生采样器不公开声部数；以完整乐曲后连续一秒低于
                    // -100 dBFS 作为尾音结束判据，超时失败而不是截断仍可闻的尾音。
                    if nextEvent == events.endIndex && written >= minimumFrames && peak < 0.00001 {
                        quietFrames += Int64(count)
                    } else {
                        quietFrames = 0
                    }
                    if written >= minimumFrames, quietFrames >= Int64(sampleRate) { break }
                    continue
                case .cannotDoInCurrentContext:
                    stalled += 1
                    guard stalled < 32 else { throw PianoOfflineRenderError.renderFailed }
                    continue
                case .insufficientDataFromInputNode, .error:
                    throw PianoOfflineRenderError.renderFailed
                @unknown default:
                    throw PianoOfflineRenderError.renderFailed
                }
                break
            }
            guard written >= minimumFrames, quietFrames >= Int64(sampleRate)
            else { throw PianoOfflineRenderError.unfinishedTail }
        }
        try Task.checkCancellation()
        let result = try AVAudioFile(forReading: outputURL)
        guard result.length == written, result.processingFormat.sampleRate == sampleRate,
              result.processingFormat.channelCount == format.channelCount
        else { throw PianoOfflineRenderError.renderFailed }
        complete = true
        return PianoAudioFormat(sampleRate: sampleRate, channels: format.channelCount, frameCount: written)
    }
}
