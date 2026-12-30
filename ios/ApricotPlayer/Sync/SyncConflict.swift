import Foundation

struct SyncConflict: Identifiable, Sendable {
    enum Choice: Hashable, Sendable { case later, phone, computer, both }

    let id: SyncKey
    let title: String
    let phone: SyncValue?
    let computer: SyncValue?

    /// Two versions of a playlist can be joined without losing an entry.
    var joined: SyncValue? {
        guard case .playlist(let here)? = phone, case .playlist(let there)? = computer else { return nil }
        let known = Set(there)
        return .playlist(there + here.filter { !known.contains($0) })
    }

    /// Joining is only possible while both versions exist.
    func decision(in choices: [SyncKey: Choice]) -> Choice {
        let choice = choices[id] ?? .later
        return choice == .both && joined == nil ? .later : choice
    }

    func value(for choice: Choice) -> SyncValue? {
        switch choice {
        case .later: nil
        case .phone: phone
        case .computer: computer
        case .both: joined
        }
    }
}
