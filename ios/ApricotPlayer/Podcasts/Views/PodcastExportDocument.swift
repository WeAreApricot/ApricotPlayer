import SwiftUI
import UniformTypeIdentifiers

struct PodcastExportDocument: FileDocument {
    static let opml = UTType(filenameExtension: "opml", conformingTo: .xml) ?? .xml
    static let readableContentTypes = [opml, .xml, .json]

    let data: Data
    let format: PodcastExchangeFormat

    init(data: Data, format: PodcastExchangeFormat) {
        self.data = data
        self.format = format
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PodcastError.unreadableFile }
        self.data = data
        format = configuration.contentType == .json ? .desktop : .opml
    }

    var contentType: UTType { format == .desktop ? .json : Self.opml }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
