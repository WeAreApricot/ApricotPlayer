import Testing
@testable import ApricotPlayer

@MainActor struct PagedListTests {
    private struct Item: Identifiable, Sendable { let id: String }

    @MainActor private final class Source {
        var pages: [String: Result<PagedList<Item>.Page, ServiceError>] = [:]
        func page(_ next: String?) throws -> PagedList<Item>.Page { try pages[next ?? "first"]!.get() }
    }

    @Test func repeatedItemsKeepTheirOwnRows() async {
        let source = Source()
        source.pages["first"] = .success(.init(items: [Item(id: "a"), Item(id: "a"), Item(id: "b")], next: "2"))
        source.pages["2"] = .success(.init(items: [Item(id: "a")], next: nil))
        let list = PagedList<Item> { try source.page($0) }
        await list.start()
        #expect(list.rows.map(\.id) == ["a", "a#1", "b"])
        #expect(await list.more() == "a#2")
        #expect(list.next == nil)
        #expect(await list.more() == nil)
    }

    @Test func aFailedPageKeepsTheRowsAndIsRepeated() async {
        let source = Source()
        source.pages["first"] = .success(.init(items: [Item(id: "a")], next: "2"))
        source.pages["2"] = .failure(.offline)
        let list = PagedList<Item> { try source.page($0) }
        await list.start()
        #expect(await list.more() == nil)
        #expect(list.rows.count == 1)
        #expect(list.phase == .failed(ServiceError.offline.localizedDescription))
        source.pages["2"] = .success(.init(items: [Item(id: "b")], next: nil))
        #expect(await list.retry() == "b")
        #expect(list.rows.map(\.id) == ["a", "b"])
        #expect(list.phase == .loaded)
    }

    @Test func aFailedRefreshIsRepeatedFromTheStart() async {
        let source = Source()
        source.pages["first"] = .success(.init(items: [Item(id: "a")], next: nil))
        let list = PagedList<Item> { try source.page($0) }
        await list.start()
        source.pages["first"] = .failure(.busy)
        await list.refresh()
        #expect(list.rows.count == 1)
        source.pages["first"] = .success(.init(items: [Item(id: "b")], next: nil))
        #expect(await list.retry() == "b")
        #expect(list.rows.map(\.id) == ["b"])
    }
}
