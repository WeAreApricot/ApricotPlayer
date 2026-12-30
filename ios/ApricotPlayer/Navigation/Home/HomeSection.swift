import Foundation

/// The lists of the listening home, in the order they are shown.
enum HomeSection: String, CaseIterable {
    case resume, new, unfinished, later, notices, shortcuts, recent

    static let orderKey = "listeningHomeOrder"

    static func ordered(_ saved: String) -> [Self] {
        var seen = Set<Self>()
        let selected = saved.split(separator: ",").compactMap { Self(rawValue: String($0)) }
        return (selected + allCases).filter { seen.insert($0).inserted }
    }

    var title: LocalizedStringResource {
        switch self {
        case .resume: "Nadaljuj"
        case .new: "Nove epizode"
        case .unfinished: "Nedokončano"
        case .later: "Poslušaj pozneje"
        case .notices: "Obvestila"
        case .shortcuts: "Bližnjice"
        case .recent: "Pred kratkim"
        }
    }

    /// The screen with the whole list and its name in the home.
    var whole: (screen: Destination, title: LocalizedStringResource)? {
        switch self {
        case .resume, .notices, .shortcuts: nil
        case .new: (.newEpisodes, "Pokaži vse nove epizode")
        case .unfinished: (.unfinished, "Pokaži vse nedokončano")
        case .later: (.later, "Pokaži ves seznam za pozneje")
        case .recent: (.history, "Pokaži vso zgodovino")
        }
    }

    func rowID(_ track: Track) -> String { "\(self):\(track.id)" }
    var wholeID: String { "all:\(self)" }
}
