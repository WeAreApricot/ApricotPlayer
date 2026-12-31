/// Whether the equalizer and ReplayGain can work on the opened item.
enum SoundStatus: Sendable {
    case idle, ready, unavailable
}
