import SwiftUI

/// A button that opens a screen, with the usual disclosure mark.
struct PodcastLinkRow: View {
    let title: String
    let systemImage: String
    var value = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label {
                    VStack(alignment: .leading) {
                        Text(title).foregroundStyle(.primary)
                        if !value.isEmpty {
                            Text(value).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: systemImage).accessibilityHidden(true)
                }
                Spacer()
                PodcastDisclosure()
            }
        }
        .tint(.primary)
    }
}
