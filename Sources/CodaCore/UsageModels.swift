import Foundation

// MARK: - Usage Windows

/// The Claude subscription limit windows Coda tracks.
public enum UsageWindowKind: String, Codable, Sendable, CaseIterable {
    case fiveHour
    case weekly
    case weeklyOpus
    case weeklySonnet

    public var title: String {
        switch self {
        case .fiveHour: return "5-Hour Session"
        case .weekly: return "Weekly Limit"
        case .weeklyOpus: return "Weekly · Opus"
        case .weeklySonnet: return "Weekly · Sonnet"
        }
    }

    public var shortLabel: String {
        switch self {
        case .fiveHour: return "5h"
        case .weekly: return "Wk"
        case .weeklyOpus: return "Opus"
        case .weeklySonnet: return "Sonnet"
        }
    }

    /// Total length of the rolling window in seconds.
    public var duration: TimeInterval {
        switch self {
        case .fiveHour: return 5 * 3_600
        case .weekly, .weeklyOpus, .weeklySonnet: return 7 * 86_400
        }
    }
}

public enum UsageHealthTier: String, Codable, Sendable, Equatable {
    case healthy
    case warning
    case critical
    case unavailable
}

/// One Claude rate-limit window. Claude reports *used* percent (0–100);
/// Coda displays *remaining*, so rings drain as you use Claude.
public struct UsageWindow: Codable, Sendable, Equatable, Identifiable {
    public let kind: UsageWindowKind
    /// Percent of the window consumed, `0 ... 100` (can exceed 100 when over the limit).
    public let usedPercent: Double
    public let resetsAt: Date?

    public var id: String { kind.rawValue }

    public init(kind: UsageWindowKind, usedPercent: Double, resetsAt: Date?) {
        self.kind = kind
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }

    /// True once the reset time has passed: the window has started over even if we haven't re-fetched yet.
    public func hasReset(now: Date = Date()) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= now
    }

    /// Remaining fraction `0.0 ... 1.0`. After the reset time passes, the window is treated as full again.
    public func remainingFraction(now: Date = Date()) -> Double {
        if hasReset(now: now) { return 1.0 }
        return min(max(1.0 - usedPercent / 100.0, 0.0), 1.0)
    }

    public func remainingPercent(now: Date = Date()) -> Int {
        Int((remainingFraction(now: now) * 100.0).rounded())
    }

    public func usedPercentRounded(now: Date = Date()) -> Int {
        100 - remainingPercent(now: now)
    }

    public func healthTier(now: Date = Date()) -> UsageHealthTier {
        let pct = remainingPercent(now: now)
        if pct >= 50 { return .healthy }
        if pct >= 20 { return .warning }
        return .critical
    }

    /// Remaining fraction you'd have if usage were spread evenly across the window.
    /// Halfway to reset → `0.50`.
    public func expectedRemainingFraction(now: Date = Date()) -> Double? {
        guard let resetsAt, !hasReset(now: now) else { return nil }
        let left = resetsAt.timeIntervalSince(now)
        return min(max(left / kind.duration, 0.0), 1.0)
    }

    /// Positive = ahead of an even pace (more left than expected); negative = burning faster.
    public func paceDelta(now: Date = Date()) -> Int? {
        guard let expected = expectedRemainingFraction(now: now) else { return nil }
        return remainingPercent(now: now) - Int((expected * 100.0).rounded())
    }

    public func compactText(now: Date = Date()) -> String {
        "\(remainingPercent(now: now))%"
    }
}

/// Pay-as-you-go "extra usage" beyond the plan, when enabled on the account.
public struct ExtraUsage: Codable, Sendable, Equatable {
    public let isEnabled: Bool
    /// Percent of the monthly extra-usage limit spent, `0 ... 100`.
    public let utilization: Double?

    public init(isEnabled: Bool, utilization: Double?) {
        self.isEnabled = isEnabled
        self.utilization = utilization
    }
}

// MARK: - Snapshot

public enum UsageSource: String, Codable, Sendable {
    /// `api.anthropic.com/api/oauth/usage` with Claude Code's saved login.
    case oauthAPI
    /// The `rate_limits` block Claude Code hands its status line after each reply.
    case statusLine
    case preview

    public var label: String {
        switch self {
        case .oauthAPI: return "Claude usage API"
        case .statusLine: return "Claude Code status line"
        case .preview: return "Preview"
        }
    }
}

public struct UsageSnapshot: Codable, Sendable, Equatable {
    public let fetchedAt: Date
    public let source: UsageSource
    public let plan: String?
    public let fiveHour: UsageWindow?
    public let weekly: UsageWindow?
    public let weeklyOpus: UsageWindow?
    public let weeklySonnet: UsageWindow?
    public let extraUsage: ExtraUsage?

