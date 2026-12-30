import Observation

/// Carries a tapped system notification to the visible screen, also when the tap launches the app.
@MainActor @Observable
final class OpenRequests {
    static let shared = OpenRequests()
    var target: NoticeTarget?
}
