import CoreText
import Foundation

/// The package owns the exact SMuFL face used by its renderer.
public enum PianoNotationFont {
    static let postScriptName = "Bravura"

    struct Resolution: Equatable, Sendable {
        let postScriptName: String
        let usesFallback: Bool
    }

    static func resolve(_ attributes: [String: String]) -> Resolution {
        let names = attributes["font-family"]?.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'")).lowercased()
        } ?? []
        let compatible = names.isEmpty || names.contains(postScriptName.lowercased())
        let fallback = !compatible || attributes["font-style"] == "italic" || attributes["font-weight"] == "bold"
        return .init(postScriptName: postScriptName, usesFallback: fallback)
    }
    static var resourceURL: URL? { Bundle.module.url(forResource: postScriptName, withExtension: "otf") }

    private static let registration: Result<Void, Error> = Result {
        try registerFont(at: resourceURL)
    }

    /// Registers the bundled face once for this process, without requiring host font configuration.
    public static func register() throws {
        try registration.get()
    }

    static func registerFont(at url: URL?) throws {
        guard let url else { throw FontError.missingResource }
        guard let provider = CGDataProvider(url: url as CFURL),
              let font = CGFont(provider), font.postScriptName as String? == postScriptName else {
            throw FontError.invalidResource
        }
        var error: Unmanaged<CFError>?
        let registered = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        let registrationError = error?.takeRetainedValue()
        // Never silently draw a different face sharing the same PostScript name.
        let selected = CTFontCreateWithName(postScriptName as CFString, 64, nil)
        if CTFontCopyPostScriptName(selected) as String == postScriptName,
           let selectedURL = CTFontCopyAttribute(selected, kCTFontURLAttribute) as? URL {
            if selectedURL.standardizedFileURL == url.standardizedFileURL { return }
            if let selectedBytes = try? Data(contentsOf: selectedURL),
               selectedBytes == (try? Data(contentsOf: url)) { return }
        }
        if !registered, let registrationError { throw registrationError }
        throw FontError.unexpectedFace
    }

    enum FontError: LocalizedError {
        case missingResource, invalidResource, unexpectedFace

        var errorDescription: String? {
            switch self {
            case .missingResource: "Bravura font resource is missing."
            case .invalidResource: "Bravura font resource is invalid."
            case .unexpectedFace: "The registered Bravura face differs from the package resource."
            }
        }
    }
}
