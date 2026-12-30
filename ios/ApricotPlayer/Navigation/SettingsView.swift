import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @AppStorage("pinned") private var pinned = "files,podcasts,radio,later"
    @State private var clearing = false
    var body: some View {
        @Bindable var library = library
        Form {
            Section {
                NavigationLink("Predvajanje in govor") { PlaybackSettingsView() }
                NavigationLink("Bližnjice na začetnem zaslonu") { ShortcutEditor(pinned: $pinned) }
                NavigationLink("Sinhronizacija z računalnikom") { SyncView() }
            }
            Section("Zasebnost") {
                Toggle("Shranjuj zgodovino poslušanja", isOn: $library.keepsHistory)
                Button("Počisti zgodovino", role: .destructive) { clearing = true }
                    .confirmationDialog("Počistim zgodovino?", isPresented: $clearing) {
                        Button("Počisti", role: .destructive) { library.clearHistory() }
                    }
            }
            Section("O aplikaciji") {
                LabeledContent("ApricotPlayer", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                Link("Spletna stran projekta", destination: URL(string: "https://weareapricot.github.io/ApricotPlayer/")!)
                Link("Zasebnost", destination: URL(string: "https://weareapricot.github.io/ApricotPlayer/privacy.html")!)
                ShareLink(item: report) { Label("Deli diagnostiko", systemImage: "square.and.arrow.up") }
            }
        }
        .navigationTitle("Nastavitve")
    }

    private var report: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return "ApricotPlayer \(version) • iOS \(UIDevice.current.systemVersion) • \(Locale.current.identifier)"
    }
}

private struct ShortcutEditor: View {
    @Binding var pinned: String
    private var items: [Destination] {
        pinned.split(separator: ",").compactMap { Destination(rawValue: String($0)) }
    }
    var body: some View {
        List {
            Section("Pripeto") {
                ForEach(items) { entry in
                    Button(entry.name, systemImage: "minus.circle") { save(items.filter { $0 != entry }) }
                        .accessibilityHint("Odstrani bližnjico")
                        .accessibilityActions {
                            if entry != items.first { Button("Premakni višje") { move(entry, by: -1) } }
                            if entry != items.last { Button("Premakni nižje") { move(entry, by: 1) } }
                        }
                }
                .onMove { indices, offset in
                    var ordered = items
                    ordered.move(fromOffsets: indices, toOffset: offset)
                    save(ordered)
                }
            }
            Section("Dodaj bližnjico") {
                ForEach(Destination.allCases.filter { $0 != .settings && !items.contains($0) }) { entry in
                    Button(entry.name, systemImage: "plus.circle") { save(items + [entry]) }
                }
            }
        }
        .toolbar { EditButton() }
        .navigationTitle("Bližnjice")
    }
    private func move(_ entry: Destination, by amount: Int) {
        var list = items
        guard let index = list.firstIndex(of: entry), list.indices.contains(index + amount) else { return }
        list.swapAt(index, index + amount)
        save(list)
        AccessibilityNotification.Announcement("Mesto \(index + amount + 1) od \(list.count)").post()
    }
    private func save(_ items: [Destination]) { pinned = items.map(\.rawValue).joined(separator: ",") }
}
