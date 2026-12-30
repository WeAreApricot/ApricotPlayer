import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small covers of imported files. Tracks of one album share a picture, because the content gives the name.
enum CoverStore {
    private static let folderName = "Covers"
    static var directory: URL { .applicationSupportDirectory.appending(path: folderName, directoryHint: .isDirectory) }

    static func save(_ data: Data, in directory: URL = directory) -> URL? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 600
              ] as CFDictionary) else { return nil }
        let name = SHA256.hash(data: data).prefix(16).map { String(Int($0) + 256, radix: 16).dropFirst() }.joined()
        let url = directory.appending(path: "\(name).jpg", directoryHint: .notDirectory)
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(output) ? url : nil
    }

    static func owns(_ url: URL) -> Bool {
        url.isFileURL && url.deletingLastPathComponent().lastPathComponent == folderName
    }

    /// The saved address names the container of an earlier installation.
    static func current(_ url: URL) -> URL {
        owns(url) ? directory.appending(path: url.lastPathComponent, directoryHint: .notDirectory) : url
    }

    static func remove(_ url: URL) {
        guard owns(url) else { return }
        try? FileManager.default.removeItem(at: current(url))
    }
}
