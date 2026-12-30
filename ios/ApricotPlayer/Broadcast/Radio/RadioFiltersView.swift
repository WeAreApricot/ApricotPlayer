import SwiftUI

/// Filters of one list and of all lists.
struct RadioFiltersView: View {
    let list: RadioList?
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var global: RadioFilters
    @State private var local: RadioFilters
    @State private var isForAllLists: Bool
    @State private var errorMessage: String?

    init(list: RadioList?, saved: @escaping () -> Void = {}) {
        self.list = list
        self.saved = saved
        let store = RadioStore.shared
        _global = State(initialValue: store.library.globalFilters)
        _local = State(initialValue: list.map(store.filters) ?? RadioFilters())
        _isForAllLists = State(initialValue: list == nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if list != nil {
                    Picker("Uporabi za", selection: $isForAllLists) {
                        Text("Samo ta seznam").tag(false)
                        Text("Vsi seznami radia").tag(true)
                    }
                }
                RadioFilterFields(filters: isForAllLists ? $global : $local)
                Section {
                    Button("Počisti prikazane filtre", systemImage: "xmark.circle", action: clear)
                }
            }
            .navigationTitle(list == nil ? "Filtri za vse sezname" : "Filtri radia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Uporabi", action: save) }
            }
            .errorAlert($errorMessage)
        }
    }

    private func clear() {
        if isForAllLists { global = RadioFilters() } else { local = RadioFilters() }
        BroadcastAnnouncement.post(String(localized: "Filtri so počiščeni."))
    }

    private func save() {
        guard global.isBitrateOrderValid, local.isBitrateOrderValid else {
            errorMessage = String(localized: "Najvišja bitna hitrost ne sme biti nižja od najnižje.")
            return
        }
        do {
            try RadioStore.shared.setFilters(global: global, local: local, for: list)
            dismiss()
            saved()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
