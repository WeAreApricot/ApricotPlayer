import Foundation
import Speech

/// A language the device can recognize without sending sound anywhere.
struct SpeechLanguage: Identifiable, Hashable, Sendable {
    let locale: Locale
    var isInstalled: Bool

    var id: String { locale.identifier(.bcp47) }
    var name: String { Locale.current.localizedString(forIdentifier: locale.identifier) ?? id }

    static func all() async -> [SpeechLanguage] {
        var found: [String: SpeechLanguage] = [:]
        if SpeechTranscriber.isAvailable {
            let installed = Set(await SpeechTranscriber.installedLocales.map { $0.identifier(.bcp47) })
            for locale in await SpeechTranscriber.supportedLocales {
                let id = locale.identifier(.bcp47)
                found[id] = SpeechLanguage(locale: locale, isInstalled: installed.contains(id))
            }
        }
        // The dictation model knows some languages that the newer one does not.
        let installed = Set(await DictationTranscriber.installedLocales.map { $0.identifier(.bcp47) })
        for locale in await DictationTranscriber.supportedLocales {
            let id = locale.identifier(.bcp47)
            if found[id] == nil { found[id] = SpeechLanguage(locale: locale, isInstalled: installed.contains(id)) }
        }
        return found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func isSlovenianSupported(in languages: [SpeechLanguage]) -> Bool {
        languages.contains { $0.locale.language.languageCode?.identifier == "sl" }
    }
}
