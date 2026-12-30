import SwiftUI

struct LiveStatusView: View {
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 4) {
            Label("V živo", systemImage: "dot.radiowaves.left.and.right")
                .font(.headline)
            if let title = player.streamTitle {
                Text("Na sporedu: \(title)")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
