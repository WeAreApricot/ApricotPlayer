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
        var remaining = there.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let extra = here.filter { address in
            guard let count = remaining[address], count > 0 else { return true }
            remaining[address] = count - 1
            return false
        }
        return .playlist(there + extra)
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
