import SwiftUI
import WebKit

/// YouTube's official player. Its own controls and ads stay as they are.
struct YouTubeVideoView: UIViewRepresentable {
    let player: YouTubePlayer
    let isActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator(player: player) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = false
        // The user already chose the video in the app.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.add(context.coordinator, name: YouTubePage.handler)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        player.run = { [weak view] script in view?.evaluateJavaScript("if (window.player && player.playVideo) { \(script) }") }
        player.open = { [weak view] key in
            let origin = YouTubePage.origin
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            view?.loadHTMLString(
                YouTubePage.html(video: key, origin: origin?.absoluteString ?? "", language: language), baseURL: origin
            )
        }
        player.begin()
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.isActive != isActive else { return }
        context.coordinator.isActive = isActive
        view.setAllMediaPlaybackSuspended(!isActive, completionHandler: nil)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        view.configuration.userContentController.removeScriptMessageHandler(forName: YouTubePage.handler)
        view.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let player: YouTubePlayer
        var isActive = true

        init(player: YouTubePlayer) { self.player = player }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            // The frame of YouTube has no business here.
            guard message.frameInfo.isMainFrame, let event = YouTubePage.event(from: message.body) else { return }
            player.handle(event)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.targetFrame?.isMainFrame ?? true, action.navigationType != .other else { return .allow }
            open(action.request.url)
            return .cancel
        }

        /// The logo and the title in the player open YouTube.
        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            open(action.request.url)
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { player.handle(.broken) }

        private func open(_ url: URL?) {
            guard let url, url.scheme == "https" else { return }
            UIApplication.shared.open(url)
        }
    }
}
