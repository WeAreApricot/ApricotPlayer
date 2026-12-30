import AppIntents
import SwiftUI
import WidgetKit

struct ContinueView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ContinueEntry

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(entry.state.title ?? "ApricotPlayer")
        case .accessoryCircular:
            // The title is part of the name, because this shape has no room to show it.
            button.labelStyle(.iconOnly).font(.title2)
                .accessibilityLabel(circularLabel)
        case .accessoryRectangular:
            HStack {
                details
                Spacer(minLength: 0)
                if entry.state.title != nil { button.labelStyle(.iconOnly).font(.title2) }
            }
        default:
            VStack(alignment: .leading) {
                details
                Spacer(minLength: 4)
                if entry.state.title != nil { button.buttonStyle(.bordered) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title = entry.state.title {
                Text(title).font(.headline).lineLimit(family == .accessoryRectangular ? 2 : 3)
                if let remaining = entry.remaining { Text(remaining).font(.subheadline).foregroundStyle(.secondary) }
            } else {
                Text("ApricotPlayer").font(.headline)
                Text("Odpri aplikacijo in izberi posnetek.").font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var button: some View {
        Button(intent: TogglePlaybackIntent()) {
            Label(entry.state.isPlaying ? "Premor" : "Nadaljuj", systemImage: entry.state.isPlaying ? "pause.fill" : "play.fill")
        }
    }

    private var circularLabel: Text {
        guard let title = entry.state.title else { return Text("Nadaljuj v ApricotPlayerju") }
        return entry.state.isPlaying ? Text("Premor, \(title)") : Text("Nadaljuj, \(title)")
    }
}
