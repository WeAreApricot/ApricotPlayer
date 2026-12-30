import SwiftUI

struct ToolButtons: View {
    let open: (TrackTool) -> Void

    var body: some View {
        ForEach(TrackTool.allCases) { tool in
            Button {
                open(tool)
            } label: {
                Label { Text(tool.title) } icon: { Image(systemName: tool.symbol) }
            }
        }
    }
}
