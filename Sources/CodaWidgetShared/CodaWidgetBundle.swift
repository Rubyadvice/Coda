import SwiftUI
import WidgetKit

@main
struct CodaWidgetBundle: WidgetBundle {
    var body: some Widget {
        CodaUsageWidget()
    }
}

struct CodaUsageWidget: Widget {
    let kind: String = "dev.evan.coda.usage-widget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CodaTimelineProvider()) { entry in
            CodaWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Claude Usage")
        .description("How much of your Claude 5-hour session and weekly limit is left.")
        .supportedFamilies(supportedFamilies)
    }

    private var supportedFamilies: [WidgetFamily] {
        #if os(iOS)
        return [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]
        #else
        return [.systemSmall, .systemMedium]
        #endif
    }
}
