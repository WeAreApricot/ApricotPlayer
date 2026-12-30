/// Screens opened from the lists of imported files.
enum FilesDestination: Hashable {
    case list(FileScope)
    case albums
    case artists
    case folders
}
