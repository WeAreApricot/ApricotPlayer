import Foundation

struct TrackToolRoute: Identifiable, Hashable {
    let track: Track
    let tool: TrackTool

    var id: String { "\(tool.rawValue):\(track.id)" }
}
