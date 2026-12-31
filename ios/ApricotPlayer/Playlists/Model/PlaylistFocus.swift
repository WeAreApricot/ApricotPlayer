import Foundation

/// Where VoiceOver goes after an edit.
enum PlaylistFocus: Hashable, Sendable {
    case entry(UUID)
    case empty
}
