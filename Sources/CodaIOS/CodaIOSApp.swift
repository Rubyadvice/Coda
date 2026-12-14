import Foundation
import Observation
import SwiftUI
import WidgetKit

@main
struct CodaIOSApp: App {
    @State private var store = IOSUsageStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            UsageDashboardView(store: store)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        store.syncFromCloud()
                    }
                }
        }
    }
}

/// The iPhone side only reads: the Mac fetches usage and pushes it through iCloud key-value storage.
@MainActor
@Observable
final class IOSUsageStore {
    private(set) var snapshot: UsageSnapshot?
    private(set) var lastCheckedAt: Date?
    var widgetTheme: WidgetThemePreference {
        didSet {
            UsageSyncStore.saveTheme(widgetTheme, pushToCloud: true)
        }
    }
    @ObservationIgnored private var cloudObserver: NSObjectProtocol?

    init() {
        snapshot = UsageSyncStore.loadLatest(syncCloudFirst: true)
        widgetTheme = UsageSyncStore.loadTheme(syncCloudFirst: false)
        lastCheckedAt = Date()
        observeCloudChanges()
        if let snapshot {
            UsageSyncStore.save(snapshot, pushToCloud: false)
        }
    }

    func syncFromCloud() {
        NSUbiquitousKeyValueStore.default.synchronize()
        let cloudTheme = UsageSyncStore.loadTheme(syncCloudFirst: false)
        if cloudTheme != widgetTheme {
            widgetTheme = cloudTheme
        }
        if let latest = UsageSyncStore.loadLatest(syncCloudFirst: false) {
            snapshot = latest
            // Mirror into this device's App Group so the widget extension sees it immediately.
            UsageSyncStore.save(latest, pushToCloud: false)
        } else {
            WidgetCenter.shared.reloadAllTimelines()
        }
        lastCheckedAt = Date()
    }

    private func observeCloudChanges() {
        cloudObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncFromCloud()
            }
        }
    }
}
