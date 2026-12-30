import SwiftUI

/// Edits the name, rules, order and limit of a smart list.
struct SmartListEditor: View {
    let store: SmartListStore
    let saved: (SmartList) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SmartList
    @State private var hasLimit: Bool
    @State private var limit: Int
    @State private var problem: String?
    @AccessibilityFocusState private var isProblemFocused: Bool
    private let original: SmartList

    init(list: SmartList, store: SmartListStore, saved: @escaping (SmartList) -> Void = { _ in }) {
        self.store = store
        self.saved = saved
        original = list
        _draft = State(initialValue: list)
        _hasLimit = State(initialValue: list.limit != nil)
        _limit = State(initialValue: list.limit ?? 50)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .accessibilityFocused($isProblemFocused)
                }
                Section {
                    TextField("Ime pametnega seznama", text: $draft.name)
                    Picker("Posnetek mora ustrezati", selection: $draft.matchesAll) {
                        Text("vsem pravilom").tag(true)
                        Text("vsaj enemu pravilu").tag(false)
                    }
                }
                ForEach($draft.rules) { $rule in
                    SmartRuleSection(rule: $rule, number: number(of: rule)) { remove(rule) }
                }
                Section {
                    Button("Dodaj pravilo", systemImage: "plus") { draft.rules.append(SmartRule()) }
                } footer: {
                    if draft.rules.isEmpty { Text("Brez pravil seznam vsebuje vse posnetke.") }
                }
                Section("Vrstni red in dolžina") {
                    Picker("Vrstni red", selection: $draft.order) {
                        ForEach(SmartOrder.allCases) { Text($0.name).tag($0) }
                    }
                    Toggle("Omeji število posnetkov", isOn: $hasLimit)
                    if hasLimit {
                        Stepper("Največ \(PlaylistText.tracks(limit))", value: $limit, in: 5...500, step: 5)
                    }
                }
            }
            .navigationTitle(original.name.isEmpty ? "Nov pametni seznam" : "Uredi pravila")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shrani", action: save)
                }
            }
        }
        .interactiveDismissDisabled(result != original)
    }

    private var result: SmartList {
        var list = draft
        list.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        list.limit = hasLimit ? limit : nil
        return list
    }

    private func number(of rule: SmartRule) -> Int {
        (draft.rules.firstIndex { $0.id == rule.id } ?? 0) + 1
    }

    private func remove(_ rule: SmartRule) {
        draft.rules.removeAll { $0.id == rule.id }
    }

    private func save() {
        let list = result
        if list.name.isEmpty {
            show(String(localized: "Vpiši ime pametnega seznama."))
        } else if let index = list.rules.firstIndex(where: { !$0.isComplete }) {
            show(list.rules[index].field == .tempo
                ? String(localized: "Pravilo \(index + 1): tempo mora biti večji od 0, zgornja meja pa ne sme biti nižja od spodnje.")
                : String(localized: "Pravilo \(index + 1) še nima vrednosti."))
        } else if store.save(list) {
            saved(list)
            dismiss()
        } else {
            show(store.message ?? String(localized: "Pametnega seznama ni mogoče shraniti."))
            store.message = nil
        }
    }

    private func show(_ text: String) {
        problem = text
        isProblemFocused = true
    }
}
