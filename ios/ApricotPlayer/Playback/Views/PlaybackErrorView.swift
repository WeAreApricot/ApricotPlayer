import SwiftUI

struct PlaybackErrorView: View {
    let text: String
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
            if player.phase == .failed {
                Button("Poskusi znova", systemImage: "arrow.clockwise", action: player.retry)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
    }
}
