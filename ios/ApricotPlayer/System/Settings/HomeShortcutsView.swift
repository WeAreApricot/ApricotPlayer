import SwiftUI

/// Chooses and orders the shortcuts on the listening home. A row keeps VoiceOver focus while it moves between the two lists.
struct HomeShortcutsView: View {
    @AppStorage("pinned") private var pinned = Destination.defaultShortcuts
    @AccessibilityFocusState private var focus: Destination?

    private var items: [Destination] { Destination.shortcuts(in: pinned) }

    var body: some View {
        let items = items
        List {
            HomeSectionOrder()
            Section {
                ForEach(items) { entry in
                    Button(String(localized: entry.name), systemImage: "minus.circle") { remove(entry) }
                        .accessibilityHint("Odstrani bližnjico")
                        .accessibilityActions {
                            if entry != items.first { Button("Premakni višje") { move(entry, by: -1) } }
                            if entry != items.last { Button("Premakni nižje") { move(entry, by: 1) } }
                        }
                        .accessibilityFocused($focus, equals: entry)
                }
                .onMove { indices, offset in
                    var list = items
                    list.move(fromOffsets: indices, toOffset: offset)
                    save(list)
                }
            } header: {
                Text("Na začetnem zaslonu")
            } footer: {
                if items.isEmpty { Text("Ni izbranih bližnjic.") }
            }
            Section("Dodaj bližnjico") {
                ForEach(Destination.allCases.filter { $0 != .settings && !items.contains($0) }) { entry in
                    Button(String(localized: entry.name), systemImage: "plus.circle") { add(entry) }
                        .accessibilityHint("Doda bližnjico")
                        .accessibilityFocused($focus, equals: entry)
                }
            }
        }
        .toolbar { EditButton() }
        .navigationTitle("Uredi začetni zaslon")
    }

    private func add(_ entry: Destination) {
        let others = Destination.allCases.filter { $0 != .settings && !items.contains($0) }
        save(items + [entry])
        focusNeighbour(of: entry, in: others)
        Announcer.post(String(localized: "Bližnjica dodana"), short: String(localized: "Dodano"))
    }

    private func remove(_ entry: Destination) {
        let old = items
        save(old.filter { $0 != entry })
        focusNeighbour(of: entry, in: old)
        Announcer.post(String(localized: "Bližnjica odstranjena"), short: String(localized: "Odstranjeno"))
    }

    /// The used row leaves its list, so focus goes to the next one there.
    private func focusNeighbour(of entry: Destination, in list: [Destination]) {
        guard let index = list.firstIndex(of: entry) else { return }
        focus = list.dropFirst(index + 1).first ?? list.prefix(index).last ?? entry
    }

    private func move(_ entry: Destination, by amount: Int) {
        var list = items
        guard let index = list.firstIndex(of: entry), list.indices.contains(index + amount) else { return }
        list.swapAt(index, index + amount)
        save(list)
        focus = entry
        Announcer.post(String(localized: "Mesto \(index + amount + 1) od \(list.count)"))
    }

    private func save(_ items: [Destination]) { pinned = items.map(\.rawValue).joined(separator: ",") }
}
