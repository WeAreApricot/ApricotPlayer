import SwiftUI

/// Folders played in place. Adding one never copies its files.
struct FoldersView: View {
    @State private var store = FolderStore.shared
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var isPicking = false
    /// Kept apart from `isPicking`, which the system clears before it hands over the result.
    @State private var pick = FolderPick.new
    @State private var removing: FolderSource?
    @State private var errorText: String?
    @AccessibilityFocusState private var isAddFocused: Bool

    var body: some View {
        let sources = store.visible
        ReturningList(rowIDs: sources.map(\.rowID)) { navigator in
            Section {
                Button("Dodaj mapo", systemImage: "folder.badge.plus") { choose(.new) }
                    .accessibilityFocused($isAddFocused)
                    .onChange(of: isPicking) { _, isOpen in
                        if !isOpen, pick == .new { isAddFocused = true }
                    }
            } footer: {
                Text("Izberi mapo na iPhonu, v iCloud Drivu, na strežniku SMB ali pri drugem ponudniku v aplikaciji Datoteke. Posnetki se predvajajo iz mape in se ne kopirajo v knjižnico. Nekateri ponudniki izbire cele mape ne dovolijo. Takrat uporabi uvoz datotek.")
            }
            if let message = errorText ?? store.message { Section { Text(message) } }
            if sources.isEmpty {
                ContentUnavailableView("Ni dodanih map", systemImage: "externaldrive")
            } else {
                Section("Mape") {
                    ForEach(sources) { row($0, navigator) }
                }
            }
        } screen: { (entry: FolderEntry) in
            FolderEntryView(entry: entry)
        }
        .navigationTitle("Mape brez kopiranja")
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder], onCompletion: chosen)
        .confirmationDialog(
            removing.map { String(localized: "Odstranim mapo »\($0.name)« s seznama?") } ?? "",
            isPresented: $removing.isPresent, titleVisibility: .visible, presenting: removing
        ) { source in
            Button("Odstrani s seznama", role: .destructive) { store.hide(source.id) }
        } message: { _ in
            Text("Datoteke ostanejo na svojem mestu. Ohranijo se tudi položaji in zaznamki. Ko isto mapo dodaš znova, so spet na voljo.")
        }
    }

    private func row(_ source: FolderSource, _ navigator: ListNavigator<FolderEntry>) -> some View {
        OpenRow(title: source.name, symbol: "externaldrive", detail: source.last?.title ?? "") {
            navigator.open(FolderEntry(location: FolderLocation(source: source.id), kind: .folder), from: source.rowID)
        }
        .frame(minHeight: 44)
        .accessibilityFocused(navigator.focus, equals: source.rowID)
        .id(source.rowID)
        .contextMenu { actions(source, navigator) }
        .accessibilityActions { actions(source, navigator) }
        .onChange(of: isPicking) { _, isOpen in
            if !isOpen, pick == .again(source.id) { navigator.focus.wrappedValue = source.rowID }
        }
    }

    @ViewBuilder private func actions(_ source: FolderSource, _ navigator: ListNavigator<FolderEntry>) -> some View {
        if let last = source.last {
            Button("Nadaljuj \(last.title)", systemImage: "play") { player.play(last) }
        }
        Button("Izberi mapo znova", systemImage: "arrow.clockwise") { choose(.again(source.id)) }
        Button("Odstrani s seznama", systemImage: "minus.circle", role: .destructive) {
            navigator.willRemove(source.rowID)
            removing = source
        }
    }

    private func choose(_ purpose: FolderPick) {
        pick = purpose
        isPicking = true
    }

    private func chosen(_ result: Result<URL, any Error>) {
        let purpose = pick
        errorText = nil
        Task {
            do {
                let url = try result.get()
                switch purpose {
                case .new:
                    try await store.add(url)
                    library.announce(String(localized: "Mapa je dodana"))
                case .again(let id):
                    try await store.choose(url, for: id)
                    library.announce(String(localized: "Mapa je spet dostopna"))
                }
            } catch {
                errorText = error.localizedDescription
                library.announce(error.localizedDescription)
            }
        }
    }
}

extension FolderSource {
    var rowID: String { id.uuidString }
}
