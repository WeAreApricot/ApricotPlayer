import Foundation
@testable import ApricotPlayer

extension Track {
    static func sample(_ name: String, author: String = "", kind: Track.Kind = .file, duration: Double? = nil) -> Track {
        Track(title: name, url: URL(filePath: "/old/Documents/Media/\(name).mp3"), subtitle: author, kind: kind, id: name, duration: duration)
    }
}
