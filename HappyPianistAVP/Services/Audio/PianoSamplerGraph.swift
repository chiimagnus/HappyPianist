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
        // 固定增益余量同时用于实时合成与离线渲染；避免强奏复调削波。
        sampler.overallGain = -15
    }

    static func prepareSequence(_ sequencer: AVAudioSequencer, sampler: AVAudioUnitSampler) {
        for track in sequencer.tracks { track.destinationAudioUnit = sampler }
        sequencer.tempoTrack.destinationAudioUnit = sampler
        sequencer.prepareToPlay()
    }

    static func live() -> Self {
        let engine = AVAudioEngine()
        let sampler = AVAudioUnitSampler()
        engine.attach(sampler)
        let mixer = engine.mainMixerNode
        engine.connect(sampler, to: mixer, format: nil)
        return Self(
            engine: engine,
            sampler: sampler,
            mixer: mixer,
            sequencer: AVAudioSequencer(audioEngine: engine)
        )
    }
}
