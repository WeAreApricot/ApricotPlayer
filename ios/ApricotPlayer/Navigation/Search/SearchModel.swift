import Foundation
import Observation

/// Finds things on this iPhone while the user types, and online after Search is pressed.
/// A newer query cancels the older one, and a late answer never changes the list.
@MainActor @Observable
final class SearchModel {
    var scope = SearchScope.everywhere
    /// The query the local results belong to.
    private(set) var query = ""
    /// The query that was sent online; empty when none was.
    private(set) var onlineQuery = ""
    private(set) var phases: [SearchSection: LoadPhase] = [:]
    private(set) var hits: [SearchSection: [SearchHit]] = [:]
    private(set) var isSearching = false

    @ObservationIgnored private let corpus: @MainActor () -> SearchCorpus
    @ObservationIgnored private let catalogs: @MainActor () async -> [(source: IPTVSource, channels: [IPTVChannel])]
    @ObservationIgnored private let online: OnlineSearch
    @ObservationIgnored private let announce: @MainActor (String) -> Void
    @ObservationIgnored private var openCatalogs: [(source: IPTVSource, channels: [IPTVChannel])]?
    /// The query the running or finished local search was started for.
    @ObservationIgnored private var wanted = ""
    @ObservationIgnored private var local: Task<Void, Never>?
    @ObservationIgnored private var remote: [SearchSection: Task<Void, Never>] = [:]
    @ObservationIgnored private var summary: Task<Void, Never>?

    init(corpus: @escaping @MainActor () -> SearchCorpus,
         catalogs: @escaping @MainActor () async -> [(source: IPTVSource, channels: [IPTVChannel])],
         online: OnlineSearch = .live, announce: @escaping @MainActor (String) -> Void = BroadcastAnnouncement.post) {
        self.corpus = corpus
        self.catalogs = catalogs
        self.online = online
        self.announce = announce
    }

    /// Follows typing. Results of an older query stay until the new ones are ready.
    func type(_ text: String, delay: Duration = .milliseconds(300)) {
        let text = Self.clean(text)
        guard text != wanted else { return }
        cancelOnline(keeping: text)
        guard !text.isEmpty else { return clear() }
        search(text, delay: delay)
    }

    /// Searches everything in the present scope and says the outcome once.
    func submit(_ text: String) {
        let text = Self.clean(text)
        guard !text.isEmpty else { return clear() }
        cancelOnline(keeping: nil)
        search(text, delay: .zero)
        // An address is never sent to a search service.
        if !text.contains("://") {
            onlineQuery = text
            for section in scope.sections where section.isOnline { start(section, text) }
        }
        let work = [local].compactMap(\.self) + remote.values
        summary = Task {
            for task in work { await task.value }
            guard !Task.isCancelled else { return }
            announce(outcome)
        }
    }

    func retry(_ section: SearchSection) {
        if !onlineQuery.isEmpty { start(section, onlineQuery) }
    }

    /// Forgets everything, also the open catalogs, which can be large.
    func clear() {
        cancelOnline(keeping: nil)
        local?.cancel()
        local = nil
        isSearching = false
        wanted = ""
        query = ""
        hits = [:]
        openCatalogs = nil
    }

    private var outcome: String {
        let sections = scope.sections
        let own = sections.filter { !$0.isOnline }.reduce(0) { $0 + (hits[$1]?.count ?? 0) }
        guard !onlineQuery.isEmpty, sections.contains(where: \.isOnline) else { return String(localized: "Najdeno: \(own)") }
        let found = sections.filter(\.isOnline).reduce(0) { $0 + (hits[$1]?.count ?? 0) }
        let isIncomplete = sections.contains { if case .failed = phases[$0] { true } else { false } }
        return isIncomplete
            ? String(localized: "Najdeno pri tebi: \(own), na spletu: \(found). Nekateri viri niso odgovorili.")
            : String(localized: "Najdeno pri tebi: \(own), na spletu: \(found)")
    }

    private func search(_ text: String, delay: Duration) {
        local?.cancel()
        wanted = text
        isSearching = true
        let sections = SearchSection.allCases.filter { !$0.isOnline }
        local = Task {
            do {
                if delay > .zero { try await Task.sleep(for: delay) }
                if openCatalogs == nil {
                    let read = await catalogs()
                    try Task.checkCancellation()
                    openCatalogs = read
                }
                let found = try await corpus().search(text, sections: sections, catalogs: openCatalogs ?? [])
                try Task.checkCancellation()
                query = text
                for section in sections { hits[section] = found[section] }
                isSearching = false
            } catch { }
        }
    }

    private func start(_ section: SearchSection, _ text: String) {
        remote[section]?.cancel()
        phases[section] = .loading
        remote[section] = Task {
            do {
                let found = try await online.run(section, text)
                guard !Task.isCancelled else { return }
                hits[section] = found
                phases[section] = .loaded
            } catch {
                guard !Task.isCancelled else { return }
                hits[section] = []
                phases[section] = .failed(error.localizedDescription)
            }
        }
    }

    private func cancelOnline(keeping text: String?) {
        guard text == nil || text != onlineQuery else { return }
        summary?.cancel()
        remote.values.forEach { $0.cancel() }
        remote = [:]
        onlineQuery = ""
        for section in SearchSection.online {
            hits[section] = nil
            phases[section] = nil
        }
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
