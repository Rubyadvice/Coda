import Foundation

// MARK: - OAuth usage endpoint (`GET https://api.anthropic.com/api/oauth/usage`)
//
// Undocumented endpoint behind Claude Code's `/usage` screen. Every field is decoded
// leniently so a renamed or retyped field degrades to "missing" instead of failing the fetch.

public struct OAuthUsageResponse: Decodable, Sendable, Equatable {
    public struct Period: Decodable, Sendable, Equatable {
        public let utilization: Double?
        public let resetsAt: String?

        enum CodingKeys: String, CodingKey {
            case utilization
            case resetsAt = "resets_at"
        }

        public init(utilization: Double?, resetsAt: String?) {
            self.utilization = utilization
            self.resetsAt = resetsAt
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            utilization = c.lenientDouble(.utilization)
            resetsAt = (try? c.decodeIfPresent(String.self, forKey: .resetsAt)) ?? nil
        }
    }

    public struct ExtraUsagePayload: Decodable, Sendable, Equatable {
        public let isEnabled: Bool?
        public let utilization: Double?

        enum CodingKeys: String, CodingKey {
            case isEnabled = "is_enabled"
            case utilization
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? nil
            utilization = c.lenientDouble(.utilization)
        }
    }

    public let fiveHour: Period?
    public let sevenDay: Period?
    public let sevenDayOAuthApps: Period?
    public let sevenDayOpus: Period?
    public let sevenDaySonnet: Period?
    public let extraUsage: ExtraUsagePayload?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
        case sevenDayOAuthApps = "seven_day_oauth_apps"
        case sevenDayOpus = "seven_day_opus"
        case sevenDaySonnet = "seven_day_sonnet"
        case extraUsage = "extra_usage"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = (try? c.decodeIfPresent(Period.self, forKey: .fiveHour)) ?? nil
        sevenDay = (try? c.decodeIfPresent(Period.self, forKey: .sevenDay)) ?? nil
        sevenDayOAuthApps = (try? c.decodeIfPresent(Period.self, forKey: .sevenDayOAuthApps)) ?? nil
        sevenDayOpus = (try? c.decodeIfPresent(Period.self, forKey: .sevenDayOpus)) ?? nil
        sevenDaySonnet = (try? c.decodeIfPresent(Period.self, forKey: .sevenDaySonnet)) ?? nil
        extraUsage = (try? c.decodeIfPresent(ExtraUsagePayload.self, forKey: .extraUsage)) ?? nil
    }

    public func snapshot(fetchedAt: Date = Date(), plan: String? = nil) throws -> UsageSnapshot {
        let fh = Self.window(.fiveHour, from: fiveHour)
        let wk = Self.window(.weekly, from: sevenDay) ?? Self.window(.weekly, from: sevenDayOAuthApps)
        guard fh != nil || wk != nil else {
            throw UsageParseError.noUsageWindows
        }
        var extra: ExtraUsage?
        if let extraUsage, extraUsage.isEnabled == true {
            extra = ExtraUsage(isEnabled: true, utilization: extraUsage.utilization)
        }
        return UsageSnapshot(
            fetchedAt: fetchedAt,
            source: .oauthAPI,
            plan: plan,
            fiveHour: fh,
            weekly: wk,
            weeklyOpus: Self.window(.weeklyOpus, from: sevenDayOpus),
            weeklySonnet: Self.window(.weeklySonnet, from: sevenDaySonnet),
            extraUsage: extra
        )
    }

    static func window(_ kind: UsageWindowKind, from period: Period?) -> UsageWindow? {
        guard let period, let utilization = period.utilization else { return nil }
        let reset = period.resetsAt.flatMap(UsageDateParser.parseISO8601)
        return UsageWindow(kind: kind, usedPercent: utilization, resetsAt: reset)
    }
}

public enum UsageParseError: LocalizedError, Sendable, Equatable {
    case noUsageWindows
    case noStatusLineRateLimits

