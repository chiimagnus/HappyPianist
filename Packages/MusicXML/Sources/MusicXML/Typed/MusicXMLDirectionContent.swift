import Foundation

public struct MusicXMLBeatUnit: Equatable, Sendable {
    public let noteType: MusicXMLNoteType
    public let dotCount: Int
    public init(noteType: MusicXMLNoteType, dotCount: Int = 0) {
        self.noteType = noteType; self.dotCount = dotCount
    }
}

public enum MusicXMLOctaveDirection: String, Sendable { case up, down }

public enum MusicXMLPointRun: Equatable, Sendable {
    case text(String, style: MusicXMLStyle = .init())
    case dynamic(String)
    case beat(MusicXMLBeatUnit)
    case rhythm(MusicXMLMetronomeRhythm)
    case metronomeArrow(isLeading: Bool)
    case symbol(String)
    case image(MusicXMLImage)
    case harmonic(MusicXMLHarmonic)
    case technicalArrow(MusicXMLTechnicalArrow)
    case technicalSign(MusicXMLTechnicalSign)
    case principalVoice(MusicXMLPrincipalVoice)
    case staffDivide(MusicXMLStaffDivide)
    case octaveShift(size: Int, direction: MusicXMLOctaveDirection, continuation: Bool)
    case fermata
}

public struct MusicXMLPointContent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text, rehearsal, dynamic, tempo, symbol, pedalStart, pedalStop, pedalChange
    }
    public enum HorizontalOrigin: Equatable, Sendable {
        case measureBoundary, musicalPosition
    }
    public let kind: Kind
    public let text: String?
    public let runs: [MusicXMLPointRun]
    /// The element's reference for default-x, before applying relative offsets.
    public let horizontalOrigin: HorizontalOrigin
    public init(kind: Kind, text: String?, runs: [MusicXMLPointRun],
                horizontalOrigin: HorizontalOrigin? = nil) {
        self.kind = kind; self.text = text; self.runs = runs
        self.horizontalOrigin = horizontalOrigin ?? (kind == .dynamic ? .musicalPosition : .measureBoundary)
    }
}

extension MusicXMLPointContent {
    private static let dynamicTokens = Set(
        "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init)
    )

    /// Both MusicXML attachment sites share the same letters and other-text type.
    static func dynamics(_ element: MusicXMLWrittenElement) -> Self? {
        var label = ""
        var runs: [MusicXMLPointRun] = []
        for child in element.children {
            if dynamicTokens.contains(child.name) {
                label += child.name
                runs.append(.dynamic(child.name))
                continue
            }
            guard child.name == "other-dynamics" else { continue }
            label += child.text
            if let raw = child.attributes["smufl"] {
                guard let name = MusicXMLWrittenSymbol.glyphName(raw) else { return nil }
                runs.append(.symbol(name))
            } else if !child.text.isEmpty {
                // other-text extends xs:string; surrounding spaces belong to the text.
                runs.append(.text(child.text))
            }
        }
        return .init(kind: .dynamic, text: label, runs: runs, horizontalOrigin: .musicalPosition)
    }
}

public struct MusicXMLDirectionLineContent: Equatable, Sendable {
    public enum Family: String, Hashable, Sendable {
        case pedal, octaveShift = "octave-shift", bracket, dashes
    }
    public enum Role: Equatable, Sendable { case start, continuation, stop }
    public enum PedalAction: String, Sendable {
        case start, sostenuto, resume, change, continuation = "continue", stop, discontinue
    }
    public enum LineEnd: String, Sendable { case up, down, both, arrow, none }
    public enum LineDeclaration: Equatable, Sendable { case yes, no, unsupported }
    public let family: Family
    public let role: Role?
    public let number: Int?
    public let style: MusicXMLLineStyle
    public let pedalAction: PedalAction?
    public let octaveDirection: MusicXMLOctaveDirection?
    public let octaveSize: Int?
    public let line: LineDeclaration?
    public let lineEnd: LineEnd?
    public let endLength: Double?
    public let isVisible: Bool
    public var printsLine: Bool? {
        switch line {
        case .yes: true
        case .no: false
        case .unsupported: role == .start ? false : true
        case nil: role == .start ? false : nil
        }
    }

