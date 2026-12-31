import SwiftUI

/// Plays a random station and keeps the focus, so the next one is a double tap away.
struct SurpriseButton: View {
    let title: String
    var detail = ""
    let category: RadioCategory
    @Environment(Player.self) private var player
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Button(action: surprise) {
            HStack {
                Label {
                    VStack(alignment: .leading) {
                        Text(title)
                        if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                    }
                } icon: {
                    Image(systemName: "dice").accessibilityHidden(true)
                }
                Spacer()
                if isLoading { ProgressView().accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityHint("Predvaja naključno postajo")
        .errorAlert($errorMessage)
    }

    private func surprise() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                guard let station = try await RadioStore.shared.surprise(category), let track = station.track() else {
                    errorMessage = String(localized: "Ni najdenih postaj.")
                    return
                }
                player.play(track)
                RadioStore.shared.played(station)
                BroadcastAnnouncement.post(station.name)
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
