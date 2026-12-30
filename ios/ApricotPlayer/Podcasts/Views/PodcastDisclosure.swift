import SwiftUI

struct PodcastDisclosure: View {
    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.bold())
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
