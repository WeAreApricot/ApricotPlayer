import SwiftUI

/// Follows playback on its own, so a time change does not rebuild the lines.
struct LyricsPositionTracker: View {
    static let readsLinesKey = "lyrics.readsLines"

    let track: Track
    let model: LyricsModel
    @Environment(Player.self) private var player
    @AppStorage(LyricsPositionTracker.readsLinesKey) private var readsLines = false

    var body: some View {
        let position = model.isTimed && player.current?.id == track.id ? player.elapsed : nil
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: position, initial: true) { model.updatePosition(position) }
            .onChange(of: model.lines) { model.updatePosition(position) }
            .onChange(of: model.currentID) { _, id in read(id) }
    }

    private func read(_ id: Int?) {
        guard readsLines, player.isPlaying, let line = model.lines.first(where: { $0.id == id }) else { return }
        player.announce(line.text)
    }
}
