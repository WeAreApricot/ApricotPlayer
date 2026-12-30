import SwiftUI

extension View {
    func playlistExporter(_ export: Binding<PlaylistExport?>) -> some View {
        modifier(PlaylistExporter(export: export))
    }
}
