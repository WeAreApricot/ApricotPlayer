import Foundation

extension DownloadRecord {
    /// One sentence for the row and VoiceOver, so state never depends on color or a symbol.
    func status(progress: DownloadProgress?) -> String {
        switch state {
        case .awaitingAuthorization: String(localized: "Potrebna je potrditev, da smeš shraniti ta tok.")
        case .cancelled: String(localized: "Prenos je prekinjen.")
        case .failed(let failure): String(localized: failure.explanation)
        case .completed: String(localized: "Na napravi")
        case .downloading where progress == nil && wifiOnly == true: String(localized: "Čaka na Wi-Fi")
        case .downloading: Self.transferStatus(progress)
        }
    }

    private static func transferStatus(_ progress: DownloadProgress?) -> String {
        guard let progress else { return String(localized: "Čaka na prenos") }
        let received = progress.received?.formatted(.byteCount(style: .file))
        guard let fraction = progress.fraction else {
            return received.map { String(localized: "Preneseno \($0)") } ?? String(localized: "Prenaša se")
        }
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)))
        guard let received, let expected = progress.expected?.formatted(.byteCount(style: .file)) else { return percent }
        return String(localized: "\(percent), \(received) od \(expected)")
    }
}
