import SwiftUI

/// Saves an item to the user's Spotify library or takes it out.
struct SpotifySaveButton: View {
    /// Spotify can go on to another item in the meantime, so the answer keeps the id it belongs to.
    @State private var answer: (id: String, isSaved: Bool)?
    @State private var message: String?
    let item: SpotifyItem

    private var isSaved: Bool? { answer?.id == item.id ? answer?.isSaved : nil }

    var body: some View {
        Button(isSaved == true ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene", systemImage: isSaved == true ? "heart.slash" : "heart", action: change)
            .disabled(isSaved == nil)
            .task(id: item.id) {
                let id = item.id
                // An older answer would allow a change that this question could then overwrite.
                answer = nil
                let isSaved = try? await SpotifyAPI.shared?.isSaved(item)
                // Saving again does no harm, so a failed question does not take the button away.
                if !Task.isCancelled { answer = (id, isSaved ?? false) }
            }
            .errorAlert($message)
    }

    private func change() {
        let value = isSaved != true
        let item = item
        Task {
            do {
                try await SpotifyAPI.shared?.save(item, value)
                if answer?.id == item.id { answer = (item.id, value) }
                Announcer.post(value ? String(localized: "Dodano med priljubljene") : String(localized: "Odstranjeno iz priljubljenih"))
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
