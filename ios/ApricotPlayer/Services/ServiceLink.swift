import SwiftUI
import WebKit

struct ServiceLink: View {
    let service: OnlineService
    let url: URL
    @State private var showingVideo = false
    @Environment(Player.self) private var player
    @AccessibilityFocusState private var focus: Bool

    var body: some View {
        if let embed = OnlineService.embed(url) {
            Button("Predvajaj", systemImage: "play.fill") {
                if player.isPlaying { player.pause() }
                showingVideo = true
            }
            .accessibilityFocused($focus)
            .fullScreenCover(isPresented: $showingVideo, onDismiss: { focus = true }) {
                NavigationStack {
                    VideoEmbed(url: embed)
                        .navigationTitle("YouTube")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Zapri", systemImage: "xmark") { showingVideo = false }
                            }
                            ToolbarItem { Link("YouTube", destination: url) }
                        }
                }
            }
        }
        Link(destination: url) { Label(service.name, systemImage: "arrow.up.right.square") }
    }
}

/// The visible official player owns its controls. Never route it through the audio engine or downloads.
private struct VideoEmbed: UIViewRepresentable {
    let url: URL
    @Environment(\.scenePhase) private var phase

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        var request = URLRequest(url: url)
        if let bundle = Bundle.main.bundleIdentifier {
            request.setValue("https://" + bundle.lowercased(), forHTTPHeaderField: "Referer")
        }
        view.load(request)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        view.setAllMediaPlaybackSuspended(phase != .active, completionHandler: nil)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: ()) {
        view.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        view.stopLoading()
    }
}
