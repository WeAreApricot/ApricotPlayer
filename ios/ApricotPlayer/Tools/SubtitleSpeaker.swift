import AVFoundation
import NaturalLanguage
import Observation

/// Speaks subtitles in time with the player. It is shared, so it keeps reading after the transcript closes.
@MainActor
@Observable
final class SubtitleSpeaker {
    static let shared = SubtitleSpeaker()

    private(set) var trackID: String?
    /// From 0 to 1, as defined by AVSpeechUtterance.
    var rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var voice: AVSpeechSynthesisVoice?

    private init() {
        // A separate session lets the system lower the player's volume while a subtitle is read.
        synthesizer.usesApplicationAudioSession = false
    }

    func start(track: Track, cues: [TranscriptCue], player: Player) {
        stop()
        trackID = track.id
        voice = Self.voice(for: cues)
        task = Task { [weak player] in
            var last: Int?
            var pending: TranscriptCue?
            while !Task.isCancelled, let player, player.current?.id == track.id {
                let active = TranscriptParser.activeCue(at: player.elapsed, in: cues)
                if let active, active.id != last {
                    // After a jump the unfinished subtitle no longer belongs to what is heard.
                    if let last, abs(active.id - last) > 1 { synthesizer.stopSpeaking(at: .immediate) }
                    last = active.id
                    pending = active
                }
                if let next = pending, !synthesizer.isSpeaking {
                    speak(next.text)
                    pending = nil
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !Task.isCancelled { stop() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        trackID = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    func speakOnce(_ cue: TranscriptCue, in cues: [TranscriptCue]) {
        voice = Self.voice(for: cues)
        synthesizer.stopSpeaking(at: .immediate)
        speak(cue.text)
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = Float(rate)
        synthesizer.speak(utterance)
    }

    private static func voice(for cues: [TranscriptCue]) -> AVSpeechSynthesisVoice? {
        let sample = cues.prefix(80).map(\.text).joined(separator: " ")
        guard let language = NLLanguageRecognizer.dominantLanguage(for: sample) else { return nil }
        return AVSpeechSynthesisVoice(language: language.rawValue)
    }
}
