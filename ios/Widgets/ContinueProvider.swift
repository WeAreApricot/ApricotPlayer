import WidgetKit

struct ContinueProvider: TimelineProvider {
    func placeholder(in context: Context) -> ContinueEntry { ContinueEntry(date: .now, state: .example) }

    func getSnapshot(in context: Context, completion: @escaping (ContinueEntry) -> Void) {
        let state = ListeningState.load()
        completion(ContinueEntry(date: .now, state: context.isPreview && state.title == nil ? .example : state))
    }

    /// The app asks for a new timeline at every change. In between only the minutes pass.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueEntry>) -> Void) {
        let state = ListeningState.load()
        let now = Date.now
        guard state.isPlaying, let remaining = state.remaining(at: now) else {
            completion(Timeline(entries: [ContinueEntry(date: now, state: state)], policy: .never))
            return
        }
        let minutes = min(Int(remaining / 60) + 1, 120)
        let entries = (0...minutes).map { ContinueEntry(date: now.addingTimeInterval(Double($0) * 60), state: state) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

extension ListeningState {
    static var example: ListeningState {
        ListeningState(title: String(localized: "Naslov posnetka"), elapsed: 600, duration: 2400)
    }
}
