import Foundation
import MusicCore
import SwiftUI

/// Compound chord/figure typography, measured once and consumed by the ordinary point renderer.
struct GrandStaffHarmonicInk: Equatable {
    struct Anchor: Equatable {
        let originX: Double
        let musicalX: Double
        let noteRightX: Double
    }
    struct Component: Equatable {
        var path: Path
        var x: Double
        var y: Double
        let style: ScoreWrittenStyle
        let group: Int
        let figure: Int?
    }
    struct Group: Equatable {
        var x: Double
        var y: Double
        let style: ScoreWrittenStyle
        let alignment: CGPoint
    }
    struct Row: Equatable {
        let index: Int
        let bounds: GrandStaffGlyphBounds
        let baseline: Double
    }

    let components: [Component]
    let groups: [Group]
    let figureBaselines: [Double]
    let alignment: CGPoint
    let scale: Double
    let defaultARGB: UInt32?
    let separatorArrangement: ScoreHarmony.Arrangement?

    static func make(source: ScoreWrittenPointMark, metrics: GrandStaffEngravingMetrics,
                     dimensions: GrandStaffStaffGeometry.Dimensions) -> GrandStaffPointInk? {
        guard source.runs.count == 1, dimensions.inkScale > 0 else { return nil }
        var builder = Builder(attributes: source.style, metrics: metrics)
        let separatorArrangement: ScoreHarmony.Arrangement?
        switch source.runs[0] {
        case let .harmony(harmony):
            guard harmony.isPrintObjectVisible != false, !harmony.hasUnsupportedVisibility,
                  harmony.isPositionResolved else { return nil }
            builder.harmony(harmony)
            separatorArrangement = harmony.arrangement ?? .vertical
        case let .figuredBass(figures):
            guard !figures.hasUnsupportedVisibility, figures.issue == nil else { return nil }
            if figures.isPrintObjectVisible == false,
               figures.isPrintSpacingPreserved == false || figures.hasUnsupportedPrintSpacing { return nil }
            builder.figures(figures)
            separatorArrangement = nil
        default: return nil
        }
        guard !builder.components.isEmpty || !builder.figureBaselines.isEmpty else { return nil }
        let baseBounds = builder.bounds()
        let box = baseBounds.isNull ? CGRect(x: -0.3, y: -0.4, width: 0.6, height: 0.8) : baseBounds
        let isHarmony: Bool
        if case .harmony = source.runs[0] { isHarmony = true } else { isHarmony = false }
        let x: Double = switch source.style.horizontalAlignment {
        case .left: box.minX; case .right: box.maxX; case .center: box.midX
        default: isHarmony ? box.minX : box.midX
        }
        let y: Double = switch source.style.verticalAlignment {
        case .top: box.maxY; case .bottom: box.minY; case .baseline: 0
        default: box.midY
        }
        let result = Self(components: builder.components, groups: builder.groups,
            figureBaselines: builder.figureBaselines, alignment: .init(x: x, y: y),
            scale: dimensions.globalInk(metrics.editorialScale(source.editorial)), defaultARGB: source.style.color,
            separatorArrangement: separatorArrangement)
        return result.resolve(source: source, metrics: metrics)
    }

