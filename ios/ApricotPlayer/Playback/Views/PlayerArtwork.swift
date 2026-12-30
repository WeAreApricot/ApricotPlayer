import SwiftUI

/// Video, or a decorative cover. The cover steps aside first when text needs the room.
struct PlayerArtwork: View {
    let track: Track
    @Environment(Player.self) private var player
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        if player.isVideo {
            VideoSurface(engine: player.engine)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 12))
        } else if !dynamicTypeSize.isAccessibilitySize, verticalSizeClass != .compact {
            AsyncImage(url: track.artwork) { image in
                image.resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 20))
            } placeholder: {
                Image(systemName: symbol)
                    .font(.largeTitle)
                    .imageScale(.large)
                    .foregroundStyle(.tint)
                    .frame(width: 180, height: 180)
                    .background(.tint.quinary, in: .rect(cornerRadius: 20))
            }
            .frame(maxWidth: 260, maxHeight: 260)
            .accessibilityHidden(true)
        }
    }

    private var symbol: String {
        switch track.kind {
        case .file, .direct: "waveform"
        case .episode: "mic.fill"
        case .radio: "radio.fill"
        case .iptv: "tv.fill"
        case .audioVault: "text.bubble.fill"
        }
    }
}
