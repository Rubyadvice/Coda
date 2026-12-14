import Foundation
import WidgetKit

struct CodaWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: UsageSnapshot?
    let themePreference: WidgetThemePreference
    let isPlaceholder: Bool
}

struct CodaTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> CodaWidgetEntry {
        CodaWidgetEntry(
            date: Date(),
            snapshot: .previewSample,
            themePreference: UsageSyncStore.loadTheme(syncCloudFirst: false),
            isPlaceholder: true
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (CodaWidgetEntry) -> Void) {
        let loaded = UsageSyncStore.loadLatest(syncCloudFirst: !context.isPreview)
        completion(CodaWidgetEntry(
            date: Date(),
            snapshot: loaded ?? .previewSample,
            themePreference: UsageSyncStore.loadTheme(syncCloudFirst: !context.isPreview),
            isPlaceholder: loaded == nil
        ))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CodaWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = UsageSyncStore.loadLatest(syncCloudFirst: true)
        let theme = UsageSyncStore.loadTheme(syncCloudFirst: false)

        // One entry now, plus one just after each upcoming reset so rings refill on time
        // even when the Mac is asleep.
        var entries = [CodaWidgetEntry(date: now, snapshot: snapshot, themePreference: theme, isPlaceholder: false)]
        let resets = [snapshot?.fiveHour?.resetsAt, snapshot?.weekly?.resetsAt]
            .compactMap { $0 }
            .filter { $0 > now && $0 < now.addingTimeInterval(6 * 3_600) }
            .sorted()
        for reset in resets {
            entries.append(CodaWidgetEntry(date: reset.addingTimeInterval(5), snapshot: snapshot, themePreference: theme, isPlaceholder: false))
        }

        // Ask WidgetKit to come back in 15 minutes for fresh synced data.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
    }
}
