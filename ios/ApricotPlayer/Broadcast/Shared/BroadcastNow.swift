import Foundation

/// What a station or a channel plays now, asked for by the listener.
@MainActor
enum BroadcastNow {
    static func handles(_ track: Track) -> Bool {
        track.isLive && (SongHistory.isStation(track) || RecentChannels.isChannel(track))
    }

    /// - Parameter streamTitle: What the playing stream itself says, when it does.
    static func text(for track: Track, streamTitle: String?) async throws -> String {
        if SongHistory.isStation(track) {
            if let streamTitle { return streamTitle }
            return try await SongReader().song(of: track)
        }
        let programmes = await IPTVStore.shared.nowNext(for: track.url)
        if programmes == (nil, nil), let streamTitle { return streamTitle }
        return text(programmes)
    }

    /// Says it once, unless something else has started meanwhile.
    static func announce(for player: Player) {
        guard let track = player.current else { return }
        Task {
            var answer: String?
            do { answer = try await text(for: track, streamTitle: player.streamTitle) } catch is CancellationError {} catch { answer = error.localizedDescription }
            if let answer, player.current?.id == track.id { BroadcastAnnouncement.post(answer) }
        }
    }

    static func text(_ programmes: (now: Programme?, next: Programme?)) -> String {
        let sentences = [programmes.now.map(now), programmes.next.map(next)].compactMap { $0 }
        return sentences.isEmpty ? String(localized: "Za ta kanal ni podatkov o oddajah.") : sentences.joined(separator: " ")
    }

    static func now(_ programme: Programme) -> String {
        String(localized: "Zdaj, od \(time(programme.start)) do \(time(programme.end)): \(programme.title).")
    }

    static func next(_ programme: Programme) -> String {
        String(localized: "Sledi, od \(time(programme.start)) do \(time(programme.end)): \(programme.title).")
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
