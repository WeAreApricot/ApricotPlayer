import Foundation

enum ReplayGainMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off, track, album

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .off: "Izklopljeno"
        case .track: "Po posnetku"
        case .album: "Po albumu"
        }
    }
}
