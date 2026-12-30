import SwiftUI

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ImportFlow.self) private var importer
    @State private var presentingPlayer = false
    @AccessibilityFocusState(for: .voiceOver) private var titleFocus: Bool

    var body: some View {
        @Bindable var flow = importer
        TabView {
            Tab("Poslušaj", systemImage: "headphones") { LibraryHome(home: true) }
            Tab("Knjižnica", systemImage: "books.vertical") { LibraryHome(home: false) }
            Tab("Prenosi", systemImage: "arrow.down.circle") {
                NavigationStack { DownloadsView() }
            }
            Tab("Iskanje", systemImage: "magnifyingglass", role: .search) { GlobalSearch() }
        }
        .tabViewBottomAccessory {
            if let track = player.current {
                HStack {
                    Button { presentingPlayer = true } label: {
                        HStack {
                            Image(systemName: "waveform").foregroundStyle(.tint)
                            Text(track.title).font(.headline).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Odpri predvajalnik, \(track.title)")
                    .accessibilityFocused($titleFocus)
                    .accessibilityActions {
                        if player.canGoNext { Button("Naslednja vsebina") { player.next() } }
                        if player.canSeek { Button("Dodaj zaznamek") { player.addBookmark() } }
                    }
                    Button(player.isPlaying ? "Premor" : "Predvajaj", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                        player.toggle()
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .padding(.horizontal)
            }
        }
        .sheet(isPresented: $presentingPlayer, onDismiss: { if player.current != nil { titleFocus = true } }) {
            PlayerView()
        }
        .sheet(isPresented: $flow.link) { LinkEntry() }
        .fileImporter(isPresented: $flow.picking, allowedContentTypes: flow.mode.types, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): importer.receive(urls, into: library, player: player, play: flow.playAfterImport)
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .overlay(alignment: .top) {
            if importer.busy {
                ProgressView("Uvažam datoteke").padding().background(.regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .alert("ApricotPlayer", isPresented: Binding(get: { library.message != nil && !presentingPlayer }, set: { if !$0 { library.message = nil } })) {
            Button("V redu") { library.message = nil }
        } message: { Text(library.message ?? "") }
        .accessibilityAction(.magicTap) { if player.current != nil { player.toggle() } }
        .tint(Color("Accent"))
    }
}
