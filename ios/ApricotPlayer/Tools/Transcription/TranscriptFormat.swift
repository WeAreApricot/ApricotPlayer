import Foundation

enum TranscriptFormat: String, CaseIterable, Identifiable, Sendable {
    case srt, vtt, txt

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .srt: "SRT, podnapisi"
        case .vtt: "VTT, podnapisi za splet"
        case .txt: "TXT, samo besedilo"
        }
    }

    func text(of cues: [TranscriptCue]) -> String {
        switch self {
        case .srt:
            cues.enumerated().map { index, cue in
                "\(index + 1)\n\(Self.time(cue.start, separator: ",")) --> \(Self.time(cue.end, separator: ","))\n\(cue.text)\n"
            }.joined(separator: "\n")
        case .vtt:
            "WEBVTT\n\n" + cues.map { cue in
                "\(Self.time(cue.start, separator: ".")) --> \(Self.time(cue.end, separator: "."))\n\(Self.escaped(cue.text))\n"
            }.joined(separator: "\n")
        case .txt:
            cues.map(\.text).joined(separator: "\n") + "\n"
        }
    }

    /// Signs that WebVTT would read as markup.
    private static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }

    private static func time(_ seconds: Double, separator: String) -> String {
        let milliseconds = Int((max(seconds, 0) * 1_000).rounded())
        func padded(_ value: Int, _ length: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(length - text.count, 0)) + text
        }
        return [padded(milliseconds / 3_600_000, 2), padded(milliseconds / 60_000 % 60, 2), padded(milliseconds / 1_000 % 60, 2)]
            .joined(separator: ":") + separator + padded(milliseconds % 1_000, 3)
    }
}
