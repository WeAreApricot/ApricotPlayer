import SwiftUI

/// Keeps a station in the recently played ones when it starts from this screen.
struct StationRecorder: ViewModifier {
    let rows: [StationRowItem]
    @Environment(Player.self) private var player

    func body(content: Content) -> some View {
        content.onChange(of: player.current?.id) { _, id in
            if let row = rows.first(where: { $0.track.id == id }) {
                RadioStore.shared.played(row.station)
            } else {
                RadioStore.shared.stoppedPlaying()
            }
        }
    }
}

extension View {
    func recordsStations(_ rows: [StationRowItem]) -> some View {
        modifier(StationRecorder(rows: rows))
    }
}
