import Foundation

/// How much space each part of the app takes.
struct StorageUsage: Sendable {
    var files: Int64 = 0
    var recordings: Int64 = 0
    var audioVault: Int64 = 0
    var data: Int64 = 0
    var temporary: Int64 = 0

    @concurrent
    static func measure() async -> StorageUsage {
        let documents = URL.documentsDirectory
        func size(_ name: String) -> Int64 { DownloadFiles.size(of: documents.appending(path: name)) }
        let recordings = [ToolStorage.recordings, ToolStorage.converted, ToolStorage.clips, ToolStorage.processed]
            .reduce(Int64(0)) { $0 + DownloadFiles.size(of: $1) }
        let vault = size("AudioVault")
        let support = URL.applicationSupportDirectory
        return StorageUsage(
            files: max(DownloadFiles.size(of: documents) - recordings - vault, 0), recordings: recordings, audioVault: vault,
            data: max(DownloadFiles.size(of: support) - DownloadFiles.size(of: support.appending(path: "Offline")), 0),
            temporary: DownloadFiles.size(of: .cachesDirectory) + DownloadFiles.size(of: .temporaryDirectory)
        )
    }
}
