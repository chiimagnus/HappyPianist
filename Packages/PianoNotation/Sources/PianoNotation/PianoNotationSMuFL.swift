import CoreText
import Foundation

/// Canonical SMuFL 1.4 and this bundled font's optional names, with actual coverage.
enum PianoNotationSMuFL {
    static func character(named name: String) -> String? { availableCharacters[name] }

    private static let availableCharacters: [String: String] = {
        guard let url = Bundle.module.url(forResource: "Bravura-SMuFL", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let codepoints = try? JSONDecoder().decode([String: UInt16].self, from: data),
              (try? PianoNotationFont.register()) != nil else { return [:] }
        let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 32, nil)
        return codepoints.compactMapValues { value in
            var character = value
            var glyph: CGGlyph = 0
            guard let scalar = Unicode.Scalar(value),
                  CTFontGetGlyphsForCharacters(font, &character, &glyph, 1), glyph != 0 else { return nil }
            return String(scalar)
        }
    }()
}
