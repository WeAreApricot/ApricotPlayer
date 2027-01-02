import SwiftUI

/// The cover stays whole and uncovered, as Spotify requires.
struct SpotifyNowPlaying: View {
    let item: SpotifyItem

    var body: some View {
        VStack {
            ServiceArtwork(url: item.artwork, symbol: item.kind.symbol)
                .font(.largeTitle)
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
