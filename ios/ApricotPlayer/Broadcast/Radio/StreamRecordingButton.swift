import SwiftUI

/// Starts and ends the recording of a station. The button keeps its place, so
/// VoiceOver stays on it.
struct StreamRecordingButton: View {
    let track: Track
    @Environment(Library.self) private var library
    @State private var recorder = StreamRecorder.shared

    var body: some View {
        Button(action: toggle) {
            LabeledContent {
                Text(status)
            } label: {
                Label(title, systemImage: isRecording ? "stop.circle" : "record.circle")
            }
        }
        .disabled(recorder.state == .saving)
        if let problem = recorder.problem { Label(problem, systemImage: "exclamationmark.triangle") }
    }

    private var isRecording: Bool { recorder.state != .idle }

    private var title: LocalizedStringKey { isRecording ? "Končaj snemanje postaje" : "Snemaj postajo" }

    /// The time of the start stays the same, so VoiceOver does not repeat it every second.
    private var status: String {
        switch recorder.state {
        case .idle: ""
        case .starting: String(localized: "Povezovanje …")
        case .saving: String(localized: "Shranjevanje …")
        case .recording(let start):
            String(localized: "\(recorder.station?.title ?? ""), od \(start.formatted(date: .omitted, time: .shortened))")
        }
    }

    private func toggle() {
        if isRecording { recorder.stop() } else { recorder.start(track, library: library) }
    }
}