    public init(family: Family, role: Role?, number: Int? = 1, style: MusicXMLLineStyle = .init(),
                pedalAction: PedalAction? = nil, octaveDirection: MusicXMLOctaveDirection? = nil,
                octaveSize: Int? = nil, line: LineDeclaration? = nil,
                lineEnd: LineEnd? = nil, endLength: Double? = nil, isVisible: Bool = true) {
        self.family = family; self.role = role; self.number = number; self.style = style
        self.pedalAction = pedalAction; self.octaveDirection = octaveDirection; self.octaveSize = octaveSize
        self.line = line; self.lineEnd = lineEnd; self.endLength = endLength; self.isVisible = isVisible
    }

    init?(element: MusicXMLWrittenElement) {
        guard let family = Family(rawValue: element.name) else { return nil }
        let role: Role?
        switch (family, MusicXMLLexical.xmlToken(element.attributes["type"])) {
        case (.pedal, "start"), (.pedal, "sostenuto"), (.pedal, "resume"),
             (.octaveShift, "up"), (.octaveShift, "down"), (.bracket, "start"), (.dashes, "start"):
            role = .start
        case (.pedal, "discontinue"), (_, "stop"): role = .stop
        case (.pedal, "change"), (_, "continue"): role = .continuation
        default: role = nil
        }
        let line: LineDeclaration? = MusicXMLLexical.xmlToken(element.attributes["line"]).map {
            switch $0 { case "yes": .yes; case "no": .no; default: .unsupported }
        }
        let style = MusicXMLLineStyle(attributes: element.attributes)
        self.init(family: family, role: role,
            number: element.attributes["number"].map { Int(MusicXMLLexical.xmlToken($0) ?? "") } ?? 1,
            style: style,
            pedalAction: MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(PedalAction.init(rawValue:)),
            octaveDirection: MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(MusicXMLOctaveDirection.init(rawValue:)),
            octaveSize: Int(MusicXMLLexical.xmlToken(element.attributes["size"]) ?? "8"),
            line: line, lineEnd: MusicXMLLexical.xmlToken(element.attributes["line-end"]).flatMap(LineEnd.init(rawValue:)),
            endLength: MusicXMLLexical.tenths(element.attributes["end-length"]),
            isVisible: MusicXMLLexical.yesNo(element.attributes["print-object"]) != false)
    }
}

public struct MusicXMLResolvedPointDirection: Equatable, Sendable {
    public let declaration: MusicXMLWrittenDirection
    public let point: MusicXMLPointContent
    public let placement: MusicXMLPlacement?
}

private struct MusicXMLPointEndpointKey: Hashable {
    let source: MusicXMLDirectionLineEndpoint.SourceKey
    let tick: Int
}

extension MusicXMLScore {
    /// Written point symbols use their associated line's current visit, independently of playback controllers.
    public func resolvedPointDirections(linePairing: MusicXMLDirectionLinePairing) -> [MusicXMLResolvedPointDirection] {
        var pedalLines = Set<MusicXMLPointEndpointKey>()
        var octaves: [MusicXMLPointEndpointKey: MusicXMLDirectionContent.OctaveContinuation] = [:]
        for span in linePairing.performedSpans {
            guard let start = span.endpoints.first, start.family == .octaveShift,
                  let direction = start.content.octaveDirection, let size = start.content.octaveSize,
                  [8, 15, 22].contains(size) else { continue }
            let continuation = MusicXMLDirectionContent.OctaveContinuation(direction: direction, size: size,
                placement: start.hasPlacement ? start.placement : (direction == .up ? .below : .above))
            for endpoint in span.endpoints where endpoint.role == .continuation {
                octaves[.init(source: endpoint.sourceKey, tick: endpoint.tick)] = continuation
            }
        }
        for span in linePairing.performedSpans where span.endpoints.first?.family == .pedal {
            var drawsLine = false
            for endpoint in span.endpoints {
                drawsLine = endpoint.content.line.map { $0 == .yes } ?? drawsLine
                if drawsLine { pedalLines.insert(.init(source: endpoint.sourceKey, tick: endpoint.tick)) }
            }
        }
        return writtenDirections.compactMap { declaration -> MusicXMLResolvedPointDirection? in
            let key = MusicXMLPointEndpointKey(source: .init(direction: declaration.sourceID,
                elementOrdinal: declaration.sourceElementOrdinal), tick: declaration.tick)
            let drawsLine = declaration.content.line?.line.map { $0 == .yes } ?? pedalLines.contains(key)
            guard let declaredPoint = declaration.content.resolvedPoint(pedalLine: drawsLine, octaveContinuation: octaves[key])
            else { return nil }
            let runs = declaredPoint.runs.map { run -> MusicXMLPointRun in
                if case let .image(image) = run { return .image(image.resolving(source?.imageResources ?? [:])) }
                return run
            }
            let point = MusicXMLPointContent(kind: declaredPoint.kind, text: declaredPoint.text,
                runs: runs, horizontalOrigin: declaredPoint.horizontalOrigin)
            return .init(declaration: declaration, point: point,
                placement: declaration.content.resolvedPlacement(octaveContinuation: octaves[key]))
        }.sorted {
            let a = $0.declaration, b = $1.declaration
            if a.tick != b.tick { return a.tick < b.tick }
            if a.performedID == b.performedID { return a.sourceElementOrdinal < b.sourceElementOrdinal }
            return a.id < b.id
        }
    }
}

