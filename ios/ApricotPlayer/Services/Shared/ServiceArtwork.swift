import SwiftUI

/// A picture from an online service. It can come from a private list, so it is never saved on the iPhone.
struct ServiceArtwork: View {
    /// The cache of an ephemeral session is only in memory.
    private static let session = URLSession(configuration: .ephemeral)

    @State private var image: UIImage?
    let url: URL?
    let symbol: String

    var body: some View {
        // Not a `Group`: that would start the task again with each change of its content.
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: symbol).foregroundStyle(.secondary)
            }
        }
        .task(id: url) {
            image = nil
            guard let url, let (data, _) = try? await Self.session.data(from: url) else { return }
            let loaded = await UIImage(data: data)?.byPreparingForDisplay()
            if !Task.isCancelled { image = loaded }
        }
    }
}
