import Foundation

/// The page that holds YouTube's official player, and what it reports.
enum YouTubePage {
    static let handler = "apricot"

    /// YouTube identifies an app by this address, so the page must come from it.
    static var origin: URL? {
        Bundle.main.bundleIdentifier.flatMap { URL(string: "https://\($0.lowercased())") }
    }

    /// - Parameter video: a key that was already checked, so it can stand in a script.
    static func html(video: String, origin: String, language: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="\(language)"><head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden } iframe { display: block; border: 0 }</style>
        </head><body><div id="player"></div>
        <script>
        var player;
        function post(message) { window.webkit.messageHandlers.\(handler).postMessage(message); }
        function onYouTubeIframeAPIReady() {
          player = new YT.Player("player", {
            width: "100%", height: "100%", host: "https://www.youtube-nocookie.com", videoId: "\(video)",
            playerVars: { playsinline: 1, hl: "\(language)", origin: "\(origin)", widget_referrer: "\(origin)" },
            events: {
              onReady: function () { post({ event: "ready" }); setInterval(report, 500); },
              onStateChange: function (e) {
                post({ event: "state", value: e.data });
                if (e.data === 1) { post({ event: "rates", value: player.getAvailablePlaybackRates() }); }
              },
              onError: function (e) { post({ event: "error", value: e.data }); }
            }
          });
        }
        function report() {
          post({ event: "time", position: player.getCurrentTime() || 0, duration: player.getDuration() || 0, rate: player.getPlaybackRate() || 1 });
        }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="post({ event: 'broken' })"></script>
        </body></html>
        """
    }

    static func event(from body: Any) -> YouTubePlayer.Event? {
        guard let body = body as? [String: Any], let name = body["event"] as? String else { return nil }
        func number(_ key: String) -> Double? {
            guard let value = (body[key] as? NSNumber)?.doubleValue, value.isFinite, value >= -1 else { return nil }
            return value
        }
        switch name {
        case "ready": return .ready
        case "broken": return .broken
        case "state": return number("value").map { .state(Int($0)) }
        case "error": return number("value").map { .error(Int($0)) }
        case "time":
            guard let position = number("position"), let duration = number("duration"), let rate = number("rate") else { return nil }
            return .time(position: position, duration: duration, rate: rate)
        case "rates": return .rates((body["value"] as? [NSNumber] ?? []).map(\.doubleValue))
        default: return nil
        }
    }
}
