import Foundation
import Observation

@MainActor @Observable
final class RecentSearches {
    private static let key = "search.recent"
    private static let limit = 10

    private(set) var items: [String]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.stringArray(forKey: Self.key) ?? []
    }

    func add(_ text: String) {
        // An address can carry a login.
        guard !text.isEmpty, !text.contains("://") else { return }
        items = Array(([text] + items.filter { $0.localizedCaseInsensitiveCompare(text) != .orderedSame }).prefix(Self.limit))
        defaults.set(items, forKey: Self.key)
    }

    func remove(_ text: String) {
        items.removeAll { $0 == text }
        defaults.set(items, forKey: Self.key)
    }

    func removeAll() {
        items = []
        defaults.removeObject(forKey: Self.key)
    }
}
