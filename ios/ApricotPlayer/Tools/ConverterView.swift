import SwiftUI
import UniformTypeIdentifiers

struct ConverterView: View {
    private enum Pick { case files, folder }

    var track: Track?
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @State private var center = ExportCenter.shared
    @State private var files: [URL] = []
    @State private var folder: URL?
    @State private var format = AudioExportFormat.aac
    @State private var quality = AudioExportQuality.standard
    @State private var pick = Pick.files
    @State private var isPicking = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section("Vir") {
                if let track {
                    Text(track.title)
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
            ExportOptionsSection(format: $format, quality: $quality)
            Section {
                Button("Pretvori", systemImage: "arrow.triangle.2.circlepath", action: convert)
                    .disabled(center.isRunning || (track == nil && files.isEmpty && folder == nil))
            } footer: {
                Text("Iz videa se izvozi zvok. Pretvorba mape vključi zvočne datoteke v vseh podmapah. Rezultati so v mapi Pretvorjeno in v knjižnici. iOS nima vgrajenega zapisovanja formata MP3.")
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
        let template = ExportRequest(source: .documentsDirectory, directory: ToolStorage.converted, title: "", format: format, quality: quality)
        if let track {
            guard let source = LocalAudio.url(for: track, library: library, downloads: downloads) else {
                errorMessage = AudioToolError.unreadable.localizedDescription
                return
            }
            var request = template
            request.source = source
            request.title = track.title
            request.subtitle = track.subtitle
            center.start(library: library) { [request] in [request] }
        } else if let folder {
            center.start(library: library) { try await Self.requests(in: folder, template: template) }
        } else {
            let files = files
            center.start(library: library) {
                files.map { file in
                    var request = template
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
