/// A written playing sign. String numbering follows the score author's instrument,
/// independently of keyboard fingering and sounding pitch.
public enum MusicXMLTechnicalSign: Equatable, Sendable {
    case fingernails, snapPizzicato, openString
    /// Canonical positive decimal digits; XML positiveInteger has no machine-word maximum.
    case stringNumber(String)
    case stopped(smuflName: String?)
    case open(smuflName: String?)
    case halfMuted(smuflName: String?)

    static let elementNames: Set<String> = [
        "fingernails", "snap-pizzicato", "open-string", "string", "stopped", "open", "half-muted"
    ]

    init?(_ element: MusicXMLWrittenElement) {
        guard element.children.isEmpty, MusicXMLWrittenSymbol.validPlacement(element) else { return nil }
        if element.name == "string" {
            guard element.attributes["smufl"] == nil,
                  let token = MusicXMLLexical.xmlToken(element.text) else { return nil }
            let digits = token.first == "+" ? token.dropFirst() : token[...]
            guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            let significant = digits.drop(while: { $0 == "0" })
            guard !significant.isEmpty else { return nil }
            self = .stringNumber(String(significant))
            return
        }
        guard MusicXMLWrittenSymbol.empty(element) else { return nil }
        switch element.name {
        case "fingernails", "snap-pizzicato", "open-string":
            guard element.attributes["smufl"] == nil else { return nil }
            self = element.name == "fingernails" ? .fingernails
                : element.name == "snap-pizzicato" ? .snapPizzicato : .openString
        case "stopped", "open", "half-muted":
            let name = MusicXMLWrittenSymbol.glyphName(element.attributes["smufl"])
            guard element.attributes["smufl"] == nil || name != nil else { return nil }
            self = element.name == "stopped" ? .stopped(smuflName: name)
                : element.name == "open" ? .open(smuflName: name) : .halfMuted(smuflName: name)
        default: return nil
        }
    }
}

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
        smuflName = MusicXMLWrittenSymbol.glyphName(element.attributes["smufl"])
        guard element.attributes["smufl"] == nil || smuflName != nil else { return nil }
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
        element.children.isEmpty && element.text.isEmpty
    }
    /// XML Schema smufl-glyph-name is NMTOKEN. Font availability is a native concern.
    static func glyphName(_ raw: String?) -> String? {
        guard let token = MusicXMLLexical.xmlToken(raw), !token.isEmpty,
              token.unicodeScalars.allSatisfy({ scalar in
                  switch scalar.value {
                  case 0x2D...0x2E, 0x30...0x3A, 0x41...0x5A, 0x5F, 0x61...0x7A, 0xB7,
                       0xC0...0xD6, 0xD8...0xF6, 0xF8...0x2FF, 0x300...0x37D,
                       0x37F...0x1FFF, 0x200C...0x200D, 0x203F...0x2040, 0x2070...0x218F,
                       0x2C00...0x2FEF, 0x3001...0xD7FF, 0xF900...0xFDCF, 0xFDF0...0xFFFD,
                       0x10000...0xEFFFF: true
                  default: false
                  }
              }) else { return nil }
        return token
    }

    static func validPlacement(_ element: MusicXMLWrittenElement) -> Bool {
        guard let raw = element.attributes["placement"] else { return true }
        let placement = MusicXMLLexical.xmlToken(raw)
        return placement == "above" || placement == "below"
    }
    static func explicitSMuFL(_ rawName: String?, text: String,
                              origin: MusicXMLPointContent.HorizontalOrigin) -> MusicXMLPointContent? {
        guard let name = glyphName(rawName) else { return nil }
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
        case let name where MusicXMLTechnicalSign.elementNames.contains(name):
            guard let value = MusicXMLTechnicalSign(element) else { return nil }
            run = .technicalSign(value)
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
