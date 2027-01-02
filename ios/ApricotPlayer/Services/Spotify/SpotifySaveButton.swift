import SwiftUI

/// Saves an item to the user's Spotify library or takes it out.
struct SpotifySaveButton: View {
    @State private var isSaved: Bool?
    @State private var message: String?
    let item: SpotifyItem

    var body: some View {
        Button(isSaved == true ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene", systemImage: isSaved == true ? "heart.slash" : "heart", action: change)
            .disabled(isSaved == nil)
            .task(id: item.id) {
                isSaved = nil
                isSaved = try? await SpotifyAPI.shared?.isSaved(item)
            }
            .errorAlert($message)
    }

    private func change() {
        let value = isSaved != true
        let item = item
        Task {
            do {
                try await SpotifyAPI.shared?.save(item, value)
                if item == self.item { isSaved = value }
                Announcer.post(value ? String(localized: "Dodano med priljubljene") : String(localized: "Odstranjeno iz priljubljenih"))
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
