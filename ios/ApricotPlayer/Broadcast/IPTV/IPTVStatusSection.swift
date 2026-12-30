import SwiftUI

struct IPTVStatusSection: View {
    let session: IPTVSession
    let isEmpty: Bool
    /// The channels are here, but this screen has not sorted them yet.
    let isSorting: Bool

    var body: some View {
        LoadStateSection(phase: isSorting && session.phase == .loaded ? .loading : session.phase, isEmpty: isEmpty, emptyText: "Noben kanal se ne ujema", retry: session.refresh)
        if let message = session.guideMessage, !isEmpty {
            Section { Label(message, systemImage: "exclamationmark.triangle") }
        }
    }
}
