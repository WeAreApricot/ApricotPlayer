import SwiftUI

/// A station. The player's own commands come from `TrackRow`; swipe buttons
/// are VoiceOver actions as well, so they are not declared twice.
struct StationRow: View {
    let row: StationRowItem
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    let showDetails: () -> Void

    var body: some View {
        TrackRow(track: row.track)
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                Button("Podrobnosti postaje", systemImage: "info.circle", action: showDetails).tint(.blue)
                Button(
                    isFavorite ? "Odstrani iz priljubljenih postaj" : "Dodaj med priljubljene postaje",
                    systemImage: isFavorite ? "star.slash" : "star", action: toggleFavorite
                )
                .tint(.orange)
            }
    }
}
