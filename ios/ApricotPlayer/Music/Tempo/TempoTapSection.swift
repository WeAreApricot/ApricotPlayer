import SwiftUI

/// Measures the tempo by tapping along with the music.
struct TempoTapSection: View {
    let track: Track
    let save: (Double) -> Void
    @Environment(Player.self) private var player
    @State private var tap = TempoTap()
    @State private var announcing: Task<Void, Never>?

    var body: some View {
        Section {
            Button(action: beat) {
                Text("Tapkaj v ritmu")
                    .font(.title2)
                    .bold()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            // Taps go straight to the button and VoiceOver stays quiet between them.
            .accessibilityDirectTouch(options: [.silentOnTouch, .requiresActivation])
            .accessibilityHint("Tapni ob vsakem udarcu, najmanj štirikrat.")
            if let bpm {
                LabeledContent("Izmerjeno s tapkanjem", value: SongTempo(bpm: bpm).text)
                Button("Uporabi ta tempo za razvrščanje", systemImage: "checkmark.circle") { save(bpm) }
            }
        } footer: {
            Text("Med predvajanjem tapni ob vsakem udarcu. Po premoru treh sekund se merjenje začne znova.")
        }
        .onDisappear { announcing?.cancel() }
    }

    /// Kept at the normal speed, also when the song plays faster or slower.
    private var bpm: Double? {
        let rate = player.current?.id == track.id ? player.effectiveRate : 1
        guard let bpm = tap.bpm.map({ $0 / rate }), TempoRules.possible.contains(bpm) else { return nil }
        return bpm
    }

    private func beat() {
        tap.tap(at: Date.now.timeIntervalSinceReferenceDate)
        announcing?.cancel()
        // The result is said once, after the last tap.
        announcing = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let bpm else { return }
            player.announce(SongTempo(bpm: bpm).text)
        }
    }
}
