import SwiftUI
import WidgetKit

struct ContinueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.listening, provider: ContinueProvider()) { entry in
            ContinueView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Nadaljuj")
        .description("Zadnji posnetek, preostali čas in gumb za predvajanje.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}
