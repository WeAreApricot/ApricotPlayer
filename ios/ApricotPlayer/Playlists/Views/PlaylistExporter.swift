import SwiftUI

/// Saves an exported playlist where the user chooses and tells what was left out.
struct PlaylistExporter: ViewModifier {
    @Binding var export: PlaylistExport?
    @Environment(Library.self) private var library
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onChange(of: export != nil) { _, isReady in
                if isReady { isPresented = true }
            }
            .fileExporter(
                isPresented: $isPresented, document: export.map(PlaylistDocument.init),
                contentTypes: export.map { [$0.format.contentType] } ?? [],
                defaultFilename: export?.filename, onCompletion: finish, onCancellation: { export = nil }
            )
    }

    private func finish(_ result: Result<URL, any Error>) {
        let skipped = export?.skippedCount ?? 0
        export = nil
        switch result {
        case .success where skipped > 0:
            library.message = String(localized: "Seznam je izvožen. Izpuščeno: \(PlaylistText.tracks(skipped)) z zasebnim naslovom ali prijavo.")
        case .success: library.announce(String(localized: "Seznam je izvožen"))
        case .failure(let error): library.message = String(localized: "Seznama ni mogoče izvoziti. \(error.localizedDescription)")
        }
    }
}
