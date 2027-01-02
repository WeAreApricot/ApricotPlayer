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

    /// `nil` for a file that the user added to Spotify. It can be controlled, but has no address.
    var item: SpotifyItem?
    var title: String
    var duration: Double
    var deviceID: String?
    var position: Double
    var isPlaying: Bool
    var isShuffled: Bool
    var repeats: Repeat
    /// What Spotify does not allow at the moment, such as skipping.
    var disallowed: Set<String>
}

extension SpotifyPlayback {
    init(_ state: SpotifyAnswer.State) {
        item = state.item.flatMap(SpotifyItem.init)
        title = state.item?.name ?? ""
        duration = (state.item?.durationMs ?? 0) / 1000
        deviceID = state.device?.id
        position = (state.progressMs ?? 0) / 1000
        isPlaying = state.isPlaying ?? false
        isShuffled = state.shuffleState ?? false
        repeats = state.repeatState.flatMap(Repeat.init) ?? .off
        disallowed = Set((state.actions?.disallows ?? [:]).filter(\.value).keys)
    }
}
