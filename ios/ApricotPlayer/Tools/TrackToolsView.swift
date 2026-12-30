import SwiftUI

struct TrackToolsView: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads

    var body: some View {
        let isLocal = LocalAudio.isLocal(track, library: library, downloads: downloads)
        List {
            Section {
                Text(track.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if track.isLive {
                    Text("Orodja niso na voljo za vsebino v živo.")
                } else if !isLocal {
                    Text("Za obdelavo mora biti posnetek v napravi. Prepis lahko dodaš že zdaj.")
                    if (try? DownloadPolicy.medium(for: track)) != nil {
                        Button("Prenesi posnetek", systemImage: "arrow.down.circle", action: download)
                    }
                }
            }
            if !track.isLive {
                Section("Orodja") {
                    ForEach(TrackTool.allCases.filter { isLocal || !$0.needsLocalFile }) { tool in
                        NavigationLink {
                            TrackToolDestination(route: TrackToolRoute(track: track, tool: tool))
                        } label: {
                            Label { Text(tool.title) } icon: { Image(systemName: tool.symbol) }
                        }
                    }
                }
            }
            ExportStatusSection()
        }
        .navigationTitle("Orodja za posnetek")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func download() {
        downloads.start(track)
    }
}
