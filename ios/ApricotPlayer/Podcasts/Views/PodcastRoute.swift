enum PodcastRoute: Hashable {
    case search
    case genres
    case genre(PodcastGenre)
    case newEpisodes
    case feed(String)
    case preview(DirectoryPodcast)
    case episode(PodcastEpisodeContext)
}
