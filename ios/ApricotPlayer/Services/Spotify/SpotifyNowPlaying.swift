import SwiftUI

/// The cover stays whole and uncovered, as Spotify requires.
struct SpotifyNowPlaying: View {
    let item: SpotifyItem

    var body: some View {
        VStack {
            AsyncImage(url: item.artwork) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: item.kind.symbol).font(.largeTitle).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, idealHeight: 220, maxHeight: 220)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
            Text(item.title).font(.headline)
            if !item.author.isEmpty { Text(item.author).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
