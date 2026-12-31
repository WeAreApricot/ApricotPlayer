import AVFoundation
import Speech

/// One of the two system recognizers, whichever knows the language.
enum SpeechModule: Sendable {
    case transcriber(SpeechTranscriber)
    case dictation(DictationTranscriber)

    static func make(for locale: Locale) async throws -> SpeechModule {
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return .transcriber(SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange]
            ))
        }
        if let locale = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return .dictation(DictationTranscriber(locale: locale, preset: .timeIndexedLongDictation))
        }
        throw TranscriptionError.unsupportedLanguage(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
    }

    var module: any Speech.SpeechModule {
        switch self {
        case .transcriber(let module): module
        case .dictation(let module): module
        }
    }

    /// Passes on every final result until the analysis ends.
    func forEachResult(_ body: ([SpokenWord]) async -> Void) async throws {
        switch self {
        case .transcriber(let module):
            for try await result in module.results where result.isFinal { await body(Self.words(result.text, in: result.range)) }
        case .dictation(let module):
            for try await result in module.results where result.isFinal { await body(Self.words(result.text, in: result.range)) }
        }
    }

    private static func words(_ text: AttributedString, in range: CMTimeRange) -> [SpokenWord] {
        let words = text.runs.compactMap { run -> SpokenWord? in
            guard let time = run.audioTimeRange, time.start.isNumeric, time.end.isNumeric else { return nil }
            return SpokenWord(text: String(text[run.range].characters), start: time.start.seconds, end: time.end.seconds)
        }
        if !words.isEmpty { return words }
        return [SpokenWord(text: String(text.characters), start: range.start.seconds, end: range.end.seconds)]
    }
}
