import AVFAudio
import Foundation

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

/// Render the performance through the shared sampler, instrument and sequencer.
/// Render to a private file so seeking and resuming never retrigger held notes.
enum PianoOfflineRenderer {
    static func render(midiData: Data, minimumDuration: Double,
                       soundFontURL: URL, outputURL: URL, independentTracks: Int = 1) throws -> PianoAudioFormat {
        let sampleRate = 48_000.0
        let blockSize: AVAudioFrameCount = 1024
        let tailLimit = 30 * Int64(sampleRate)
        guard (1...16).contains(independentTracks), minimumDuration.isFinite, minimumDuration > 0,
              minimumDuration <= Double(Int64(UInt32.max) - tailLimit) / sampleRate,
              !midiData.isEmpty, !FileManager.default.fileExists(atPath: outputURL.path),
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
        else { throw PianoOfflineRenderError.invalidInput }
        try Task.checkCancellation()

        let graph = try PianoSamplerGraph.offline(format: format, maximumFrameCount: blockSize,
                                                  independentTracks: independentTracks)
        defer {
            graph.sequencer.stop()
            graph.engine.stop()
        }
        for sampler in graph.samplers { try PianoSamplerGraph.loadSoundBank(sampler, soundFontURL) }
        try graph.sequencer.load(from: midiData, options: [])
        if independentTracks == 1 {
            PianoSamplerGraph.prepareSequence(graph.sequencer, sampler: graph.sampler)
        } else {
            guard graph.sequencer.tracks.count == independentTracks else { throw PianoOfflineRenderError.invalidInput }
            for (track, sampler) in zip(graph.sequencer.tracks, graph.samplers) {
                track.destinationAudioUnit = sampler
            }
            graph.sequencer.tempoTrack.destinationAudioUnit = graph.sampler
            graph.sequencer.prepareToPlay()
        }
        graph.engine.prepare()
        try graph.engine.start()
        try graph.sequencer.start()
        guard let buffer = AVAudioPCMBuffer(pcmFormat: graph.engine.manualRenderingFormat, frameCapacity: blockSize)
        else { throw PianoOfflineRenderError.renderFailed }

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
                    if written >= minimumFrames && peak < 0.00001 {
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
