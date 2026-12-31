import Foundation
import Testing

/// Every language of the desktop app has every text, with the variables of the original.
struct LocalizationTests {
    private static let languages = [
        "ar", "cs", "de", "el", "en", "es", "fi", "fr", "hi", "hr", "hu", "id", "it", "ja", "ko", "nl", "pl", "pt", "ro", "ru",
        "sk", "sl", "sr", "sv", "tr", "uk", "zh-Hans",
    ]

    @Test func theAppAndItsExtensionsHaveEveryLanguage() throws {
        #expect(Set(Bundle.main.localizations).subtracting(["Base"]) == Set(Self.languages))
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)
        let bundles = try FileManager.default.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "appex" }.compactMap(Bundle.init(url:))
        #expect(bundles.count == 2)
        for bundle in bundles { #expect(Set(bundle.localizations).subtracting(["Base"]) == Set(Self.languages)) }
    }

    @Test(arguments: languages) func everyTextIsTranslated(language: String) throws {
        let original = try texts(in: "sl")
        let translated = try texts(in: language)
        #expect(original.count > 1_800)
        #expect(Set(original.keys).symmetricDifference(translated.keys).sorted() == [])
        for (key, forms) in translated {
            let expected = variables(original[key]?["other"] ?? "")
            for (form, text) in forms {
                // Arabic says none, one and two without the number.
                if ["zero", "one", "two"].contains(form), variables(text).isEmpty { continue }
                #expect(!text.isEmpty && variables(text) == expected, "\(language): \(key)")
            }
        }
    }

    /// The forms of every text. One that does not depend on a number has only "other".
    private func texts(in language: String) throws -> [String: [String: String]] {
        let folder = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
        let plain = try #require(NSDictionary(contentsOf: folder.appending(path: "Localizable.strings")) as? [String: String])
        let counted = try #require(
            NSDictionary(contentsOf: folder.appending(path: "Localizable.stringsdict")) as? [String: [String: Any]]
        )
        return counted.reduce(into: plain.mapValues { ["other": $0] }) { result, text in
            result[text.key] = (text.value["value"] as? [String: String])?.filter { !$0.key.hasPrefix("NSString") }
        }
    }

    /// Kinds of variables in the order of the arguments, also when a translation changes the order.
    private func variables(_ text: String) -> [String] {
        let found = text.matches(of: /%(?:(\d+)\$)?(lld|@)|(\$\{\w+\})/).enumerated().map { index, match in
            (match.output.1.flatMap { Int($0) } ?? index + 1, String(match.output.2 ?? match.output.3 ?? ""))
        }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
