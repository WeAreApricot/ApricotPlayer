import SwiftUI

/// Decorative cover; steps aside when text needs the room.
struct PodcastArtwork: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let url: URL?

    var body: some View {
        if !typeSize.isAccessibilitySize {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "mic").foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 48)
            .background(.fill.tertiary)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityHidden(true)
        }
    }
}
