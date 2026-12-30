import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
final class SmartListStoreTests {
    private let file = URL.temporaryDirectory.appending(path: "smart-\(UUID().uuidString).json")

    deinit { try? FileManager.default.removeItem(at: file) }

    @Test func listsAreSavedReplacedAndDeleted() throws {
        let store = SmartListStore(file: file)
        var list = SmartList(name: "Dolge", rules: [SmartRule(field: .minutes, number: 30)], order: .longest, limit: nil)
        #expect(store.save(list))
        list.name = "Zelo dolge"
        #expect(store.save(list))
        #expect(SmartListStore(file: file).lists == [list])
        #expect(store.delete(list.id))
        #expect(SmartListStore(file: file).lists.isEmpty)
    }

    @Test func anUnreadableFileIsNotOverwritten() throws {
        let damaged = Data("[{\"rules\": 1}]".utf8)
        try damaged.write(to: file)
        let store = SmartListStore(file: file)
        #expect(store.message != nil)
        #expect(store.save(SmartList(name: "Nov")) == false)
        #expect(store.lists.isEmpty)
        #expect(try Data(contentsOf: file) == damaged)
    }
}
