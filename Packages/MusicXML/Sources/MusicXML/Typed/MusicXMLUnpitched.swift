/// A written staff position without a sounding pitch. The complete declaration
/// remains available even when its optional display-step/display-octave pair is invalid.
public struct MusicXMLUnpitched: Equatable, Sendable {
    public enum Position: Equatable, Sendable {
        case staffMiddle
        case display(step: MusicXMLPitch.Step, octave: Int)
    }

    public let element: MusicXMLWrittenElement
    public let sourceReference: MusicXMLSourceReference?
    public let position: Position?

    public init(stepToken: String? = nil, octaveToken: String? = nil) {
        let children: [MusicXMLWrittenElement] = [
            stepToken.map { .init(name: "display-step", attributes: [:], text: $0) },
            octaveToken.map { .init(name: "display-octave", attributes: [:], text: $0) }
        ].compactMap { $0 }
        self.init(element: .init(name: "unpitched", attributes: [:], children: children))
    }

    public init(element: MusicXMLWrittenElement,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.element = element
        self.sourceReference = sourceReference
        guard element.name == "unpitched", MusicXMLLexical.xmlToken(element.text) == "" else {
            position = nil
            return
        }
        if element.children.isEmpty {
            position = .staffMiddle
        } else if element.children.map(\.name) == ["display-step", "display-octave"],
                  element.children.allSatisfy({ $0.children.isEmpty }),
                  let step = MusicXMLPitch.Step(rawValue: element.children[0].text),
                  let octave = MusicXMLLexical.xmlToken(element.children[1].text).flatMap(Int.init),
                  (0...9).contains(octave) {
            position = .display(step: step, octave: octave)
        } else {
            position = nil
        }
    }
}
