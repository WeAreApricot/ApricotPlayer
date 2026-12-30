import SwiftUI
import UniformTypeIdentifiers

struct ConverterView: View {
    private enum Pick { case files, folder }

    /// Recordings from the library. Without them the listener picks files here.
    var tracks: [Track] = []
    @Environment(Library.self) private var library
    @State private var center = ExportCenter.shared
    @State private var files: [URL] = []
    @State private var folder: URL?
    @State private var format = AudioExportFormat.aac
    @State private var quality = AudioExportQuality.standard
    @State private var rate = AudioExportRate.source
    @State private var isMono = false
    @State private var pick = Pick.files
    @State private var isPicking = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section("Vir") {
                if tracks.count == 1 {
                    Text(tracks[0].title)
                } else if !tracks.isEmpty {
                    LabeledContent("Izbrano", value: ToolText.files(tracks.count))
                } else {
                    Button("Izberi zvočne ali video datoteke", systemImage: "doc.badge.plus", action: pickFiles)
                    Button("Izberi mapo", systemImage: "folder.badge.plus", action: pickFolder)
                    if let folder {
                        LabeledContent("Izbrana mapa", value: folder.lastPathComponent)
                    } else if !files.isEmpty {
                        LabeledContent("Izbrano", value: ToolText.files(files.count))
                    }
                }
            }
            ExportOptionsSection(format: $format, quality: $quality, rate: $rate, isMono: $isMono)
            Section {
                Button("Pretvori", systemImage: "arrow.triangle.2.circlepath", action: convert)
                    .disabled(center.isRunning || (tracks.isEmpty && files.isEmpty && folder == nil))
            } footer: {
                Text("Iz videa se izvozi zvok. Pretvorba mape vključi zvočne datoteke v vseh podmapah. Rezultati so v mapi \(ToolStorage.converted.lastPathComponent) in v knjižnici. Poglavja se pri pretvorbi ne ohranijo. iOS nima vgrajenega zapisovanja formata MP3.")
            }
            ExportStatusSection()
        }
        .navigationTitle("Pretvornik")
        .fileImporter(
            isPresented: $isPicking,
            allowedContentTypes: pick == .files ? [.audio, .movie] : [.folder],
            allowsMultipleSelection: pick == .files,
            onCompletion: picked
        )
        .alert("Izbira ni uspela", isPresented: $errorMessage.isPresent) {
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func pickFiles() {
        pick = .files
        isPicking = true
    }

    private func pickFolder() {
        pick = .folder
        isPicking = true
    }

    private func picked(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            files = pick == .files ? urls : []
            folder = pick == .folder ? urls.first : nil
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func convert() {
        var template = ExportRequest(source: .documentsDirectory, directory: ToolStorage.converted, title: "", format: format, quality: quality)
        template.rate = rate
        template.isMono = isMono
        let shared = template
        if !tracks.isEmpty {
            let requests = tracks.map { track in
                var request = shared
                request.track = track
                request.source = track.url
                request.title = track.title
                request.subtitle = track.subtitle
                return request
            }
            center.start(library: library) { requests }
        } else if let folder {
            center.start(library: library) { try await Self.requests(in: folder, template: shared) }
        } else {
            let files = files
            center.start(library: library) {
                files.map { file in
                    var request = shared
                    request.source = file
                    request.title = file.deletingPathExtension().lastPathComponent
                    return request
                }
            }
        }
    }

    @concurrent
    nonisolated private static func requests(in folder: URL, template: ExportRequest) async throws -> [ExportRequest] {
        let hasAccess = folder.startAccessingSecurityScopedResource()
        defer { if hasAccess { folder.stopAccessingSecurityScopedResource() } }
        return try ToolStorage.audioFiles(in: folder).map { file in
            var request = template
            request.source = file
            request.scope = folder
            request.directory = ToolStorage.mirroredDirectory(for: file, in: folder, below: ToolStorage.converted)
            request.title = file.deletingPathExtension().lastPathComponent
            request.subtitle = file.deletingLastPathComponent().lastPathComponent
            return request
        }
    }
}
