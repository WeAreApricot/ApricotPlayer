import SwiftUI

/// A channel whose link must be asked for just before playing.
struct PreparedChannelRow: View {
    let track: Track
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var isOpening = false
    @State private var errorMessage: String?
    @State private var isAskingForHTTP = false

    private var isFavorite: Bool { library.favorites.contains { $0.id == track.id } }

    var body: some View {
        Button(action: play) {
            HStack {
                Label {
                    VStack(alignment: .leading) {
                        Text(track.title)
                        if !track.subtitle.isEmpty { Text(track.subtitle).font(.subheadline).foregroundStyle(.secondary) }
                    }
                } icon: {
                    Image(systemName: "tv").accessibilityHidden(true)
                }
                Spacer()
                if isOpening { ProgressView().accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityHint("Predvaja kanal")
        .contextMenu { favoriteButton }
        .accessibilityActions { favoriteButton }
        .errorAlert($errorMessage)
        .httpConsentAlert(isPresented: $isAskingForHTTP) { if $0 { allowHTTP() } }
    }

    private var favoriteButton: some View {
        Button(isFavorite ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene", systemImage: isFavorite ? "heart.slash" : "heart") {
            library.toggleFavorite(track)
        }
    }

    private func play() {
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                try await IPTVResolver.prepare(track)
                player.play(track)
            } catch is CancellationError {
            } catch StreamError.insecure {
                // Only now is it known that the portal gives HTTP links.
                isAskingForHTTP = true
            } catch {
                errorMessage = IPTVError.text(error)
            }
        }
    }

    private func allowHTTP() {
        guard case .item(let source, _) = BroadcastReference(track.url) else { return }
        do {
            try IPTVStore.shared.answerHTTP(true, for: source)
            play()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
