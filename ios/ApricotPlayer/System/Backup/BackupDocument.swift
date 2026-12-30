import SwiftUI
import UniformTypeIdentifiers

struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data
    let name: String

    init(data: Data, name: String) {
        self.data = data
        self.name = name
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BackupError.notABackup }
        self.init(data: data, name: configuration.file.filename ?? "")
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
