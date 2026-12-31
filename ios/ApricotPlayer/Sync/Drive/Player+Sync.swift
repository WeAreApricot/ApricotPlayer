extension Player {
    /// Another device moved the position of the opened item. Playback, focus
    /// and the queue stay as they are, only a waiting item continues from the
    /// new place. Without this, the old place would be saved over it.
    func adoptSyncedPosition(replacing old: [String: Double]) {
        guard !isPlaying, let current, !isLive, preferences.remembersPosition,
              library.positions[current.id] != old[current.id] else { return }
        switch phase {
        case .ready: jump(to: library.positions[current.id] ?? 0, remembersOrigin: true)
        case .idle, .failed: elapsed = startPosition(for: current)
        case .loading: break
        }
    }
}
