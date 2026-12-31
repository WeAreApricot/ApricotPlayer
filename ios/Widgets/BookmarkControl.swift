import SwiftUI
import WidgetKit

struct BookmarkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.bookmarkControl, provider: ListeningValueProvider()) { state in
            ControlWidgetButton(action: AddBookmarkIntent()) {
                Label("Dodaj zaznamek", systemImage: "bookmark.fill")
                    .controlWidgetStatus(status(state))
            }
        }
        .displayName("Dodaj zaznamek")
        .description("Shrani zaznamek na trenutnem mestu posnetka.")
    }

    /// A button in Control Center has no other way to confirm the result.
    private func status(_ state: ListeningState) -> Text {
        guard let seconds = state.bookmark else { return Text("Dodaj zaznamek") }
        let time = Duration.seconds(Int(seconds)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return Text("Zadnji zaznamek na času \(time)")
    }
}
