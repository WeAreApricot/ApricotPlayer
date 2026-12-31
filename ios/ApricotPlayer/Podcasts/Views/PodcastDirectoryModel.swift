import Observation

@MainActor @Observable
final class PodcastDirectoryModel {
    enum Request: Hashable {
        case search(String)
        case genre(PodcastGenre)
    }

    private(set) var podcasts: [DirectoryPodcast] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var loaded: Request?

    /// Returning to the screen keeps its results; only a new request or a retry loads again.
    func load(_ request: Request, country: String, service: any PodcastService) async {
        guard request != loaded || errorMessage != nil else { return }
        isLoading = true
        errorMessage = nil
        do {
            let results = switch request {
            case .search(let query): try await service.search(query, country: country)
            case .genre(let genre): try await service.top(genre, country: country)
            }
            // A newer request owns the screen now.
            guard !Task.isCancelled else { return }
            podcasts = results
            loaded = request
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = PodcastError(error).localizedDescription
        }
        isLoading = false
    }

    func clear() {
        podcasts = []
        errorMessage = nil
        loaded = nil
        isLoading = false
    }
}
