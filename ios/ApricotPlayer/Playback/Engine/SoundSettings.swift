import Foundation
import Observation

/// Sound choices of one player, with what is known about the opened item.
@MainActor
@Observable
final class SoundSettings {
    var value: PlaybackSound {
        didSet {
            guard value != oldValue else { return }
            value.save(to: defaults)
            onChange?()
        }
    }
    var status = SoundStatus.idle
    /// Tags of the opened file. Nil until they are read.
    var tags: ReplayGain?

    @ObservationIgnored var onChange: (() -> Void)?
    /// The opened item to which the status and tags belong.
    @ObservationIgnored var generation: Int?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        value = PlaybackSound.load(from: defaults)
    }

    /// Decibels from the tags for the chosen mode.
    var replayGain: Double? { tags?.decibels(for: value.replayGain) }
}
