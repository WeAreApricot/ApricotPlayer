import BackgroundTasks

/// iOS chooses the actual time. The app target wires this up; see PODCASTS.md in this folder.
enum PodcastBackgroundRefresh {
    static let identifier = "podcasts.refresh"

    static func schedule(after interval: TimeInterval = 3600) {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = .now.addingTimeInterval(interval)
        // Fails harmlessly when the user turned off background refresh.
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    static func run(store: PodcastStore = .shared) async {
        schedule()
        _ = await store.refreshAll()
        await store.flush()
    }
}
