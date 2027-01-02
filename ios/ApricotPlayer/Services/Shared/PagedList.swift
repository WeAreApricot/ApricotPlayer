import Foundation

/// A list that an online service gives page by page.
@MainActor @Observable
final class PagedList<Item: Identifiable & Sendable> where Item.ID == String {
    struct Page: Sendable {
        var items: [Item]
        /// What to ask for next, or `nil` on the last page.
        var next: String?
    }

    /// The same item can be on a playlist twice, so a row has its own id.
    struct Row: Identifiable {
        let id: String
        let item: Item
    }

    private(set) var rows: [Row] = []
    private(set) var phase = LoadPhase.idle
    private(set) var next: String?
    private(set) var isLoadingMore = false

    var items: [Item] { rows.map(\.item) }

    @ObservationIgnored private let load: @MainActor (String?) async throws -> Page
    @ObservationIgnored private var counts: [String: Int] = [:]
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var failedMore = false

    init(load: @escaping @MainActor (String?) async throws -> Page) { self.load = load }

    /// Loads the first page once. Coming back to the screen keeps what is already there,
    /// but not a load that was cancelled and has not ended yet.
    func start() async {
        guard phase == .idle || phase == .loading else { return }
        await refresh()
    }

    func refresh() async {
        run += 1
        let current = run
        phase = .loading
        isLoadingMore = false
        do {
            let page = try await load(nil)
            guard current == run else { return }
            rows = []
            counts = [:]
            add(page)
        } catch {
            fail(error, run: current, more: false)
        }
    }

    /// Loads the next page and returns the id of its first row.
    func more() async -> String? {
        guard let next, !isLoadingMore else { return nil }
        let current = run
        isLoadingMore = true
        defer { if current == run { isLoadingMore = false } }
        do {
            let page = try await load(next)
            guard current == run else { return nil }
            let count = rows.count
            add(page)
            return rows.count > count ? rows[count].id : nil
        } catch {
            fail(error, run: current, more: true)
            return nil
        }
    }

    /// Repeats what failed and returns the id of the first row it brought.
    func retry() async -> String? {
        if failedMore { return await more() }
        await refresh()
        return phase == .loaded ? rows.first?.id : nil
    }

    private func add(_ page: Page) {
        rows += page.items.map { item in
            let count = counts[item.id, default: 0]
            counts[item.id] = count + 1
            return Row(id: count == 0 ? item.id : "\(item.id)#\(count)", item: item)
        }
        next = page.next
        phase = .loaded
    }

    private func fail(_ error: any Error, run current: Int, more: Bool) {
        guard current == run else { return }
        failedMore = more
        // The screen was closed. It starts again when it comes back.
        if error is CancellationError || Task.isCancelled {
            phase = rows.isEmpty ? .idle : .loaded
        } else {
            phase = .failed(error.localizedDescription)
        }
    }
}
