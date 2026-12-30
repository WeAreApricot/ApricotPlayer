import Foundation

struct PlaybackPreferences: Codable, Equatable, Sendable {
    /// Limited to lengths for which the system has a numbered skip symbol.
    static let skipChoices = [5, 10, 15, 30, 45, 60, 90]
    static let sliderStepChoices = [10, 30, 60, 300, 600]
    static let rewindChoices = [0, 2, 5, 10, 15, 30]
    static let rateRange = 0.5...3.0
    static let boostChoices = [0, 3, 6, 9]

    var skipBack = 15
    var skipForward = 30
    var sliderStep = 30
    var rate = 1.0
    var pitch = PitchMode.speech
    var remembersPosition = true
    var rewindAfterPause = 2
    var skipIntro = 0
    var skipOutro = 0
    var remainingAtRate = true
    var skipsSilence = false
    var voiceBoost = 0
    var lockScreenSkips = true
    var fadesBeforeSleep = true
    var readsSubtitles = false
    var advancesAutomatically = true
    var repeatMode = RepeatMode.off

    init() {}

    /// Missing or unknown values fall back one by one, so a new setting never resets the others.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ target: inout Value) {
            if let value = try? values.decode(Value.self, forKey: key) { target = value }
        }
        read(.skipBack, &skipBack)
        read(.skipForward, &skipForward)
        read(.sliderStep, &sliderStep)
        read(.rate, &rate)
        read(.pitch, &pitch)
        read(.remembersPosition, &remembersPosition)
        read(.rewindAfterPause, &rewindAfterPause)
        read(.skipIntro, &skipIntro)
        read(.skipOutro, &skipOutro)
        read(.remainingAtRate, &remainingAtRate)
        read(.skipsSilence, &skipsSilence)
        read(.voiceBoost, &voiceBoost)
        read(.lockScreenSkips, &lockScreenSkips)
        read(.fadesBeforeSleep, &fadesBeforeSleep)
        read(.readsSubtitles, &readsSubtitles)
        read(.advancesAutomatically, &advancesAutomatically)
        read(.repeatMode, &repeatMode)
        rate = min(max(rate, Self.rateRange.lowerBound), Self.rateRange.upperBound)
    }

    private static let key = "playback.preferences"

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