    public init(
        fetchedAt: Date = Date(),
        source: UsageSource,
        plan: String? = nil,
        fiveHour: UsageWindow?,
        weekly: UsageWindow?,
        weeklyOpus: UsageWindow? = nil,
        weeklySonnet: UsageWindow? = nil,
        extraUsage: ExtraUsage? = nil
    ) {
        self.fetchedAt = fetchedAt
        self.source = source
        self.plan = plan
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.weeklyOpus = weeklyOpus
        self.weeklySonnet = weeklySonnet
        self.extraUsage = extraUsage
    }

    /// Model-specific weekly windows that are present, for secondary rows.
    public var modelWindows: [UsageWindow] {
        [weeklyOpus, weeklySonnet].compactMap { $0 }
    }

    /// Whichever of the main windows has the least left.
    public func bottleneck(now: Date = Date()) -> UsageWindow? {
        let candidates = [fiveHour, weekly].compactMap { $0 }
        return candidates.min { $0.remainingFraction(now: now) < $1.remainingFraction(now: now) }
    }

    public var planDisplayName: String? {
        guard let plan, !plan.isEmpty else { return nil }
        switch plan.lowercased() {
        case "pro": return "Pro"
        case "max": return "Max"
        case "team": return "Team"
        case "enterprise": return "Enterprise"
        default: return plan.prefix(1).uppercased() + plan.dropFirst()
        }
    }

    /// Replaces the 5-hour and weekly windows with fresher status-line values,
    /// keeping model-specific and extra-usage data from the last API fetch.
    public func merging(statusLine: StatusLineRateLimits) -> UsageSnapshot {
        UsageSnapshot(
            fetchedAt: statusLine.capturedAt,
            source: .statusLine,
            plan: plan,
            fiveHour: statusLine.fiveHour ?? fiveHour,
            weekly: statusLine.weekly ?? weekly,
            weeklyOpus: weeklyOpus,
            weeklySonnet: weeklySonnet,
            extraUsage: extraUsage
        )
    }

    public func formattedMenuBarTitle(for mode: MenuBarDisplayMode, now: Date = Date()) -> String {
        switch mode {
        case .both:
            let fh = fiveHour?.compactText(now: now) ?? "—"
            let wk = weekly?.compactText(now: now) ?? "—"
            return "\(fh) · \(wk)"
        case .bottleneck:
            return bottleneck(now: now)?.compactText(now: now) ?? "—"
        case .fiveHourOnly:
            return fiveHour?.compactText(now: now) ?? "—"
        case .weeklyOnly:
            return weekly?.compactText(now: now) ?? "—"
        case .ringsOnly:
            return ""
        }
    }

    public static let previewSample: UsageSnapshot = {
        let now = Date()
        return UsageSnapshot(
            fetchedAt: now,
            source: .preview,
            plan: "max",
            fiveHour: UsageWindow(kind: .fiveHour, usedPercent: 28, resetsAt: now.addingTimeInterval(3 * 3_600 + 10 * 60)),
            weekly: UsageWindow(kind: .weekly, usedPercent: 46, resetsAt: now.addingTimeInterval(3 * 86_400 + 5 * 3_600)),
            weeklyOpus: UsageWindow(kind: .weeklyOpus, usedPercent: 31, resetsAt: now.addingTimeInterval(3 * 86_400 + 5 * 3_600))
        )
    }()
}

// MARK: - Preferences

public enum MenuBarDisplayMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case both
    case bottleneck
    case fiveHourOnly = "fiveHour"
    case weeklyOnly = "weekly"
    case ringsOnly

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .both: return "Both"
        case .bottleneck: return "Lowest"
        case .fiveHourOnly: return "5h"
        case .weeklyOnly: return "Weekly"
        case .ringsOnly: return "Icon only"
        }
    }
}

public enum MenuBarRingStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    /// The Coda mark inside a ring that shows what's left of the tighter limit (the default).
    case markRing
    /// The Coda mark on its own; pair it with a text display mode to see the numbers.
    case glyph
    case dual
    case singleLowest

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dual: return "Dual Rings"
        case .singleLowest: return "Single (Lowest)"
        case .markRing: return "Coda Ring"
        case .glyph: return "Coda Mark"
        }
    }
}

public enum WidgetThemePreference: String, CaseIterable, Codable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .system: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum RefreshIntervalOption: Int, CaseIterable, Codable, Sendable, Identifiable {
    case twoMinutes = 120
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case manual = 0

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .twoMinutes: return "Every 2 min"
        case .fiveMinutes: return "Every 5 min"
        case .fifteenMinutes: return "Every 15 min"
        case .manual: return "Manual + Status Line"
        }
    }
}
