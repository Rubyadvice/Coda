import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Shared persistence and Mac → iPhone sync (same design as Geodesic's `QuotaSyncStore`):
/// - Mac menu bar app (`Coda`) writes on every refresh.
/// - Mac widget (`CodaMacWidget`) reads from the App Group.
/// - iPhone app (`CodaIOS`) watches iCloud key-value storage, mirrors into its App Group, reloads widgets.
/// - iPhone widget (`CodaIOSWidget`) reads iCloud KVS or the App Group.
/// The iPhone never needs your Claude login: only the ~600-byte usage snapshot travels.
public enum UsageSyncStore {
    public static let appGroupID = "group.dev.evan.coda"
    public static let snapshotKey = "coda.latestSnapshot.v1"
    public static let themeKey = "coda.widgetTheme.v1"
    public static let snapshotFilename = "usage-snapshot.json"
    public static let themeFilename = "widget-theme.txt"

    private static var encoder: JSONEncoder {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private static var decoder: JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    /// Saves to the App Group (UserDefaults + JSON file), pushes to iCloud KVS, and reloads widgets.
    public static func save(_ snapshot: UsageSnapshot, pushToCloud: Bool = true) {
        guard let data = try? encoder.encode(snapshot) else { return }

        if let groupDefaults = UserDefaults(suiteName: appGroupID) {
            groupDefaults.set(data, forKey: snapshotKey)
        }

        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            try? data.write(to: containerURL.appendingPathComponent(snapshotFilename), options: .atomic)
        }

        if pushToCloud {
            let cloud = NSUbiquitousKeyValueStore.default
            cloud.set(data, forKey: snapshotKey)
            cloud.synchronize()
        }

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// Newest snapshot across iCloud KVS, the App Group file and App Group UserDefaults.
    public static func loadLatest(syncCloudFirst: Bool = true) -> UsageSnapshot? {
        var candidates: [UsageSnapshot] = []

        if syncCloudFirst {
            NSUbiquitousKeyValueStore.default.synchronize()
        }

        if let cloudData = NSUbiquitousKeyValueStore.default.data(forKey: snapshotKey),
           let decoded = try? decoder.decode(UsageSnapshot.self, from: cloudData) {
            candidates.append(decoded)
        }

        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID),
           let fileData = try? Data(contentsOf: containerURL.appendingPathComponent(snapshotFilename)),
           let decoded = try? decoder.decode(UsageSnapshot.self, from: fileData) {
            candidates.append(decoded)
        }

        if let groupDefaults = UserDefaults(suiteName: appGroupID),
           let defaultsData = groupDefaults.data(forKey: snapshotKey),
           let decoded = try? decoder.decode(UsageSnapshot.self, from: defaultsData) {
            candidates.append(decoded)
        }

        return candidates.max(by: { $0.fetchedAt < $1.fetchedAt })
    }

    public static func saveTheme(_ theme: WidgetThemePreference, pushToCloud: Bool = true) {
        let raw = theme.rawValue

        if let groupDefaults = UserDefaults(suiteName: appGroupID) {
            groupDefaults.set(raw, forKey: themeKey)
        }

        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            try? raw.write(to: containerURL.appendingPathComponent(themeFilename), atomically: true, encoding: .utf8)
        }

        if pushToCloud {
            let cloud = NSUbiquitousKeyValueStore.default
            cloud.set(raw, forKey: themeKey)
            cloud.synchronize()
        }

        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    public static func loadTheme(syncCloudFirst: Bool = false) -> WidgetThemePreference {
        if syncCloudFirst {
            NSUbiquitousKeyValueStore.default.synchronize()
        }

        if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID),
           let raw = try? String(contentsOf: containerURL.appendingPathComponent(themeFilename), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let pref = WidgetThemePreference(rawValue: raw) {
            return pref
        }

        if let groupDefaults = UserDefaults(suiteName: appGroupID),
           let raw = groupDefaults.string(forKey: themeKey),
           let pref = WidgetThemePreference(rawValue: raw) {
            return pref
        }

        if let cloudRaw = NSUbiquitousKeyValueStore.default.string(forKey: themeKey),
           let pref = WidgetThemePreference(rawValue: cloudRaw) {
            return pref
        }

        return .system
    }
}
