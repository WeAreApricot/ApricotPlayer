import Foundation

/// What Spotify plays now, on any device of the user.
struct SpotifyPlayback: Equatable, Sendable {
    enum Repeat: String, CaseIterable, Sendable {
        case off, track, context

        var title: LocalizedStringResource {
            switch self {
            case .off: "Brez ponavljanja"
            case .track: "Ponavljaj trenutno"
            case .context: "Ponavljaj vrsto"
            }
        }
    }

    var item: SpotifyItem?
    var device: String
    var position: Double
    var isPlaying: Bool
    var isShuffled: Bool
    var repeats: Repeat
    /// What Spotify does not allow at the moment, such as skipping.
    var disallowed: Set<String>

    var duration: Double { item?.seconds ?? 0 }
}

extension SpotifyPlayback {
    init(_ state: SpotifyAnswer.State) {
        item = state.item.flatMap(SpotifyItem.init)
        device = state.device?.name ?? ""
        position = (state.progressMs ?? 0) / 1000
        isPlaying = state.isPlaying ?? false
        isShuffled = state.shuffleState ?? false
        repeats = state.repeatState.flatMap(Repeat.init) ?? .off
        disallowed = Set((state.actions?.disallows ?? [:]).filter(\.value).keys)
    }
}
