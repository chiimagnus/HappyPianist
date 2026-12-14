public struct MusicXMLHarmonic: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable { case natural, artificial }
    public enum Pitch: String, Equatable, Sendable {
        case base = "base-pitch", touching = "touching-pitch", sounding = "sounding-pitch"
    }
    public let kind: Kind?
    public let pitch: Pitch?

    public init(kind: Kind? = nil, pitch: Pitch? = nil) { self.kind = kind; self.pitch = pitch }

    init?(_ element: MusicXMLWrittenElement) {
        guard MusicXMLWrittenSymbol.validPlacement(element), MusicXMLWrittenSymbol.whitespace(element.text),
              element.attributes["print-object"] == nil || MusicXMLLexical.yesNo(element.attributes["print-object"]) != nil,
              element.children.allSatisfy(MusicXMLWrittenSymbol.emptyLeaf) else { return nil }
        var children = element.children[...]
        kind = children.first.flatMap { Kind(rawValue: $0.name) }
        if kind != nil { children = children.dropFirst() }
        pitch = children.first.flatMap { Pitch(rawValue: $0.name) }
        if pitch != nil { children = children.dropFirst() }
        guard children.isEmpty else { return nil }
    }
}

public struct MusicXMLTechnicalArrow: Equatable, Sendable {
    public enum Direction: String, CaseIterable, Equatable, Sendable {
        case left, up, right, down, northwest, northeast, southeast, southwest
        case leftRight = "left right", upDown = "up down"
        case northwestSoutheast = "northwest southeast", northeastSouthwest = "northeast southwest"
        case other
    }
    public enum Style: String, CaseIterable, Equatable, Sendable {
        case single, double, filled, hollow, paired, combined, other
    }
    public enum Rotation: String, Equatable, Sendable { case clockwise, anticlockwise }
    public enum Shape: Equatable, Sendable {
        case linear(direction: Direction, style: Style?, headOnly: Bool)
        case circular(Rotation)
    }
    public let shape: Shape
    public let smuflName: String?

    public init(shape: Shape, smuflName: String? = nil) { self.shape = shape; self.smuflName = smuflName }

    init?(_ element: MusicXMLWrittenElement) {
        guard MusicXMLWrittenSymbol.validPlacement(element), MusicXMLWrittenSymbol.whitespace(element.text),
              let first = element.children.first,
              element.children.allSatisfy({ $0.children.isEmpty && $0.attributes.isEmpty }) else { return nil }
        smuflName = MusicXMLLexical.xmlToken(element.attributes["smufl"])
        guard element.attributes["smufl"] == nil || smuflName?.isEmpty == false else { return nil }
        if first.name == "circular-arrow" {
            guard element.children.count == 1, let rotation = Rotation(rawValue: first.text) else { return nil }
            shape = .circular(rotation)
        } else {
            guard first.name == "arrow-direction", let direction = Direction(rawValue: first.text) else { return nil }
            var children = element.children.dropFirst()
            var style: Style?
            if children.first?.name == "arrow-style" {
                guard let value = Style(rawValue: children.first!.text) else { return nil }
                style = value
                children = children.dropFirst()
            }
            let headOnly = children.first?.name == "arrowhead"
            if headOnly {
                guard MusicXMLWrittenSymbol.emptyLeaf(children.first!) else { return nil }
                children = children.dropFirst()
            }
            guard children.isEmpty else { return nil }
            shape = .linear(direction: direction, style: style, headOnly: headOnly)
        }
    }
}

public struct MusicXMLPrincipalVoice: Equatable, Sendable {
    public enum Role: String, Equatable, Sendable { case start, stop }
    public enum Symbol: String, Equatable, Sendable {
        case hauptstimme = "Hauptstimme", nebenstimme = "Nebenstimme", plain, none
    }
    public let role: Role
    public let symbol: Symbol
    /// Source analysis text is never a printed label.
    public let analysis: String

    public init(role: Role, symbol: Symbol, analysis: String = "") {
        self.role = role; self.symbol = symbol; self.analysis = analysis
    }
    init?(_ element: MusicXMLWrittenElement) {
        guard element.children.isEmpty,
              let role = MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(Role.init(rawValue:)),
              let rawSymbol = element.attributes["symbol"], let symbol = Symbol(rawValue: rawSymbol),
              role == .start || symbol == .plain || symbol == .none else { return nil }
        self.init(role: role, symbol: symbol, analysis: element.text)
    }
}

public enum MusicXMLStaffDivide: String, Equatable, Sendable { case up, down, upDown = "up-down" }

enum MusicXMLWrittenSymbol {
    static func whitespace(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { [0x20, 0x09, 0x0A, 0x0D].contains($0.value) }
    }
    static func emptyLeaf(_ element: MusicXMLWrittenElement) -> Bool { element.attributes.isEmpty && empty(element) }
    static func empty(_ element: MusicXMLWrittenElement) -> Bool {
        element.children.isEmpty && whitespace(element.text)
    }
    static func validPlacement(_ element: MusicXMLWrittenElement) -> Bool {
        guard let raw = element.attributes["placement"] else { return true }
        let placement = MusicXMLLexical.xmlToken(raw)
        return placement == "above" || placement == "below"
    }
    static func explicitSMuFL(_ rawName: String?, text: String,
                              origin: MusicXMLPointContent.HorizontalOrigin) -> MusicXMLPointContent? {
        guard let name = MusicXMLLexical.xmlToken(rawName), !name.isEmpty else { return nil }
        return .init(kind: .symbol, text: text, runs: [.symbol(name)], horizontalOrigin: origin)
    }
    static func direction(_ element: MusicXMLWrittenElement) -> MusicXMLPointContent? {
        let run: MusicXMLPointRun
        switch element.name {
        case "eyeglasses":
            guard empty(element) else { return nil }
            run = .symbol("miscEyeglasses")
        case "principal-voice":
            guard let value = MusicXMLPrincipalVoice(element) else { return nil }
            run = .principalVoice(value)
        case "staff-divide":
            guard empty(element),
                  let value = MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(MusicXMLStaffDivide.init(rawValue:))
            else { return nil }
            run = .staffDivide(value)
        default: return nil
        }
        return .init(kind: .symbol, text: "", runs: [run], horizontalOrigin: .measureBoundary)
    }
    static func note(_ element: MusicXMLWrittenElement) -> MusicXMLPointContent? {
        let run: MusicXMLPointRun
        switch element.name {
        case "dynamics": return .dynamics(element)
        case "other-technical", "other-notation":
            guard element.children.isEmpty, validPlacement(element) else { return nil }
            if element.name == "other-notation" {
                guard ["start", "stop", "single"].contains(MusicXMLLexical.xmlToken(element.attributes["type"]) ?? ""),
                      MusicXMLNumberLevel(element.attributes["number"]).isValid,
                      element.attributes["print-object"] == nil || MusicXMLLexical.yesNo(element.attributes["print-object"]) != nil
                else { return nil }
            }
            return explicitSMuFL(element.attributes["smufl"], text: element.text, origin: .musicalPosition)
        case "harmonic":
            guard let value = MusicXMLHarmonic(element) else { return nil }
            run = .harmonic(value)
        case "arrow":
            guard let value = MusicXMLTechnicalArrow(element) else { return nil }
            run = .technicalArrow(value)
        default: return nil
        }
        return .init(kind: .symbol, text: "", runs: [run], horizontalOrigin: .musicalPosition)
    }
}
