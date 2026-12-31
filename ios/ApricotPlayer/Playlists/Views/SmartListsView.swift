import SwiftUI

/// The built-in smart lists and those of the user.
struct SmartListsView: View {
    @State private var store = SmartListStore.shared
    @State private var opened: SmartList?
    @State private var editing: SmartList?
    @State private var deleting: SmartList?
    @State private var origin: ReturnTarget<UUID>?
    @AccessibilityFocusState private var focus: UUID?

    var body: some View {
        List {
            Section("Pripravljeni") {
                ForEach(SmartList.builtIn) { list in
                    SmartListRow(list: list, focus: $focus) { open(list) }
                }
            }
            Section("Moji pametni seznami") {
                ForEach(store.lists) { list in
                    SmartListRow(list: list, focus: $focus) { open(list) }
                        .swipeActions {
                            Button("Izbriši", systemImage: "trash") { deleting = list }.tint(.red)
                            Button("Uredi pravila", systemImage: "slider.horizontal.3") { edit(list) }.tint(.indigo)
                        }
                        .contextMenu {
                            Button("Uredi pravila", systemImage: "slider.horizontal.3") { edit(list) }
                            Button("Izbriši", systemImage: "trash", role: .destructive) { deleting = list }
                        }
                }
                Button("Nov pametni seznam", systemImage: "plus") { editing = SmartList(rules: [SmartRule()]) }
            }
        }
        .navigationTitle("Pametni seznami")
        .navigationDestination(item: $opened) { SmartListView(list: $0, store: store) }
        .onChange(of: opened) { _, list in
            if list == nil { comeBack() }
        }
        .sheet(item: $editing, onDismiss: comeBack) { list in
            SmartListEditor(list: list, store: store)
        }
        .alert("Izbrišem pametni seznam?", item: $deleting) { list in
            Button("Izbriši", role: .destructive) { delete(list) }
            Button("Prekliči", role: .cancel) {}
        } message: { list in
            Text("Izbrisana bodo pravila seznama \(list.name). Posnetki ostanejo v knjižnici.")
        }
        .smartListMessage(store)
    }

    private var order: [UUID] { (SmartList.builtIn + store.lists).map(\.id) }

    private func open(_ list: SmartList) {
        origin = ReturnTarget(source: list.id, order: order)
        opened = list
    }

    private func edit(_ list: SmartList) {
        origin = ReturnTarget(source: list.id, order: order)
        editing = list
    }

    /// Returns VoiceOver to the row that opened a screen, unless the system already did.
    private func comeBack() {
        guard let target = origin else { return }
        origin = nil
        if focus == nil { focus = target.resolve(in: order) }
    }

    private func delete(_ list: SmartList) {
        let target = ReturnTarget(source: list.id, order: order)
        if store.delete(list.id) { focus = target.resolve(in: order) }
    }
}
