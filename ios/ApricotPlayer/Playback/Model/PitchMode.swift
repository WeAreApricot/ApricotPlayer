import AVFoundation

/// How pitch behaves when the speed changes.
enum PitchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case speech, music, natural

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .speech: "Govor, ohrani višino"
        case .music: "Glasba, ohrani višino"
        case .natural: "Višina se spreminja s hitrostjo"
        }
    }

    var algorithm: AVAudioTimePitchAlgorithm {
        switch self {
        case .speech: .timeDomain
        case .music: .spectral
        case .natural: .varispeed
        }
    }
}
