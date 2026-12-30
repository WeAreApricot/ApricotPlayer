import SwiftUI

struct ToolsView: View {
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @State private var recorder = RecorderModel.shared
    @State private var query = ""
    @State private var route: TrackToolRoute?

    var body: some View {
        let all = LocalAudio.tracks(library: library, downloads: downloads)
        let tracks = query.isEmpty ? all : all.filter {
            $0.title.localizedStandardContains(query) || $0.subtitle.localizedStandardContains(query)
        }
        List {
            if query.isEmpty {
                Section("Ustvari") {
                    NavigationLink {
                        RecorderView()
                    } label: {
                        LabeledContent {
                            Text(recorder.statusText)
                        } label: {
                            Label("Snemalnik", systemImage: "mic")
                        }
                    }
                    NavigationLink {
                        ConverterView()
                    } label: {
                        Label("Pretvornik datotek in map", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                ExportStatusSection()
            }
            Section("Posnetki v napravi") {
                if all.isEmpty {
                    Text("Dodaj datoteko v knjižnico ali prenesi epizodo. Potem jo lahko tukaj izrežeš, obdelaš ali opremiš s prepisom.")
                } else if tracks.isEmpty {
                    ContentUnavailableView.search
                }
                ForEach(tracks) { track in
                    ToolTrackRow(track: track) { route = TrackToolRoute(track: track, tool: $0) }
                }
            }
        }
        .navigationTitle("Orodja")
        // An unfinished recording is mentioned here, before the recorder is opened.
        .onAppear(perform: recorder.refreshDrafts)
        .searchable(text: $query, prompt: "Poišči posnetek")
        .navigationDestination(item: $route) { TrackToolDestination(route: $0) }
    }
}
