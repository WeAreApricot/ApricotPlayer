import SwiftUI

struct ServiceLink: View {
    let service: OnlineService
    let url: URL
    @State private var showingVideo = false
    @AccessibilityFocusState private var focus: Bool

    var body: some View {
        // A playlist needs the API; a video plays without it.
        if let link = YouTubeLink(url), link.video != nil || YouTubeAPI.shared != nil {
            Button(link.video == nil ? "Odpri" : "Predvajaj", systemImage: link.video == nil ? "music.note.list" : "play.fill") {
                showingVideo = true
            }
            .accessibilityFocused($focus)
            .fullScreenCover(isPresented: $showingVideo, onDismiss: { focus = true }) {
                NavigationStack {
                    YouTubeLinkView(link: link)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Zapri", systemImage: "xmark") { showingVideo = false }
                            }
                        }
                }
                // It lies over the sheets of the app, not under them.
                .environment(\.isCovered, false)
            }
        }
        Link(destination: url) { Label(service.name, systemImage: "arrow.up.right.square") }
    }
}
