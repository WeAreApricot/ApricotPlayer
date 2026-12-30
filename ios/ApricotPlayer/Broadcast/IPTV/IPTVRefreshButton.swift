import SwiftUI

struct IPTVRefreshButton: ViewModifier {
    let session: IPTVSession
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Osveži seznam predvajanja", systemImage: "arrow.clockwise") { Task { await refresh() } }
                }
            }
            .refreshable { await refresh() }
            .errorAlert($errorMessage)
    }

    private func refresh() async {
        await session.refresh()
        errorMessage = session.announceRefresh()
    }
}
