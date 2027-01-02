enum YouTubeRoute: Hashable {
    case list(YouTubeSource)
    case play([YouTubeItem], Int)
    case add(YouTubeItem)
}
