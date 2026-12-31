import Foundation

/// Saved sound choices. All are off until the listener turns them on.
struct PlaybackSound: Codable, Equatable, Sendable {
    static let flatGains = [Double](repeating: 0, count: AudioEffects.frequencies.count)

    var isEqualizerEnabled = false
    /// Decibels for `AudioEffects.frequencies`.
    var gains = flatGains
    /// The listener's own setting, kept while a preset is chosen.
    var customGains: [Double]?
    var replayGain = ReplayGainMode.off
    /// Semitones, independent of speed.
    var pitch = 0
    /// The pitch to which a reset returns.
    var defaultPitch = 0
    /// From -100, only left, to 100, only right.
    var balance = 0
    var isMono = false
    /// Raises quiet passages and lowers loud ones.
    var evensVolume = false

    static let pitchRange = -12...12

    init() {}

    /// Missing or damaged values fall back one by one.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isEqualizerEnabled = (try? values.decode(Bool.self, forKey: .isEqualizerEnabled)) ?? false
        gains = Self.valid(try? values.decode([Double].self, forKey: .gains)) ?? Self.flatGains
        customGains = Self.valid(try? values.decode([Double].self, forKey: .customGains))
        replayGain = (try? values.decode(ReplayGainMode.self, forKey: .replayGain)) ?? .off
        func number(_ key: CodingKeys, in range: ClosedRange<Int>) -> Int {
            min(max((try? values.decode(Int.self, forKey: key)) ?? 0, range.lowerBound), range.upperBound)
        }
        pitch = number(.pitch, in: Self.pitchRange)
        defaultPitch = number(.defaultPitch, in: Self.pitchRange)
        balance = number(.balance, in: -100...100)
        isMono = (try? values.decode(Bool.self, forKey: .isMono)) ?? false
        evensVolume = (try? values.decode(Bool.self, forKey: .evensVolume)) ?? false
    }

    var activeGains: [Double] { isEqualizerEnabled ? gains : Self.flatGains }

    /// For local files.
    var needsProcessing: Bool { activeGains != Self.flatGains || replayGain != .off }
    /// Also for streams.
    var needsOutputProcessing: Bool { pitch != 0 || balance != 0 || isMono || evensVolume }

    /// The preset matching the current bands. Nil means the listener's own setting.
    var preset: EqualizerPreset? {
        get { EqualizerPreset.allCases.first { $0.gains == gains } }
        set {
            if let newValue {
                if preset == nil { customGains = gains }
                gains = newValue.gains
            } else if let customGains {
                gains = customGains
            }
        }
    }

    var offersCustom: Bool { customGains != nil || preset == nil }

    private static func valid(_ gains: [Double]?) -> [Double]? {
        guard let gains, gains.count == flatGains.count, gains.allSatisfy(\.isFinite) else { return nil }
        return gains.map { min(max($0, AudioEffects.gainRange.lowerBound), AudioEffects.gainRange.upperBound) }
    }

    private static let key = "playback.sound"

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