/// A typed direction declaration; source association supplies only the paired continuation context.
public struct MusicXMLDirectionContent: Equatable, Sendable {
    public struct OctaveContinuation: Equatable, Sendable {
        public let direction: MusicXMLOctaveDirection
        public let size: Int
        public let placement: MusicXMLPlacement?
        public init(direction: MusicXMLOctaveDirection, size: Int, placement: MusicXMLPlacement? = nil) {
            self.direction = direction; self.size = size; self.placement = placement
        }
    }
    public enum Payload: Equatable, Sendable {
        case point(MusicXMLPointContent)
        case octaveShift(direction: MusicXMLOctaveDirection?, size: Int?, continuation: Bool)
        case pedal(action: MusicXMLDirectionLineContent.PedalAction?, sign: Bool?, abbreviated: Bool)
        case unsupported(String)
    }
    public let payload: Payload
    public let line: MusicXMLDirectionLineContent?
    public let style: MusicXMLStyle
    public let isVisible: Bool
    public let placement: MusicXMLPlacement?
    /// An unsupported explicit placement must not acquire an absent-only octave default.
    public let hasPlacement: Bool

    public init(payload: Payload, line: MusicXMLDirectionLineContent? = nil,
                style: MusicXMLStyle = .init(), isVisible: Bool = true,
                placement: MusicXMLPlacement? = nil, hasPlacement: Bool = false) {
        self.payload = payload; self.line = line; self.style = style; self.isVisible = isVisible
        self.placement = placement; self.hasPlacement = hasPlacement || placement != nil
    }

    init(element: MusicXMLWrittenElement, directionAttributes: [String: String],
         inheritedStyle: [String: String] = [:]) {
        var attributes = element.name == "image" ? element.attributes
            : inheritedStyle.merging(element.attributes) { _, explicit in explicit }
        if element.name == "rehearsal", attributes["enclosure"] == nil { attributes["enclosure"] = "square" }
        if element.name == "octave-shift", attributes["halign"] == nil { attributes["halign"] = "left" }
        self.init(payload: Self.decode(element), line: .init(element: element),
            style: .init(attributes: attributes), isVisible: MusicXMLLexical.yesNo(element.attributes["print-object"]) != false,
            placement: MusicXMLLexical.xmlToken(directionAttributes["placement"]).flatMap(MusicXMLPlacement.init(rawValue:)),
            hasPlacement: directionAttributes["placement"] != nil)
    }

    public func resolvedPlacement(octaveContinuation: OctaveContinuation? = nil) -> MusicXMLPlacement? {
        if hasPlacement { return placement }
        if let octaveContinuation { return octaveContinuation.placement }
        if case let .octaveShift(direction, _, _) = payload { return direction == .up ? .below : .above }
        return nil
    }

