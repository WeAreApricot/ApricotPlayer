import SwiftUI

/// Signs out here or cancels the whole permission at Google, which the sync shares.
struct YouTubeSignOutButton: View {
    @State private var isAsking = false
    @State private var message: String?
    let account: ServiceAccount

    var body: some View {
        Button("Odjava", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { isAsking = true }
            .confirmationDialog("Odjava iz YouTuba", isPresented: $isAsking, titleVisibility: .visible) {
                Button("Odjavi ta iPhone") {
                    finish {
                        try account.signOut()
                        return true
                    }
                }
                Button("Prekliči dostop pri Googlu", role: .destructive) { finish { try await account.revoke() } }
            } message: {
                Text("Preklic pri Googlu velja za ves ApricotPlayer. Ustavi lahko tudi sinhronizacijo z Google Drive na tvojih napravah.")
            }
            .errorAlert($message)
    }

    private func finish(_ work: @escaping () async throws -> Bool) {
        Task {
            do {
                guard try await work() else { return }
                Announcer.post(String(localized: "Povezava je prekinjena"), isUrgent: true)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