    public var errorDescription: String? {
        switch self {
        case .noUsageWindows:
            return "Claude returned no 5-hour or weekly usage. This plan may not have usage limits."
        case .noStatusLineRateLimits:
            return "The saved status line data has no rate limits yet."
        }
    }
}

// MARK: - Claude Code saved login (`Claude Code-credentials` Keychain item / `~/.claude/.credentials.json`)

public struct ClaudeCodeCredentials: Sendable, Equatable {
    public let accessToken: String
    /// Expiry from `expiresAt` (milliseconds since 1970), when present.
    public let expiresAt: Date?
    /// `subscriptionType`, e.g. `pro` or `max`.
    public let subscriptionType: String?

    public init(accessToken: String, expiresAt: Date?, subscriptionType: String?) {
        self.accessToken = accessToken
        self.expiresAt = expiresAt
        self.subscriptionType = subscriptionType
    }

    public func isExpired(now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now
    }

    /// Parses `{"claudeAiOauth": {"accessToken": …, "expiresAt": …, "subscriptionType": …}}`.
    public static func parse(_ data: Data) -> ClaudeCodeCredentials? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let oauth = (root["claudeAiOauth"] as? [String: Any]) ?? root
        guard let token = oauth["accessToken"] as? String, !token.isEmpty else {
            return nil
        }
        var expiry: Date?
        if let ms = (oauth["expiresAt"] as? NSNumber)?.doubleValue {
            // Milliseconds since epoch; tolerate seconds just in case.
            expiry = Date(timeIntervalSince1970: ms > 10_000_000_000 ? ms / 1000 : ms)
        }
        return ClaudeCodeCredentials(
            accessToken: token,
            expiresAt: expiry,
            subscriptionType: oauth["subscriptionType"] as? String
        )
    }
}

// MARK: - Claude Code status line `rate_limits`
//
// Documented at https://code.claude.com/docs/en/statusline — Claude Code pipes this JSON
// to the status line command after each reply (Pro / Max subscribers only):
//   "rate_limits": { "five_hour": { "used_percentage": 23.5, "resets_at": 1738425600 },
//                    "seven_day": { "used_percentage": 41.2, "resets_at": 1738857600 } }

public struct StatusLineRateLimits: Sendable, Equatable {
    public let capturedAt: Date
    public let fiveHour: UsageWindow?
    public let weekly: UsageWindow?

    public init(capturedAt: Date, fiveHour: UsageWindow?, weekly: UsageWindow?) {
        self.capturedAt = capturedAt
        self.fiveHour = fiveHour
        self.weekly = weekly
    }

    /// Parses the full status line payload Claude Code sends on stdin.
    public static func parse(_ data: Data, capturedAt: Date) throws -> StatusLineRateLimits {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = root["rate_limits"] as? [String: Any] else {
            throw UsageParseError.noStatusLineRateLimits
        }
        let fh = window(.fiveHour, from: limits["five_hour"])
        let wk = window(.weekly, from: limits["seven_day"])
        guard fh != nil || wk != nil else {
            throw UsageParseError.noStatusLineRateLimits
        }
        return StatusLineRateLimits(capturedAt: capturedAt, fiveHour: fh, weekly: wk)
    }

    private static func window(_ kind: UsageWindowKind, from raw: Any?) -> UsageWindow? {
        guard let dict = raw as? [String: Any],
              let used = (dict["used_percentage"] as? NSNumber)?.doubleValue else {
            return nil
        }
        var reset: Date?
        if let epoch = (dict["resets_at"] as? NSNumber)?.doubleValue {
            reset = Date(timeIntervalSince1970: epoch)
        } else if let iso = dict["resets_at"] as? String {
            reset = UsageDateParser.parseISO8601(iso)
        }
        return UsageWindow(kind: kind, usedPercent: used, resetsAt: reset)
    }
}

// MARK: - Helpers

extension KeyedDecodingContainer {
    /// Decodes a number that might arrive as a Double, an Int or a numeric String.
    func lenientDouble(_ key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return Double(i) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s) }
        return nil
    }
}
