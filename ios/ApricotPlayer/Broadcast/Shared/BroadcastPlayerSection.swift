import SwiftUI

/// What the player adds for a station or a channel.
struct BroadcastPlayerSection: View {
    let track: Track
    @Environment(Player.self) private var player
    @State private var answer: String?
    @State private var isAsking = false

    var body: some View {
        if BroadcastNow.handles(track) {
            Section {
                Button(isAsking ? "Preverjanje …" : "Povej, kaj se predvaja", systemImage: "music.note", action: ask)
                if let answer { Text(answer).foregroundStyle(.secondary) }
                if SongHistory.isStation(track) { StreamRecordingButton(track: track) }
            }
            // The answer belongs to the item it was asked for.
            .onChange(of: track.id) { answer = nil }
        }
    }

    private func ask() {
        guard !isAsking else { return }
        isAsking = true
        let asked = track
        Task {
            defer { isAsking = false }
            let text: String
            do {
                text = try await BroadcastNow.text(for: asked, streamTitle: player.streamTitle)
            } catch is CancellationError {
                return
            } catch {
                text = error.localizedDescription
            }
            guard player.current?.id == asked.id else { return }
            answer = text
            BroadcastAnnouncement.post(text)
        }
    }
}
