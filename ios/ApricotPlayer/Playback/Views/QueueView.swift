import SwiftUI

struct QueueView: View {
    @Environment(Player.self) private var player
    @AccessibilityFocusState private var focusedEntry: UUID?
    @State private var isConfirmingClear = false

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(player.queue.entries.enumerated(), id: \.element.id) { index, entry in
                    QueueRow(entry: entry, index: index, focusedEntry: $focusedEntry)
                }
                .onMove(perform: player.moveEntries)
                .onDelete(perform: delete)
            }
            .onAppear {
                proxy.scrollTo(player.queue.currentID, anchor: .center)
            }
        }
        .overlay {
            if player.queue.entries.isEmpty {
                ContentUnavailableView(
                    "Vrsta je prazna",
                    systemImage: "list.bullet",
                    description: Text("Pri posnetku izberi Dodaj v vrsto ali Predvajaj naslednje.")
                )
            }
        }
        .navigationTitle("Čakalna vrsta")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                EditButton()
                    .disabled(player.queue.entries.isEmpty)
                QueueMenu(isConfirmingClear: $isConfirmingClear)
            }
        }
        .confirmationDialog("Počistim celotno vrsto?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
            Button("Počisti vrsto", role: .destructive, action: player.clearQueue)
        } message: {
            Text("Predvajanje se ustavi. Posnetki ostanejo v knjižnici.")
        }
    }

    private func delete(at offsets: IndexSet) {
        player.removeEntries(Set(offsets.map { player.queue.entries[$0].id }))
    }
}
