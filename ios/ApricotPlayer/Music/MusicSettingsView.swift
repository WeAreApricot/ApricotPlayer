import SwiftUI

struct MusicSettingsView: View {
    @AppStorage(PreviewSettings.key) private var seconds = PreviewSettings.standard
    @AppStorage(LyricsPositionTracker.readsLinesKey) private var readsLines = false

    var body: some View {
        Form {
            Section {
                PreviewLengthStepper(seconds: $seconds)
            } header: {
                Text("Hiter predogled")
            } footer: {
                Text("Predvaja naključni del posnetka. Predogled se začne samo na tvoj ukaz.")
            }
            Section {
                Toggle("Sproti beri vrstice besedila", isOn: $readsLines)
            } header: {
                Text("Besedila pesmi")
            } footer: {
                Text("Velja za besedila s časi, ko je besedilo odprto in je VoiceOver vklopljen.")
            }
        }
        .navigationTitle("Glasba in predogled")
    }
}
