import Foundation

/// The lists of the listening home, in the order they are shown.
enum HomeSection: CaseIterable {
    case resume, new, unfinished, later, recent

    var title: LocalizedStringResource {
        switch self {
        case .resume: "Nadaljuj"
        case .new: "Nove epizode"
        case .unfinished: "Nedokončano"
        case .later: "Poslušaj pozneje"
        case .recent: "Pred kratkim"
        }
    }

    /// The screen with the whole list and its name in the home.
    var whole: (screen: Destination, title: LocalizedStringResource)? {
        switch self {
        case .resume: nil
        case .new: (.newEpisodes, "Pokaži vse nove epizode")
        case .unfinished: (.unfinished, "Pokaži vse nedokončano")
        case .later: (.later, "Pokaži ves seznam za pozneje")
        case .recent: (.history, "Pokaži vso zgodovino")
        }
    }

    func rowID(_ track: Track) -> String { "\(self):\(track.id)" }
    var wholeID: String { "all:\(self)" }
}
