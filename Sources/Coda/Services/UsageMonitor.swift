import AppKit
import Foundation
import Observation
import notify

@MainActor
@Observable
public final class UsageMonitor {
    private enum StorageKeys {
        static let displayMode = "coda.displayMode"
        static let ringStyle = "coda.ringStyle"
        static let refreshInterval = "coda.refreshInterval"
        static let widgetTheme = "coda.widgetTheme"
        static let cachedSnapshot = "coda.cachedSnapshot"
    }

    public enum RefreshReason: String, Sendable {
        case launch, manual, timer, wake, popoverOpen, statusLine
    }

    public private(set) var snapshot: UsageSnapshot? {
        didSet { onStateChange?() }
    }

    public private(set) var isRefreshing = false {
        didSet { onStateChange?() }
    }

    /// Last API error. Usage may still show if the status line fallback had data.
    public private(set) var lastError: String? {
        didSet { onStateChange?() }
    }

    public private(set) var lastAPIFetchAt: Date?

    public var displayMode: MenuBarDisplayMode {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: StorageKeys.displayMode)
            onStateChange?()
        }
    }

    public var ringStyle: MenuBarRingStyle {
        didSet {
            UserDefaults.standard.set(ringStyle.rawValue, forKey: StorageKeys.ringStyle)
            onStateChange?()
        }
    }

    public var refreshInterval: RefreshIntervalOption {
        didSet {
            UserDefaults.standard.set(refreshInterval.rawValue, forKey: StorageKeys.refreshInterval)
            restartPollingLoop()
            onStateChange?()
        }
    }

    public var widgetTheme: WidgetThemePreference {
        didSet {
            UserDefaults.standard.set(widgetTheme.rawValue, forKey: StorageKeys.widgetTheme)
            UsageSyncStore.saveTheme(widgetTheme, pushToCloud: true)
        }
    }

    /// Called on the main actor whenever menu-bar-relevant state changes.
    public var onStateChange: (() -> Void)?

    private let service: any UsageFetching
    private var pollingTask: Task<Void, Never>?
    private var statusLineDebounceTask: Task<Void, Never>?
    private var resetTimerTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var darwinToken: Int32 = NOTIFY_TOKEN_INVALID

    /// Minimum gap between API calls triggered by status line updates, to go easy on an undocumented endpoint.
    private let statusLineAPICooldown: TimeInterval = 120

    public init(service: any UsageFetching = ClaudeUsageService()) {
        self.service = service
        let defaults = UserDefaults.standard

        displayMode = defaults.string(forKey: StorageKeys.displayMode).flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .both
        ringStyle = defaults.string(forKey: StorageKeys.ringStyle).flatMap(MenuBarRingStyle.init(rawValue:)) ?? .markRing

        if defaults.object(forKey: StorageKeys.refreshInterval) != nil,
           let saved = RefreshIntervalOption(rawValue: defaults.integer(forKey: StorageKeys.refreshInterval)) {
            refreshInterval = saved
        } else {
            refreshInterval = .fiveMinutes
        }

        widgetTheme = defaults.string(forKey: StorageKeys.widgetTheme).flatMap(WidgetThemePreference.init(rawValue:))
            ?? UsageSyncStore.loadTheme(syncCloudFirst: false)

        if let data = defaults.data(forKey: StorageKeys.cachedSnapshot) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            snapshot = try? dec.decode(UsageSnapshot.self, from: data)
        }
    }

    public func start() {
        registerWakeObserverIfNeeded()
        registerStatusLineListenerIfNeeded()
        restartPollingLoop()
        Task { @MainActor [weak self] in
            await self?.refresh(reason: .launch)
        }
    }

    public func refreshIfStaleOnPopoverOpen(maxAgeSeconds: TimeInterval = 45) {
        if let last = lastAPIFetchAt, Date().timeIntervalSince(last) < maxAgeSeconds {
            return
        }
        Task { @MainActor [weak self] in
            await self?.refresh(reason: .popoverOpen)
        }
    }

    /// Fetches from the usage API; if that fails, falls back to the status line file.
    public func refresh(reason: RefreshReason = .manual) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            var fresh = try await service.fetchUsage()
            // If the status line captured something newer than this response (rare), prefer it for 5h/weekly.
            if let line = StatusLineFile.read(), line.capturedAt > fresh.fetchedAt {
                fresh = fresh.merging(statusLine: line)
            }
            lastAPIFetchAt = Date()
            lastError = nil
            publish(fresh)
        } catch {
            lastError = error.localizedDescription
            applyStatusLineFallback()
        }
    }

    /// Uses the status line file when it's newer than what we're showing.
    private func applyStatusLineFallback() {
        guard let line = StatusLineFile.read() else { return }
        if let current = snapshot, current.fetchedAt >= line.capturedAt {
            return
        }
        let base = snapshot ?? UsageSnapshot(source: .statusLine, fiveHour: nil, weekly: nil)
        publish(base.merging(statusLine: line))
    }

    private func publish(_ fresh: UsageSnapshot) {
        let changed = !Self.sameWindows(snapshot, fresh)
        snapshot = fresh

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let encoded = try? enc.encode(fresh) {
            UserDefaults.standard.set(encoded, forKey: StorageKeys.cachedSnapshot)
        }
        // Only push to iCloud when numbers actually move, to stay well inside KVS write limits.
        UsageSyncStore.save(fresh, pushToCloud: changed)
        scheduleResetRedraw()
    }

    private static func sameWindows(_ a: UsageSnapshot?, _ b: UsageSnapshot) -> Bool {
        guard let a else { return false }
        func key(_ w: UsageWindow?) -> String {
            guard let w else { return "-" }
            return "\(Int(w.usedPercent.rounded()))@\(Int(w.resetsAt?.timeIntervalSince1970 ?? 0) / 60)"
        }
        return key(a.fiveHour) == key(b.fiveHour)
            && key(a.weekly) == key(b.weekly)
            && key(a.weeklyOpus) == key(b.weeklyOpus)
            && key(a.weeklySonnet) == key(b.weeklySonnet)
            && a.extraUsage == b.extraUsage
    }

    // MARK: - Redraw when a window resets

    private func scheduleResetRedraw() {
        resetTimerTask?.cancel()
        let now = Date()
        let next = [snapshot?.fiveHour?.resetsAt, snapshot?.weekly?.resetsAt]
            .compactMap { $0 }
            .filter { $0 > now }
            .min()
        guard let next else { return }
        resetTimerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow + 5))
            guard !Task.isCancelled, let self else { return }
            self.onStateChange?()
            await self.refresh(reason: .timer)
        }
    }

    // MARK: - Polling

    private func restartPollingLoop() {
        pollingTask?.cancel()
        let seconds = refreshInterval.rawValue
        guard seconds > 0 else {
            pollingTask = nil
            return
        }
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled, let self else { break }
                await self.refresh(reason: .timer)
            }
        }
    }

    // MARK: - Sleep / Wake

    private func registerWakeObserverIfNeeded() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3))
                await self?.refresh(reason: .wake)
            }
        }
    }

    // MARK: - Claude Code status line hook

    /// `coda-statusline.sh` posts `dev.evan.coda.statusline` each time Claude Code updates its status line.
    private func registerStatusLineListenerIfNeeded() {
        guard darwinToken == NOTIFY_TOKEN_INVALID else { return }
        var token: Int32 = NOTIFY_TOKEN_INVALID
        let status = notify_register_dispatch(StatusLineFile.darwinNotification, &token, DispatchQueue.main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleStatusLineUpdate()
            }
        }
        if status == NOTIFY_STATUS_OK {
            darwinToken = token
        }
    }

    private func scheduleStatusLineUpdate() {
        statusLineDebounceTask?.cancel()
        statusLineDebounceTask = Task { @MainActor [weak self] in
            // The status line can update several times a second while Claude streams; settle first.
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self else { return }
            self.applyStatusLineFallback()

            // Occasionally follow up with a full API fetch to refresh model-specific limits.
            let stale = self.lastAPIFetchAt.map { Date().timeIntervalSince($0) > self.statusLineAPICooldown } ?? true
            if stale {
                await self.refresh(reason: .statusLine)
            }
        }
    }
}
