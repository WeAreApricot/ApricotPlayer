import SwiftUI

/// One item of an online service. The picture is shown whole, as the services require.
struct ServiceRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let detail: String
    let artwork: URL?
    let symbol: String
    let pictureSize: CGSize
    let opensList: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if !typeSize.isAccessibilitySize {
                    AsyncImage(url: artwork) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        Image(systemName: symbol).foregroundStyle(.secondary)
                    }
                    .frame(width: pictureSize.width, height: pictureSize.height)
                    .clipShape(.rect(cornerRadius: 4))
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading) {
                    Text(title).font(.headline)
                    if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                if opensList { Image(systemName: "chevron.forward").foregroundStyle(.tertiary).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .tint(.primary)
    }
}
