import AudioToolbox
import AVFAudio
import Foundation

struct PianoSamplerGraph {
    let engine: AVAudioEngine
    let sampler: AVAudioUnitSampler
    let mixer: AVAudioMixerNode
    let sequencer: AVAudioSequencer

    static let soundFontResourceName = "YDP-GrandPiano"

    static func soundFontURL() -> URL? {
        Bundle.main.url(forResource: soundFontResourceName, withExtension: "sf2", subdirectory: "Audio")
    }

    static func loadSoundBank(_ sampler: AVAudioUnitSampler, _ url: URL) throws {
        try sampler.loadSoundBankInstrument(at: url, program: 0,
            bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: 0)
        // 保留普通演奏的力度差异；仅在接近满幅时由原生限制器控制峰值。
        sampler.overallGain = 3
    }

    static func prepareSequence(_ sequencer: AVAudioSequencer, sampler: AVAudioUnitSampler) {
        for track in sequencer.tracks { track.destinationAudioUnit = sampler }
        sequencer.tempoTrack.destinationAudioUnit = sampler
        sequencer.prepareToPlay()
    }

    static func outputVolume(for userVolume: Float) -> Float {
        // 限制器后约 1 dB 余量，避免极端瞬态与输出格式转换削波。
        userVolume * 0.89
    }

    static func live() -> Self {
        make(engine: AVAudioEngine())
    }

    static func offline(format: AVAudioFormat, maximumFrameCount: AVAudioFrameCount) throws -> Self {
        let engine = AVAudioEngine()
        // Enter manual rendering before creating the mixer or connecting nodes.
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maximumFrameCount)
        return make(engine: engine)
    }

    private static func make(engine: AVAudioEngine) -> Self {
        let sampler = AVAudioUnitSampler()
        let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0
        ))
        // 原生峰值限制器的 1 ms 前瞻保留击键瞬态及演奏时序。
        limiter.auAudioUnit.parameterTree?.parameter(withAddress: AUParameterAddress(kLimiterParam_AttackTime))?.value = 0.001
        engine.attach(sampler)
        engine.attach(limiter)
        let mixer = engine.mainMixerNode
        engine.connect(sampler, to: limiter, format: nil)
        engine.connect(limiter, to: mixer, format: nil)
        mixer.outputVolume = outputVolume(for: 1)
        return Self(
            engine: engine,
            sampler: sampler,
            mixer: mixer,
            sequencer: AVAudioSequencer(audioEngine: engine)
        )
    }
}
