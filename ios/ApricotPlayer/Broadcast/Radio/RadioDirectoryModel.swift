import Foundation
import Observation

@MainActor @Observable
final class RadioDirectoryModel {
    let directory: RadioDirectory
    private(set) var entries: [RadioDirectoryEntry] = []
    private(set) var phase = LoadPhase.idle
    private(set) var hasMore = false

    @ObservationIgnored private let client: RadioClient
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private var allCountries: [RadioDirectoryEntry] = []
    @ObservationIgnored private var search: String?
    @ObservationIgnored private var offset = 0
    @ObservationIgnored private var generation = 0

    init(directory: RadioDirectory, client: RadioClient, locale: Locale = .current) {
        self.directory = directory
        self.client = client
        self.locale = locale
    }

    func load(search text: String, again: Bool = false) async {
        guard again || search != text.trimmed || phase == .idle else { return }
        search = text.trimmed
        generation += 1
        if directory == .countries, !allCountries.isEmpty, !again {
            showCountries()
            return
        }
        phase = .loading
        await read(from: 0)
    }

    func loadMore() async -> Int {
        guard hasMore, phase != .loading else { return 0 }
        let before = entries.count
        phase = .loading
        await read(from: offset)
        return max(0, entries.count - before)
    }

    private func read(from start: Int) async {
        let current = generation
        do {
            let page = try await client.directory(directory, search: search ?? "", offset: start)
            guard current == generation else { return }
            if directory == .countries {
                allCountries = page
                showCountries()
                return
            }
            var known = Set(start == 0 ? [] : entries.map(\.id))
            let added = page.filter { !$0.name.isEmpty && known.insert($0.id).inserted }
            entries = start == 0 ? added : entries + added
            offset = start + page.count
            hasMore = page.count >= RadioClient.pageSize
            phase = .loaded
        } catch {
            guard current == generation else { return }
            phase = error is CancellationError ? (entries.isEmpty ? .idle : .loaded) : .failed(error.localizedDescription)
        }
    }

    /// Countries by their name in the user's language, found also by the
    /// catalog's English name.
    private func showCountries() {
        let text = search ?? ""
        var known = Set<String>()
        entries = allCountries.compactMap { entry -> RadioDirectoryEntry? in
            guard entry.countryCode.count == 2 else { return nil }
            var shown = entry
            shown.name = locale.localizedString(forRegionCode: entry.countryCode) ?? entry.name
            guard text.isEmpty || shown.name.localizedStandardContains(text) || entry.name.localizedStandardContains(text),
                known.insert(entry.countryCode).inserted
            else { return nil }
            return shown
        }
        .sorted { $0.name.compare($1.name, locale: locale) == .orderedAscending }
        hasMore = false
        phase = .loaded
    }
}
