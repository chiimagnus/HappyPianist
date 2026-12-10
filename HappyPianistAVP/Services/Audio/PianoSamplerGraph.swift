import AudioToolbox
import AVFAudio
import Foundation

struct PianoSamplerGraph {
    let engine: AVAudioEngine
    let sampler: AVAudioUnitSampler
    let mixer: AVAudioMixerNode
    let sequencer: AVAudioSequencer

    static let soundFontResourceName = "YDP-GrandPiano"

    static func soundFontURL(resourceName: String = soundFontResourceName) -> URL? {
        Bundle.main.url(forResource: resourceName, withExtension: "sf2", subdirectory: "Audio")
    }

    static func loadSoundBank(_ sampler: AVAudioUnitSampler, _ url: URL, _ program: UInt8) throws {
        try sampler.loadSoundBankInstrument(at: url, program: program,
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
        let engine = AVAudioEngine()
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
