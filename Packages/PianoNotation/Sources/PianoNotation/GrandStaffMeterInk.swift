import CoreGraphics
import MusicCore

/// One measured engraving for both the fixed header and inline meter changes.
/// Coordinates are in staff spaces, with y increasing upwards.
struct GrandStaffMeterInk {
    let path: CGPath
    let width: Double

    static let inlineScale = 0.82

    static func make(_ meter: ScoreMeter) -> Self? {
        func music(_ glyphs: [GrandStaffGlyphToken]) -> CGPath {
            GrandStaffWrittenTextInk.measure(glyphs.map(\.glyph).joined(),
                attributes: [:], musicFont: true, referenceEmStaffSpaces: 4).path
        }
        func digits(_ value: Int) -> [GrandStaffGlyphToken] {
            guard value > 0 else { return [] }
            return String(value).compactMap { $0.wholeNumberValue.flatMap(GrandStaffGlyphToken.timeSignatureDigit) }
        }
        func downstemNote(_ denominator: Int, dotted: Bool) -> CGPath? {
            let token: GrandStaffGlyphToken
            switch denominator {
            case 1: token = .metNoteWhole
            case 2: token = .metNoteHalfDown
            case 4: token = .metNoteQuarterDown
            case 8: token = .metNoteEighthDown
            case 16: token = .metNoteSixteenthDown
            case 32: token = .metNoteThirtySecondDown
            case 64: token = .metNoteSixtyFourthDown
            case 128: token = .metNoteOneHundredTwentyEighthDown
            case 256: token = .metNoteTwoHundredFiftySixthDown
            case 512: token = .metNoteFiveHundredTwelfthDown
            case 1024: token = .metNoteOneThousandTwentyFourthDown
            default: return nil
            }
            let ink = music([token] + (dotted ? [.metAugmentationDot] : []))
            let bounds = ink.boundingBoxOfPath
            guard !ink.isEmpty, bounds.height > 0 else { return nil }
            let scale = min(0.75, 1.8 / bounds.height)
            var transform = CGAffineTransform(scaleX: scale, y: scale)
            return ink.copy(using: &transform)
        }
        func place(_ ink: CGPath, in path: CGMutablePath, x: Double, y: Double) {
            guard !ink.isEmpty else { return }
            let bounds = ink.boundingBoxOfPath
            path.addPath(ink, transform: CGAffineTransform(translationX: x - bounds.minX, y: y - bounds.midY))
        }
        func centered(_ ink: CGPath, in path: CGMutablePath, x: Double, width: Double, y: Double) {
            place(ink, in: path, x: x + (width - ink.boundingBoxOfPath.width) / 2, y: y)
        }
        let path = CGMutablePath()
        if meter.isSenzaMisura {
            let ink = GrandStaffWrittenTextInk.measure("senza misura", attributes: [:],
                referenceEmStaffSpaces: 1).path
            place(ink, in: path, x: 0, y: 0)
        } else if meter.components.count == 1,
                  let component = meter.components.first,
                  component.beatGroups.count == 1,
                  let beats = component.beatGroups.first,
                  (meter.symbolToken == "common" && beats == 4 && component.beatType == 4) ||
                  (meter.symbolToken == "cut" && beats == 2 && component.beatType == 2) {
            place(music([meter.symbolToken == "common" ? .timeSignatureCommon : .timeSignatureCutCommon]),
                  in: path, x: 0, y: 0)
        } else {
            var x = 0.0
            for (index, component) in meter.components.enumerated() {
                guard !component.beatGroups.isEmpty, component.beatGroups.allSatisfy({ $0 > 0 }),
                      component.beatType > 0 else { return nil }
                if index > 0 {
                    let plus = music([.timeSignaturePlus])
                    place(plus, in: path, x: x + 0.25, y: 0)
                    x += plus.boundingBoxOfPath.width + 0.5
                }
                let dotted = meter.symbolToken == "dotted-note" && component.beatType.isMultiple(of: 2)
                    && component.beatGroups.allSatisfy { $0.isMultiple(of: 3) }
                let note = meter.symbolToken == "note" || dotted
                let noteDenominator = note ? downstemNote(
                    dotted ? component.beatType / 2 : component.beatType, dotted: dotted) : nil
                let groups = dotted && noteDenominator != nil ? component.beatGroups.map { $0 / 3 } : component.beatGroups
                let numerator = music(groups.enumerated().flatMap { index, beats in
                    (index == 0 ? [] : [GrandStaffGlyphToken.timeSignaturePlusSmall]) + digits(beats)
                })
                guard !numerator.isEmpty else { return nil }
                if meter.symbolToken == "single-number" {
                    place(numerator, in: path, x: x, y: 0)
                    x += numerator.boundingBoxOfPath.width
                } else {
                    let denominator = noteDenominator ?? music(digits(component.beatType))
                    guard !denominator.isEmpty else { return nil }
                    let columnWidth = max(numerator.boundingBoxOfPath.width, denominator.boundingBoxOfPath.width)
                    centered(numerator, in: path, x: x, width: columnWidth, y: 1)
                    centered(denominator, in: path, x: x, width: columnWidth, y: -1)
                    x += columnWidth
                }
            }
        }
        guard !path.isEmpty else { return nil }
        return .init(path: path, width: path.boundingBoxOfPath.width)
    }
}
