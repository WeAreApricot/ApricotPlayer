import SwiftUI
import WidgetKit

@main
struct ApricotWidgets: WidgetBundle {
    var body: some Widget {
        ContinueWidget()
        PlaybackControl()
        BookmarkControl()
    }
}
