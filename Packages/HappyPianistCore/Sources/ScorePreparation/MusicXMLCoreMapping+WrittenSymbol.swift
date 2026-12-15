import MusicCore
import MusicXML

extension MusicXMLCoreMapping {
    static func harmonic(_ value: MusicXMLHarmonic) -> ScoreHarmonic {
        .init(kind: value.kind.map { switch $0 { case .natural: .natural; case .artificial: .artificial } },
              pitch: value.pitch.map { switch $0 { case .base: .base; case .touching: .touching; case .sounding: .sounding } })
    }
    static func technicalArrow(_ value: MusicXMLTechnicalArrow) -> ScoreTechnicalArrow {
        let shape: ScoreTechnicalArrow.Shape
        switch value.shape {
        case let .circular(rotation):
            shape = .circular(rotation == .clockwise ? .clockwise : .anticlockwise)
        case let .linear(direction, style, headOnly):
            let mapped: ScoreTechnicalArrow.Direction = switch direction {
            case .left: .left; case .up: .up; case .right: .right; case .down: .down
            case .northwest: .northwest; case .northeast: .northeast; case .southeast: .southeast; case .southwest: .southwest
            case .leftRight: .leftRight; case .upDown: .upDown
            case .northwestSoutheast: .northwestSoutheast; case .northeastSouthwest: .northeastSouthwest
            case .other: .other
            }
            let mappedStyle: ScoreTechnicalArrow.Style? = style.map {
                switch $0 {
                case .single: .single; case .double: .double; case .filled: .filled; case .hollow: .hollow
                case .paired: .paired; case .combined: .combined; case .other: .other
                }
            }
            shape = .linear(direction: mapped, style: mappedStyle, headOnly: headOnly)
        }
        return .init(shape: shape, smuflName: value.smuflName)
    }
    static func principalVoice(_ value: MusicXMLPrincipalVoice) -> ScorePrincipalVoice {
        let symbol: ScorePrincipalVoice.Symbol = switch value.symbol {
        case .hauptstimme: .hauptstimme; case .nebenstimme: .nebenstimme
        case .plain: .plain; case .none: .none
        }
        return .init(role: value.role == .start ? .start : .stop, symbol: symbol, analysis: value.analysis)
    }
    static func staffDivide(_ value: MusicXMLStaffDivide) -> ScoreStaffDivide {
        switch value { case .up: .up; case .down: .down; case .upDown: .upDown }
    }
}
