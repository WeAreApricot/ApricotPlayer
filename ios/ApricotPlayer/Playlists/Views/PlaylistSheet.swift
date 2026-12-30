import Foundation

/// The screens the playlist editor opens over itself.
enum PlaylistSheet: Identifiable {
    case library, link, name

    var id: Self { self }
}
