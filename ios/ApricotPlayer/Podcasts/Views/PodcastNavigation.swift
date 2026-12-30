import SwiftUI

/// Opens the next screen and, after a completed return, restores VoiceOver focus once.
///
/// The route becomes nil only when the screen is really closed, so a cancelled back
/// gesture keeps the target. The system's own focus always wins.
struct PodcastNavigation: ViewModifier {
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @Binding var route: PodcastRoute?
    let focus: AccessibilityFocusState<String?>.Binding
    let origin: String?
    let order: [String]
    let store: PodcastStore
    @State private var pending: PodcastFocusReturn?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .navigationDestination(item: $route) { PodcastDestination(route: $0, store: store) }
                .onChange(of: route) { _, newRoute in
                    if newRoute == nil {
                        restore(with: proxy)
                    } else {
                        pending = origin.map { PodcastFocusReturn(origin: $0, order: order) }
                    }
                }
        }
    }

    private func restore(with proxy: ScrollViewProxy) {
        guard let pending else { return }
        self.pending = nil
        guard isVoiceOverRunning, focus.wrappedValue == nil, let target = pending.target(in: order) else { return }
        proxy.scrollTo(target)
        Task {
            // One pass lets a lazy list create the row before it receives focus.
            await Task.yield()
            if focus.wrappedValue == nil, route == nil { focus.wrappedValue = target }
        }
    }
}
