import SwiftUI

struct ToolTrackRow: View {
    let track: Track
    let open: (TrackTool) -> Void

    var body: some View {
        NavigationLink {
            TrackToolsView(track: track)
        } label: {
            VStack(alignment: .leading) {
                Text(track.title)
                if !track.subtitle.isEmpty {
                    Text(track.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contextMenu {
            ToolButtons(open: open)
        }
        .accessibilityActions {
            ToolButtons(open: open)
        }
    }
}