    /// Child default coordinates refer to the musical column and staff top.
    /// The already chosen parent baseline remains stable when a child is moved.
    func resolve(source: ScoreWrittenPointMark, metrics: GrandStaffEngravingMetrics,
                 anchor: Anchor? = nil, staffTopY: Double? = nil,
                 baseline: Double? = nil) -> GrandStaffPointInk? {
        let musicalX = anchor.map { $0.musicalX - $0.originX }
        var colored: [GrandStaffPointInk.ColoredRun] = []
        var rowBaselines: [Int: Double] = [:]
        var rowBounds: [Int: CGRect] = [:]
        var groupBounds: [Int: CGRect] = [:]
        let combined = CGMutablePath()
        func offset(_ style: ScoreWrittenStyle, automatic: CGPoint) -> CGPoint {
            guard let p = GrandStaffWrittenPosition(style) else { return automatic }
            let x = musicalX.map { p.x(automatic: automatic.x, origin: $0) }
                ?? (automatic.x + (p.relativeX ?? 0))
            let y = staffTopY.map { p.y(automatic: automatic.y, origin: $0) }
                ?? (automatic.y + (p.relativeY ?? 0))
            return .init(x: x, y: y)
        }
        for component in components {
            let group = groups[component.group]
            let groupPoint = offset(group.style, automatic: .init(
                x: (group.x - alignment.x) * scale, y: (group.y - alignment.y) * scale))
            var point = offset(component.style, automatic: .init(
                x: groupPoint.x + (component.x - group.alignment.x) * scale,
                y: groupPoint.y + (component.y - group.alignment.y) * scale))
            if musicalX != nil, component.style.position.defaultX != nil {
                point.x -= component.path.boundingRect.minX * scale
            }
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([point.x, point.y, scale]) else { return nil }
            let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: point.x, ty: point.y)
            let path = component.path.applying(transform)
            let box = path.boundingRect
            guard GrandStaffStaffGeometry.Dimensions.canRepresent([box.minX, box.maxX, box.minY, box.maxY]) else { return nil }
            if !path.isEmpty {
                combined.addPath(path.cgPath)
                colored.append(.init(path: path, argb: component.style.color ?? defaultARGB))
                groupBounds[component.group] = (groupBounds[component.group] ?? .null).union(box)
            }
            if let figure = component.figure, !path.isEmpty {
                if rowBaselines[figure] == nil { rowBaselines[figure] = point.y }
                rowBounds[figure] = (rowBounds[figure] ?? .null).union(box)
            }
        }
        if let arrangement = separatorArrangement, groups.count > 1 {
            for index in 1..<groups.count {
                guard let a = groupBounds[index - 1], let b = groupBounds[index] else { continue }
                let start: CGPoint, end: CGPoint
                if arrangement == .vertical {
                    let y = (a.minY + b.maxY) / 2
                    start = .init(x: min(a.minX, b.minX), y: y)
                    end = .init(x: max(a.maxX, b.maxX), y: y)
                } else {
                    let x = (a.maxX + b.minX) / 2, y = (a.midY + b.midY) / 2
                    start = .init(x: x - 0.18 * scale, y: y - 0.45 * scale)
                    end = .init(x: x + 0.18 * scale, y: y + 0.45 * scale)
                }
                guard GrandStaffStaffGeometry.Dimensions.canRepresent([start.x, start.y, end.x, end.y, end.x - start.x, end.y - start.y]) else { return nil }
                let line = CGMutablePath(); line.move(to: start); line.addLine(to: end)
                let path = line.copy(strokingWithWidth: 0.06 * scale, lineCap: .butt, lineJoin: .round, miterLimit: 2)
                combined.addPath(path)
                colored.append(.init(path: Path(path), argb: defaultARGB))
            }
        }
        let rows = figureBaselines.enumerated().map { index, y -> Row in
            let base = rowBaselines[index] ?? (y - alignment.y) * scale
            let box = rowBounds[index] ?? CGRect(x: -0.15 * scale, y: base, width: 0.3 * scale, height: 0.8 * scale)
            return .init(index: index,
                bounds: .init(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY), baseline: base)
        }
        if !combined.isEmpty {
            let editorial = metrics.editorialEnclosurePath(bounds: combined.boundingBoxOfPath, editorial: source.editorial)
            if !editorial.isEmpty {
                combined.addPath(editorial.cgPath)
                colored.append(.init(path: editorial, argb: defaultARGB))
            }
        }
        var box = combined.isEmpty ? CGRect.null : combined.boundingBoxOfPath
        for row in rows {
            box = box.union(.init(x: row.bounds.minX, y: row.bounds.minY, width: row.bounds.width, height: row.bounds.height))
        }
        guard !box.isNull, GrandStaffStaffGeometry.Dimensions.canRepresent([box.minX, box.minY, box.maxX, box.maxY]) else { return nil }
        let visible: Bool
        if case let .figuredBass(figures) = source.runs.first { visible = figures.isPrintObjectVisible != false }
        else { visible = true }
        return .init(source: source, path: visible ? Path(combined) : Path(),
            bounds: .init(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY),
            coloredRuns: visible ? colored : [], harmonicGeometry: self, harmonicRows: rows, harmonicBaseline: baseline, harmonicAnchor: anchor)
    }

    private struct Builder {
        let attributes: ScoreWrittenStyle
        let metrics: GrandStaffEngravingMetrics
        var components: [Component] = []
        var groups: [Group] = []
        var figureBaselines: [Double] = []

        func appearance(_ local: ScoreWrittenStyle) -> ScoreWrittenStyle {
            var result = attributes.merging(local)
            result.position = .init()
            result.horizontalAlignment = nil
            result.verticalAlignment = nil
            result.declaredFields.subtract([.defaultX, .defaultY, .relativeX, .relativeY, .horizontalAlignment, .verticalAlignment])
            return result
        }
        @discardableResult
        mutating func text(_ text: String, style: ScoreWrittenStyle = .init(), x: Double, y: Double,
                           group: Int, figure: Int? = nil, em: Double = 1.15, music: Bool = false) -> Double {
            let ink = GrandStaffWrittenTextInk.measure(text, attributes: appearance(style),
                musicFont: music, referenceEmStaffSpaces: em, metrics: metrics)
            if !ink.path.isEmpty {
                components.append(.init(path: Path(ink.path), x: x, y: y, style: style, group: group, figure: figure))
            }
            return ink.advance
        }
        mutating func stroke(_ a: CGPoint, _ b: CGPoint, group: Int, figure: Int? = nil,
                             style: ScoreWrittenStyle = .init()) {
            let path = CGMutablePath(); path.move(to: a); path.addLine(to: b)
            let outline = path.copy(strokingWithWidth: 0.06,
                lineCap: .butt, lineJoin: .round, miterLimit: 2)
            components.append(.init(path: Path(outline), x: 0, y: 0, style: style, group: group, figure: figure))
        }
        func bounds(group: Int? = nil, since: Int = 0) -> CGRect {
            components.dropFirst(since).filter { group == nil || $0.group == group }.reduce(CGRect.null) { total, part in
                let g = groups[part.group]
                return total.union(part.path.boundingRect.offsetBy(dx: part.x + g.x - g.alignment.x,
                    dy: part.y + g.y - g.alignment.y))
            }
        }
        mutating func alteration(_ value: Double?, style: ScoreWrittenStyle, x: Double, y: Double,
                                 group: Int, figure: Int? = nil, showNatural: Bool = false) -> Double {
            guard let value, value.isFinite, value != 0 || showNatural else { return 0 }
            let kind: ScoreAccidentalKind? = switch value {
            case -3: .tripleFlat; case -2: .doubleFlat; case -1.5: .threeQuarterFlat
            case -1: .flat; case -0.5: .quarterFlat; case 0: .natural
            case 0.5: .quarterSharp; case 1: .sharp; case 1.5: .threeQuarterSharp
            case 2: .doubleSharp; case 3: .tripleSharp
            default: nil
            }
            if let glyph = kind?.glyphToken {
                return text(glyph.glyph, style: style, x: x, y: y, group: group, figure: figure, em: 2.15, music: true)
            }
            return text(String(format: "%+g", value), style: style, x: x, y: y, group: group, figure: figure, em: 0.8)
        }
        mutating func pitch(_ value: ScoreHarmony.Pitch, x: Double, y: Double, group: Int,
                            suppressDefault: Bool = false) -> Double {
            var pen = x
            let altered = value.alteration
            let visible = altered?.isPrintObjectVisible != false && altered?.hasUnsupportedDeclaration != true
            if visible, altered?.location == .left {
                pen += alteration(altered?.semitones, style: altered?.style ?? .init(), x: pen, y: y, group: group)
            }
            pen += text(value.text ?? (suppressDefault ? "" : value.step?.rawValue ?? ""), style: value.style,
                x: pen, y: y, group: group, em: 1.4)
            if visible, altered?.location != .left {
                pen += alteration(altered?.semitones, style: altered?.style ?? .init(), x: pen, y: y, group: group)
            }
            return pen - x
        }
        mutating func numeral(_ value: ScoreHarmony.Numeral, kind: ScoreHarmony.Kind, x: Double,
                              y: Double, group: Int, suppressDefault: Bool) -> Double {
            var pen = x
            if let key = value.key, key.isPrintObjectVisible != false, !key.hasUnsupportedDeclaration,
               let fifths = key.fifths, let mode = key.mode {
                pen += text(keyLabel(fifths: fifths, mode: mode) + ": ", style: value.style, x: pen, y: y, group: group, em: 1.1)
            }
            let altered = value.alteration
            let visible = altered?.isPrintObjectVisible != false && altered?.hasUnsupportedDeclaration != true
            if visible, altered?.location != .right {
                pen += alteration(altered?.semitones, style: altered?.style ?? .init(), x: pen, y: y, group: group)
            }
            let roman = value.value.flatMap { (1...7).contains($0) ? ["I","II","III","IV","V","VI","VII"][$0 - 1] : nil } ?? ""
            let minor = [ScoreHarmony.Kind.minor, .minorSeventh, .minorSixth, .minorNinth, .minor11th, .minor13th,
                         .diminished, .diminishedSeventh, .halfDiminished, .majorMinor].contains(kind)
            pen += text(value.text ?? (suppressDefault ? "" : minor ? roman.lowercased() : roman),
                style: value.style, x: pen, y: y, group: group, em: 1.4)
            if visible, altered?.location == .right {
                pen += alteration(altered?.semitones, style: altered?.style ?? .init(), x: pen, y: y, group: group)
            }
            return pen - x
        }
        func keyLabel(fifths: Int, mode: ScoreHarmony.Mode) -> String {
            let majorNames = ["C","G","D","A","E","B","F"]
            var cycles = fifths / 7
            var index = fifths % 7 + (mode == .major ? 0 : 3)
            if index < 0 { index += 7; cycles -= 1 }
            else if index >= 7 { index -= 7; cycles += 1 }
            let alteration = cycles + (index == 6 ? 1 : 0)
            let symbol = alteration > 0 ? "♯" : "♭"
            let count = alteration.magnitude
            // Compact multiplicity keeps every representable fifths value visible
            // without allocating a source-controlled number of repeated glyphs.
            let accidental = count <= 3 ? String(repeating: symbol, count: Int(count))
                : "(" + symbol + "×" + String(count) + ")"
            let label = majorNames[index] + accidental
            return mode == .major ? label : label.lowercased()
        }
        func kindSpelling(_ chord: ScoreHarmony.Chord) -> String {
            guard let kind = chord.kind else { return "" }
            let normal: String = switch kind {
            case .major: ""; case .minor: "m"; case .augmented: "aug"; case .diminished: "dim"; case .dominant: "7"
            case .majorSeventh: "maj7"; case .minorSeventh: "m7"; case .diminishedSeventh: "dim7"
            case .augmentedSeventh: "aug7"; case .halfDiminished: "m7♭5"; case .majorMinor: "m(maj7)"
            case .majorSixth: "6"; case .minorSixth: "m6"
            case .dominantNinth: "9"; case .majorNinth: "maj9"; case .minorNinth: "m9"
            case .dominant11th: "11"; case .major11th: "maj11"; case .minor11th: "m11"
            case .dominant13th: "13"; case .major13th: "maj13"; case .minor13th: "m13"
            case .suspendedSecond: "sus2"; case .suspendedFourth: "sus4"
            case .neapolitan: "N"; case .italian: "It+6"; case .french: "Fr+6"; case .german: "Ger+6"
            case .pedal: "ped."; case .power: "5"; case .tristan: "Tristan"; case .other: ""; case .none: "N.C."
            }
            guard chord.useSymbols == true else { return chord.kindText ?? normal }
            let symbol: String = switch kind {
            case .major, .majorSeventh, .majorNinth, .major11th, .major13th: "△"
            case .minor, .minorSeventh, .minorSixth, .minorNinth, .minor11th, .minor13th, .majorMinor: "−"
            case .augmented, .augmentedSeventh: "+"
            case .diminished, .diminishedSeventh: "°"
            case .halfDiminished: "ø"
            default: ""
            }
            if let override = chord.kindText { return symbol + override }
            let tail: String = switch kind {
            case .major, .minor, .augmented, .diminished, .majorMinor: ""
            case .majorSeventh, .minorSeventh, .augmentedSeventh, .diminishedSeventh, .halfDiminished: "7"
            case .minorSixth: "6"
            case .majorNinth, .minorNinth: "9"; case .major11th, .minor11th: "11"
            case .major13th, .minor13th: "13"
            default: normal
            }
            return symbol + tail
        }
        mutating func harmony(_ value: ScoreHarmony) {
            var cursor = CGPoint.zero
            for chord in value.chords {
                guard let kind = chord.kind, let base = chord.base else { continue }
                let group = groups.count
                groups.append(.init(x: 0, y: 0, style: chord.kindStyle, alignment: .zero))
                var pen: Double = 0
                switch base {
                case let .root(value): pen += pitch(value, x: pen, y: 0, group: group, suppressDefault: kind == .none)
                case let .numeral(value): pen += numeral(value, kind: kind, x: pen, y: 0, group: group, suppressDefault: kind == .none)
                case let .function(value):
                    pen += text(value.text, style: value.style, x: pen, y: 0, group: group, em: 1.4)
                }
                var kindStyle = chord.kindStyle
                kindStyle.position = .init()
                kindStyle.declaredFields.subtract([.defaultX, .defaultY, .relativeX, .relativeY])
                pen += text(kindSpelling(chord), style: kindStyle, x: pen, y: 0.18, group: group, em: 1.1)
                if let inversion = chord.inversion {
                    let display: String
                    if let text = inversion.text { display = text }
                    else if case .root = base {
                        // A letter chord uses its explicit bass; analysis figures would change its apparent quality.
                        display = ""
                    } else {
                        display = inversion.value.flatMap { $0 > 0 ? inversionLabel($0, kind: kind) : "" } ?? ""
                    }
                    pen += text(display, style: inversion.style, x: pen + 0.1, y: 0.35, group: group, em: 0.8)
                }
                let degrees = chord.degrees.filter { $0.isPrintObjectVisible != false && !$0.hasUnsupportedDeclaration }
                if !degrees.isEmpty {
                    let stacked = chord.stackDegrees == true
                    let start = pen + 0.12
                    let first = components.count
                    var width: Double = 0
                    for (index, degree) in degrees.enumerated() {
                        let x = stacked ? start : start + width
                        let y = stacked ? 0.65 - Double(index) * 0.9 : 0.25
                        let advance = degreeInk(degree, x: x, y: y, group: group)
                        width = stacked ? max(width, advance) : width + advance + 0.12
                    }
                    let box = bounds(group: group, since: first)
                    if !box.isNull, chord.parenthesesDegrees == true || chord.bracketDegrees == true {
                        let enclosure = chord.bracketDegrees == true ? ("[", "]") : ("(", ")")
                        text(enclosure.0, x: start - 0.35, y: box.midY - 0.35, group: group, em: max(1.0, box.height * 1.3))
                        text(enclosure.1, x: start + width + 0.04, y: box.midY - 0.35, group: group, em: max(1.0, box.height * 1.3))
                        width += 0.5
                    }
                    pen = start + width
                }
                if let bass = chord.bass {
                    switch bass.arrangement ?? .horizontal {
                    case .horizontal:
                        let separator = bass.separator ?? .init("/")
                        pen += text(separator.text, style: separator.style, x: pen + 0.1, y: 0, group: group, em: 1.4) + 0.1
                        pen += pitch(bass.pitch, x: pen, y: 0, group: group)
                    case .diagonal:
                        let separator = bass.separator ?? .init("/")
                        pen += text(separator.text, style: separator.style, x: pen, y: -0.3, group: group, em: 1.5)
                        pen += pitch(bass.pitch, x: pen, y: -0.8, group: group)
                    case .vertical:
                        let bassStart = components.count
                        let width = pitch(bass.pitch, x: 0, y: -1.8, group: group)
                        let shift = (pen - width) / 2
                        for index in bassStart..<components.count { components[index].x += shift }
                        if let separator = bass.separator {
                            text(separator.text, style: separator.style, x: pen / 2, y: -0.7, group: group)
                        } else {
                            stroke(.init(x: min(0, shift), y: -0.45), .init(x: max(pen, shift + width), y: -0.45), group: group)
                        }
                    }
                }
                let box = bounds(group: group)
                let x: Double = switch chord.kindStyle.horizontalAlignment {
                case .center: box.isNull ? 0 : box.midX; case .right: box.isNull ? 0 : box.maxX
                default: box.isNull ? 0 : box.minX
                }
                let y: Double = switch chord.kindStyle.verticalAlignment {
                case .top: box.isNull ? 0 : box.maxY; case .bottom: box.isNull ? 0 : box.minY
                case .middle: box.isNull ? 0 : box.midY
                default: 0
                }
                groups[group] = .init(x: cursor.x, y: cursor.y, style: chord.kindStyle, alignment: .init(x: x, y: y))
                let height = max(1.4, box.isNull ? 0 : box.height)
                let width = max(pen, box.isNull ? 0 : box.width)
                switch value.arrangement ?? .vertical {
                case .horizontal: cursor.x += width + 0.7
                case .vertical: cursor.y -= height + 0.55
                case .diagonal: cursor.x += width * 0.6 + 0.4; cursor.y -= height * 0.7 + 0.35
                }
            }
        }
        func inversionLabel(_ inversion: Int, kind: ScoreHarmony.Kind) -> String {
            let seventh = [ScoreHarmony.Kind.dominant, .majorSeventh, .minorSeventh, .diminishedSeventh,
                .augmentedSeventh, .halfDiminished, .majorMinor].contains(kind)
            switch (seventh, inversion) {
            case (false, 1): return "6"
            case (false, 2): return "6\n4"
            case (true, 1): return "6\n5"
            case (true, 2): return "4\n3"
            case (true, 3): return "4\n2"
            default: return String(inversion)
            }
        }
        mutating func degreeInk(_ value: ScoreHarmony.Degree, x: Double, y: Double, group: Int) -> Double {
            var pen = x
            let type = value.typeText ?? (value.type == .add ? "add" : value.type == .subtract ? "omit" : "")
            pen += text(type, style: value.typeStyle, x: pen, y: y, group: group, em: 0.85)
            if value.plusMinus == true, let amount = value.alteration, amount != 0 {
                pen += text(amount < 0 ? "−" : "+", style: value.alterationStyle, x: pen, y: y, group: group, em: 0.85)
            } else {
                pen += alteration(value.alteration, style: value.alterationStyle, x: pen, y: y, group: group)
            }
            let symbol: String = switch value.symbol {
            case .major: "△"; case .minor: "−"; case .augmented: "+"; case .diminished: "°"; case .halfDiminished: "ø"
            default: ""
            }
            pen += text(symbol + (value.valueText ?? value.value.map(String.init) ?? ""), style: value.valueStyle,
                x: pen, y: y, group: group, em: 0.85)
            return pen - x
        }
        mutating func figureSymbol(_ value: ScoreFiguredBass.Symbol, x: Double, y: Double,
                                   group: Int, figure: Int) -> Double {
            switch value.kind {
            case let .text(valueText): return text(valueText, style: value.style, x: x, y: y, group: group, figure: figure)
            case .plus: return text("+", style: value.style, x: x, y: y, group: group, figure: figure)
            case let .accidental(accidental):
                guard let glyph = accidental?.glyph else { return 0 }
                return text(glyph, style: value.style, x: x, y: y, group: group, figure: figure, em: 2.15, music: true)
            case .overstrike: return 0
            }
        }
        mutating func figures(_ value: ScoreFiguredBass) {
            groups.append(.init(x: 0, y: 0, style: .init(), alignment: .zero))
            for (index, figure) in value.figures.enumerated() {
                let y = -Double(index) * 1.45
                figureBaselines.append(y)
                let first = components.count
                var pen: Double = 0
                if let prefix = figure.prefix { pen += figureSymbol(prefix, x: pen, y: y, group: 0, figure: index) + 0.1 }
                let numberX = pen
                var numberWidth: Double = 0
                if let number = figure.number {
                    numberWidth = text(number.text, style: number.style, x: pen, y: y, group: 0, figure: index, em: 1.35)
                    pen += numberWidth
                }
                if let suffix = figure.suffix {
                    if case let .overstrike(direction) = suffix.kind {
                        let width = max(0.55, numberWidth)
                        let left = numberX - 0.08, right = numberX + width + 0.08
                        let bottom = y - 0.1, top = y + 1.0
                        switch direction {
                        case .slash: stroke(.init(x: left, y: bottom), .init(x: right, y: top), group: 0, figure: index, style: suffix.style)
                        case .backSlash: stroke(.init(x: left, y: top), .init(x: right, y: bottom), group: 0, figure: index, style: suffix.style)
                        case .vertical: stroke(.init(x: (left + right) / 2, y: bottom), .init(x: (left + right) / 2, y: top), group: 0, figure: index, style: suffix.style)
                        }
                    } else { pen += figureSymbol(suffix, x: pen + 0.1, y: y, group: 0, figure: index) }
                }
                let editorialScale = metrics.editorialScale(figure.editorial)
                if editorialScale != 1 {
                    for index in first..<components.count {
                        components[index].path = components[index].path.applying(.init(scaleX: editorialScale, y: editorialScale))
                        components[index].x *= editorialScale
                        components[index].y = y + (components[index].y - y) * editorialScale
                    }
                }
                let rowBox = bounds(group: 0, since: first)
                if !rowBox.isNull {
                    let editorial = metrics.editorialEnclosurePath(bounds: rowBox, editorial: figure.editorial)
                    if !editorial.isEmpty {
                        components.append(.init(path: editorial, x: 0, y: 0, style: .init(), group: 0, figure: index))
                    }
                    for i in first..<components.count { components[i].x -= rowBox.midX }
                }
            }
            if value.parentheses == true {
                let box = bounds()
                if !box.isNull {
                    let em = max(1.4, box.height * 1.3)
                    text("(", x: box.minX - em * 0.35, y: box.midY - em * 0.28, group: 0, em: em)
                    text(")", x: box.maxX + 0.1, y: box.midY - em * 0.28, group: 0, em: em)
                }
            }
        }
    }
}
