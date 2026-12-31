import SwiftUI

struct AddToPlaylistRow: View {
    let playlist: Playlist
    /// How many times the track is already there. It may be added again.
    let count: Int
    let add: () -> Void

    var body: some View {
        Button(action: add) {
            VStack(alignment: .leading) {
                Text(playlist.name)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(count > 0 ? "Doda posnetek še enkrat" : "Doda posnetek na ta seznam")
    }

    private var detail: String {
        let tracks = PlaylistText.tracks(playlist.tracks.count)
        return count > 0 ? String(localized: "\(tracks), posnetek je že na seznamu") : tracks
    }
}
