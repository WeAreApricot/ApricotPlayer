import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable final class ImportFlow {
    enum Mode {
        case media, folder
        var types: [UTType] { self == .media ? [.audio, .movie] : [.folder] }
    }

    var mode: Mode = .media
    var picking = false
    var link = false
    var busy = false
    private(set) var playAfterImport = false

    func open(_ choice: Mode, play: Bool = false) {
        guard !busy else { return }
        playAfterImport = play
        mode = choice
        picking = true
    }

    func receive(_ urls: [URL], into library: Library, player: Player, play: Bool) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let tracks = try await MediaImport.copy(urls)
                guard !tracks.isEmpty else {
                    library.message = "Izbor ne vsebuje podprtih zvočnih ali video datotek."
                    return
                }
                library.add(tracks)
                if play { player.playAll(tracks) }
                else { library.announce("Uvoženo v Datoteke. Število posnetkov: \(tracks.count)") }
            } catch { library.message = "Uvoz ni uspel. " + error.localizedDescription }
        }
    }
}
