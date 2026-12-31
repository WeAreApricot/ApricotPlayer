/// The user's shortcuts are kept as one text of names, separated by commas.
extension Destination {
    static let defaultShortcuts = "files,podcasts,radio,later"

    static func shortcuts(in pinned: String) -> [Destination] {
        pinned.split(separator: ",").compactMap { Destination(rawValue: String($0)) }
    }

    static func toggling(_ destination: Destination, in pinned: String) -> String {
        var list = shortcuts(in: pinned)
        if list.contains(destination) { list.removeAll { $0 == destination } } else { list.append(destination) }
        return list.map(\.rawValue).joined(separator: ",")
    }
}
