import Foundation

struct ExportRequest: Equatable, Sendable {
    var source: URL
    /// The picked folder that grants access to `source`. A picked file grants access to itself.
    var scope: URL?
    var directory: URL
    var title: String
    var subtitle = ""
    var start = 0.0
    var end: Double?
    var effects = AudioEffects()
    var format = AudioExportFormat.aac
    var quality = AudioExportQuality.standard
}