    public func resolvedPoint(pedalLine: Bool = false, octaveContinuation: OctaveContinuation? = nil) -> MusicXMLPointContent? {
        guard isVisible else { return nil }
        switch payload {
        case let .point(point): return point
        case let .octaveShift(declaredDirection, declaredSize, continues):
            let direction = continues ? octaveContinuation?.direction : declaredDirection
            let size = continues ? octaveContinuation?.size : declaredSize
            guard let direction, let size else { return nil }
            let name: String?
            switch (direction, size, continues) {
            case (_, 8, true): name = "ottava"
            case (_, 15, true): name = "quindicesima"
            case (_, 22, true): name = "ventiduesima"
            case (.down, 8, false): name = "ottavaAlta"
            case (.up, 8, false): name = "ottavaBassaVb"
            case (.down, 15, false): name = "quindicesimaAlta"
            case (.up, 15, false): name = "quindicesimaBassaMb"
            case (.down, 22, false): name = "ventiduesimaAlta"
            case (.up, 22, false): name = "ventiduesimaBassaMb"
            default: name = nil
            }
            guard let name else { return nil }
            return .init(kind: .symbol, text: name,
                runs: [.octaveShift(size: size, direction: direction, continuation: continues)])
        case let .pedal(action, explicitSign, abbreviated):
            let hasLine: Bool
            switch line?.line {
            case .yes: hasLine = true
            case .no, .unsupported: hasLine = false
            case nil: hasLine = pedalLine
            }
            guard explicitSign ?? !hasLine, !(hasLine && action == .change) else { return nil }
            switch action {
            case .start: return .init(kind: .pedalStart, text: nil,
                runs: [.symbol(abbreviated ? "keyboardPedalP" : "keyboardPedalPed")])
            case .sostenuto: return .init(kind: .pedalStart, text: nil,
                runs: [.symbol(abbreviated ? "keyboardPedalS" : "keyboardPedalSost")])
            case .stop: return .init(kind: .pedalStop, text: nil, runs: [.symbol("keyboardPedalUp")])
            case .change: return .init(kind: .pedalChange, text: nil,
                runs: [.symbol("keyboardPedalUp"), .text(" "), .symbol("keyboardPedalPed")])
            default: return nil
            }
        case .unsupported: return nil
        }
    }

    static let inheritableStyle = Set(
        "font-family font-size font-style font-weight color justify halign valign underline overline line-through rotation letter-spacing line-height enclosure xml:lang dir xml:space".split(separator: " ").map(String.init)
    )

    private static func decode(_ element: MusicXMLWrittenElement) -> Payload {
        let text = MusicXMLLexical.xmlToken(element.attributes["xml:space"]) == "preserve" ? element.text
            : element.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element.name {
        case "image":
            return .point(.init(kind: .symbol, text: nil, runs: [.image(.init(element: element))], horizontalOrigin: .musicalPosition))
        case "words", "rehearsal", "other-direction":
            if element.name == "other-direction", element.attributes["smufl"] != nil {
                guard element.children.isEmpty,
                      element.attributes["print-object"] == nil || MusicXMLLexical.yesNo(element.attributes["print-object"]) != nil
                else { return .unsupported(element.name) }
                return MusicXMLWrittenSymbol.explicitSMuFL(element.attributes["smufl"], text: element.text,
                    origin: .measureBoundary).map(Payload.point) ?? .unsupported(element.name)
            }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .unsupported(element.name) }
            return .point(.init(kind: element.name == "rehearsal" ? .rehearsal : .text,
                text: text, runs: [.text(text)]))
        case "dynamics":
            guard let point = MusicXMLPointContent.dynamics(element), !point.runs.isEmpty else { return .unsupported(element.name) }
            return .point(point)
        case "metronome": return MusicXMLMetronomeContent.decode(element).map(Payload.point) ?? .unsupported(element.name)
        case "segno", "coda":
            let name = MusicXMLLexical.xmlToken(element.attributes["smufl"]) ?? element.name
            guard name.hasPrefix(element.name) else { return .unsupported(element.name) }
            return .point(.init(kind: .symbol, text: name, runs: [.symbol(name)], horizontalOrigin: .musicalPosition))
        case "eyeglasses", "principal-voice", "staff-divide":
            guard let point = MusicXMLWrittenSymbol.direction(element) else { return .unsupported(element.name) }
            return .point(point)
        case "symbol":
            guard let name = MusicXMLWrittenSymbol.glyphName(element.text) else { return .unsupported(element.name) }
            return .point(.init(kind: .symbol, text: name, runs: [.symbol(name)], horizontalOrigin: .musicalPosition))
        case "octave-shift":
            return .octaveShift(direction: MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(MusicXMLOctaveDirection.init(rawValue:)),
                size: Int(MusicXMLLexical.xmlToken(element.attributes["size"]) ?? "8"), continuation: MusicXMLLexical.xmlToken(element.attributes["type"]) == "continue")
        case "pedal":
            let sign = MusicXMLLexical.yesNo(element.attributes["sign"])
            let abbreviated = MusicXMLLexical.yesNo(element.attributes["abbreviated"])
            guard element.attributes["sign"] == nil || sign != nil,
                  element.attributes["abbreviated"] == nil || abbreviated != nil else { return .unsupported(element.name) }
            return .pedal(action: MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(MusicXMLDirectionLineContent.PedalAction.init(rawValue:)),
                sign: sign, abbreviated: abbreviated == true)
        default: return .unsupported(element.name)
        }
    }

}
