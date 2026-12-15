import CoreGraphics
import Foundation
import MusicCore

enum GrandStaffSymbolInk {
    enum Failure: Equatable, Sendable {
        case unavailableGlyph(String)
    }

    static func glyph(_ name: String, attributes: ScoreWrittenStyle,
                      metrics: GrandStaffEngravingMetrics, referenceEmStaffSpaces: Double = 2.88,
                      onFailure: ((Failure) -> Void)? = nil) -> GrandStaffWrittenTextInk? {
        guard let character = PianoNotationSMuFL.character(named: name) else {
            onFailure?(.unavailableGlyph(name))
            return nil
        }
        return GrandStaffWrittenTextInk.measure(character, attributes: attributes,
            musicFont: true, referenceEmStaffSpaces: referenceEmStaffSpaces, metrics: metrics)
    }

    static func canonicalName(_ run: ScoreWrittenPointMark.Run, placement: ScorePlacement? = nil) -> String? {
        switch run {
        case let .symbol(name): name
        case .harmonic: "stringsHarmonic"
        case let .technicalSign(value):
            switch value {
            case .fingernails: "pluckedWithFingernails"
            case .snapPizzicato: placement == .below ? "pluckedSnapPizzicatoBelow" : "pluckedSnapPizzicatoAbove"
            case .openString: "fingering0"
            case let .stringNumber(digits):
                (1...13).contains(Int(digits) ?? 0) ? "guitarString" + digits : nil
            case let .stopped(name): name ?? "brassMuteClosed"
            case let .open(name): name ?? "brassMuteOpen"
            case let .halfMuted(name): name ?? "brassMuteHalfClosed"
            }
        case let .staffDivide(value):
            switch value { case .down: "staffDivideArrowDown"; case .up: "staffDivideArrowUp"; case .upDown: "staffDivideArrowUpDown" }
        case let .principalVoice(value):
            switch (value.role, value.symbol) {
            case (_, .none): nil
            case (.start, .hauptstimme): "analyticsHauptstimme"
            case (.start, .nebenstimme): "analyticsNebenstimme"
            case (.start, .plain): "analyticsStartStimme"
            case (.stop, .plain): "analyticsEndStimme"
            default: nil
            }
        default: nil
        }
    }

