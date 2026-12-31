import SwiftUI

struct RecorderView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(\.openURL) private var openURL
    @State private var recorder = RecorderModel.shared
    @AccessibilityFocusState private var isMainButtonFocused: Bool

    var body: some View {
        Form {
            Section {
                LabeledContent("Posneto") {
                    Text(ToolText.clock(Double(recorder.elapsedSeconds)))
                        .monospacedDigit()
                        .accessibilityLabel(ToolText.spokenTime(Double(recorder.elapsedSeconds)))
                }
                if let reason = recorder.pauseReason {
                    Text(reason)
                }
                // One button keeps VoiceOver focus while its action changes.
                Button(action: mainAction) {
                    Label(mainTitle, systemImage: recorder.state == .recording ? "pause" : "record.circle")
                }
                .disabled(recorder.state == .starting || recorder.state == .saving)
                .accessibilityFocused($isMainButtonFocused)
                if recorder.isActive {
                    Button("Končaj in shrani", systemImage: "stop", action: finish)
                }
                if recorder.state == .saving {
                    ProgressView("Shranjujem posnetek")
                }
            } footer: {
                Text("Mikrofon lahko posname tudi govor VoiceOverja, zato uporabi slušalke. Dvojni dotik z dvema prstoma začne snemanje, ga začasno ustavi in nadaljuje.")
            }

            if recorder.isPermissionDenied {
                Section("Dostop do mikrofona") {
                    Text("Snemanje potrebuje dostop do mikrofona. Omogoči ga v nastavitvah iPhona.")
                    Button("Odpri nastavitve", systemImage: "gear", action: openSettings)
                }
            }
            if let track = recorder.lastTrack.flatMap({ library.latest([$0]).first }) {
                Section("Shranjeni posnetek") {
                    TrackRow(track: track)
                }
            }
            if !recorder.drafts.isEmpty {
                Section {
                    ForEach(recorder.drafts, id: \.self) { draft in
                        RecordingDraftRow(draft: draft)
                    }
                } header: {
                    Text("Nedokončana snemanja")
                } footer: {
                    Text("Aplikacija se je med snemanjem zaprla ali pa shranjevanje ni uspelo. Zvok je še na napravi.")
                }
            }
        }
        .navigationTitle("Snemalnik")
        .onAppear(perform: recorder.refreshDrafts)
        .sensoryFeedback(.impact, trigger: recorder.state)
        .accessibilityAction(.magicTap, mainAction)
        .alert("Snemalnik", isPresented: $recorder.errorMessage.isPresent) {
        } message: {
            Text(recorder.errorMessage ?? "")
        }
    }

    private var mainTitle: LocalizedStringKey {
        switch recorder.state {
        case .idle, .starting, .saving: "Začni snemanje"
        case .recording: "Začasno ustavi"
        case .paused: "Nadaljuj snemanje"
        }
    }

    private func mainAction() {
        if recorder.isActive {
            recorder.togglePause()
        } else {
            Task { await recorder.start(player: player) }
        }
    }

    private func finish() {
        Task {
            await recorder.finish(library: library)
            // The finish button is gone, so continue where the next recording starts.
            isMainButtonFocused = true
            if recorder.lastTrack != nil {
                AccessibilityNotification.Announcement(String(localized: "Posnetek je shranjen.")).post()
            }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}
