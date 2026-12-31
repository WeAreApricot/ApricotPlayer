import Foundation

enum EqualizerPreset: String, CaseIterable, Identifiable, Sendable {
    case flat, speech, bass, treble, night

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .flat: "Brez sprememb"
        case .speech: "Razločnejši govor"
        case .bass: "Več nizkih tonov"
        case .treble: "Več visokih tonov"
        case .night: "Nočno poslušanje"
        }
    }

    var gains: [Double] {
        switch self {
        case .flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .speech: [-10, -8, -6, -4, -2, -1, 0, 1, 2, 4, 5, 4, 2, 0, -2]
        case .bass: [6, 6, 5, 4, 3, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .treble: [0, 0, 0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 6]
        case .night: [-12, -10, -8, -5, -3, -1, 0, 1, 2, 2, 1, 0, -2, -4, -6]
        }
    }
}