    static func stringNumber(_ digits: String, attributes: ScoreWrittenStyle,
                             metrics: GrandStaffEngravingMetrics) -> GrandStaffWrittenTextInk? {
        guard digits.first.map({ ("1"..."9").contains($0) }) == true,
              digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let ratio = metrics.musicFontRatio(attributes.fontSize)
        if ratio == 0 { return .empty }
        let ink = GrandStaffWrittenTextInk.measure(digits, attributes: metrics.wordAttributes(attributes),
            referenceEmStaffSpaces: 0.92, metrics: metrics)
        guard !ink.path.isEmpty, let circle = GrandStaffWrittenTextInk.enclosurePath(.circle,
            bounds: ink.path.boundingBoxOfPath.insetBy(dx: -0.18 * ratio, dy: -0.18 * ratio)) else { return nil }
        let path = CGMutablePath()
        path.addPath(ink.path)
        let width = metrics.lineWidth(.enclosure, fallback: 0.065 * ratio)
        if width > 0, GrandStaffStaffGeometry.Dimensions.canRepresent([width]) {
            path.addPath(circle.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 2))
        }
        return GrandStaffWrittenTextInk.scaled(path, advance: path.boundingBoxOfPath.width, by: 1)
    }

    static func arrow(_ value: ScoreTechnicalArrow, attributes: ScoreWrittenStyle,
                      metrics: GrandStaffEngravingMetrics,
                      onFailure: ((Failure) -> Void)? = nil) -> GrandStaffWrittenTextInk? {
        let scale = metrics.musicFontRatio(attributes.fontSize)
        guard scale.isFinite, scale >= 0,
              GrandStaffStaffGeometry.Dimensions.canRepresent([metrics.stemThickness]) else { return nil }
        var style = attributes
        style.fontSize = nil
        let shapingMetrics = metrics.withMusicSizeRatio(1)
        func glyph(_ name: String) -> CGPath? {
            guard let ink = Self.glyph(name, attributes: style, metrics: shapingMetrics,
                onFailure: onFailure) else { return nil }
            return ink.path.isEmpty ? nil : ink.path
        }
        if let name = value.smuflName {
            guard let path = glyph(name) else { return nil }
            return GrandStaffWrittenTextInk.scaled(path, advance: path.boundingBoxOfPath.width, by: scale)
        }
        guard let full = glyph("arrowBlackRight"), let open = glyph("arrowOpenRight"),
              let blackHead = glyph("arrowheadBlackRight"), let whiteHead = glyph("arrowheadWhiteRight"),
              let openHead = glyph("arrowheadOpenRight") else { return nil }
        let fullBox = full.boundingBoxOfPath, headBox = blackHead.boundingBoxOfPath
        let headWidth = headBox.width, headHeight = headBox.height
        let stroke = metrics.stemThickness * 0.65
        func transformed(_ path: CGPath, angle: Double = 0, x: Double = 0, y: Double = 0) -> CGPath {
            var transform = CGAffineTransform(rotationAngle: angle)
            transform.tx = x; transform.ty = y
            return path.copy(using: &transform)!
        }
        func centered(_ path: CGPath) -> CGPath {
            let box = path.boundingBoxOfPath
            return transformed(path, x: -box.midX, y: -box.midY)
        }
        func strokePath(_ path: CGPath) -> CGPath {
            stroke > 0 ? path.copy(strokingWithWidth: stroke, lineCap: .butt, lineJoin: .miter, miterLimit: 4)
                : CGMutablePath()
        }
        func body(_ appearance: ScoreTechnicalArrow.Style, twoHeads: Bool, headOnly: Bool) -> CGPath {
            let length = appearance == .single
                ? open.boundingBoxOfPath.width + (twoHeads ? openHead.boundingBoxOfPath.width : 0)
                : fullBox.width + (twoHeads ? headWidth : 0)
            let left = -length / 2, right = length / 2
            let leftNeck = twoHeads ? left + headWidth : left, rightNeck = right - headWidth
            let path = CGMutablePath()
            let head = appearance == .hollow ? whiteHead
                : appearance == .single || appearance == .double ? openHead : blackHead
            func appendHead(at tip: Double, reversed: Bool) {
                let box = head.boundingBoxOfPath
                let aligned = transformed(head, x: -box.maxX, y: -box.midY)
                path.addPath(transformed(aligned, angle: reversed ? .pi : 0, x: tip))
            }
            if headOnly {
                appendHead(at: twoHeads ? right : 0, reversed: false)
                if twoHeads { appendHead(at: left, reversed: true) }
                return centered(path)
            }
            if appearance == .single && !twoHeads { return centered(open) }
            if appearance == .filled || appearance == .hollow {
                let halfShaft = headHeight * 0.22
                path.move(to: .init(x: leftNeck, y: -halfShaft))
                path.addLine(to: .init(x: rightNeck, y: -halfShaft))
                path.addLine(to: .init(x: rightNeck, y: -headHeight / 2))
                path.addLine(to: .init(x: right, y: 0))
                path.addLine(to: .init(x: rightNeck, y: headHeight / 2))
                path.addLine(to: .init(x: rightNeck, y: halfShaft))
                path.addLine(to: .init(x: leftNeck, y: halfShaft))
                if twoHeads {
                    path.addLine(to: .init(x: leftNeck, y: headHeight / 2))
                    path.addLine(to: .init(x: left, y: 0))
                    path.addLine(to: .init(x: leftNeck, y: -headHeight / 2))
                }
                path.closeSubpath()
                return appearance == .filled ? path : strokePath(path)
            }
            if appearance == .double {
                let spread = headHeight * 0.16
                let neckOffset = headWidth * spread / (headHeight / 2)
                for y in [-spread, spread] {
                    path.move(to: .init(x: twoHeads ? left + neckOffset : left, y: y))
                    path.addLine(to: .init(x: right - neckOffset, y: y))
                }
                for (tip, reverse) in twoHeads ? [(right, false), (left, true)] : [(right, false)] {
                    let base = tip + (reverse ? headWidth : -headWidth)
                    path.move(to: .init(x: base, y: headHeight / 2))
                    path.addLine(to: .init(x: tip, y: 0))
                    path.addLine(to: .init(x: base, y: -headHeight / 2))
                }
                return strokePath(path)
            }
            appendHead(at: right, reversed: false)
            if twoHeads { appendHead(at: left, reversed: true) }
            let shaft = CGMutablePath()
            shaft.move(to: .init(x: left, y: 0))
            shaft.addLine(to: .init(x: right, y: 0))
            path.addPath(strokePath(shaft))
            return path
        }
        let path: CGPath
        switch value.shape {
        case let .circular(rotation):
            let radius = fullBox.width / 2
            let clockwise = rotation == .clockwise
            let start = clockwise ? Double.pi / 4 : 3 * Double.pi / 4
            let end = clockwise ? 3 * Double.pi / 4 : Double.pi / 4
            let curve = CGMutablePath()
            curve.addArc(center: .zero, radius: radius, startAngle: start, endAngle: end, clockwise: clockwise)
            let result = CGMutablePath()
            result.addPath(strokePath(curve))
            var resize = CGAffineTransform(scaleX: 0.55, y: 0.55)
            let head = blackHead.copy(using: &resize)!
            let box = head.boundingBoxOfPath
            let tipAligned = transformed(head, x: -box.maxX, y: -box.midY)
            result.addPath(transformed(tipAligned, angle: end + (clockwise ? -.pi / 2 : .pi / 2),
                x: radius * cos(end), y: radius * sin(end)))
            path = result
        case let .linear(direction, declaredStyle, headOnly):
            guard let (angle, twoHeads) = axis(direction) else { return nil }
            let appearance = declaredStyle ?? .single
            guard appearance != .other, appearance != .combined || twoHeads else { return nil }
            let result: CGPath
            if appearance == .paired || appearance == .combined {
                let single = body(.single, twoHeads: appearance == .paired && twoHeads, headOnly: headOnly)
                let distance = single.boundingBoxOfPath.height + stroke * 2
                let pair = CGMutablePath()
                pair.addPath(transformed(single, y: distance / 2))
                pair.addPath(transformed(single, angle: appearance == .combined ? .pi : 0, y: -distance / 2))
                result = pair
            } else {
                result = body(appearance, twoHeads: twoHeads, headOnly: headOnly)
            }
            path = transformed(result, angle: angle)
        }
        return GrandStaffWrittenTextInk.scaled(path, advance: path.boundingBoxOfPath.width, by: scale)
    }

    private static func axis(_ direction: ScoreTechnicalArrow.Direction) -> (Double, Bool)? {
        switch direction {
        case .right: (0, false); case .left: (.pi, false)
        case .up: (.pi / 2, false); case .down: (-.pi / 2, false)
        case .northeast: (.pi / 4, false); case .northwest: (3 * .pi / 4, false)
        case .southeast: (-.pi / 4, false); case .southwest: (-3 * .pi / 4, false)
        case .leftRight: (0, true); case .upDown: (.pi / 2, true)
        case .northwestSoutheast: (-.pi / 4, true); case .northeastSouthwest: (.pi / 4, true)
        case .other: nil
        }
    }
}
