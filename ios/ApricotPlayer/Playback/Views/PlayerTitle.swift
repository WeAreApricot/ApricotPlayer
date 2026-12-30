import SwiftUI

struct PlayerTitle: View {
    let track: Track
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 4) {
            Text(track.title)
                .font(.title2)
                .bold()
            if !track.subtitle.isEmpty {
                Text(track.subtitle)
                    .foregroundStyle(.secondary)
            }
            if let chapter = player.currentChapter {
                Text(chapter.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
