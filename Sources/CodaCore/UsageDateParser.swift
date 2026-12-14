import Foundation

public enum UsageDateParser {
    /// Parses ISO-8601 timestamps, including the microsecond precision Anthropic returns
    /// (`2026-12-14T23:59:59.943648+00:00`), which `ISO8601DateFormatter` rejects on its own.
    public static func parseISO8601(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let normalized = truncateFractionalSeconds(trimmed)

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: normalized) {
            return date
        }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: normalized)
    }

    /// Cuts fractional seconds to 3 digits: `…59.943648+00:00` → `…59.943+00:00`.
    static func truncateFractionalSeconds(_ s: String) -> String {
        guard let dot = s.firstIndex(of: ".") else { return s }
        var end = s.index(after: dot)
        while end < s.endIndex, s[end].isNumber {
            end = s.index(after: end)
        }
        let digits = s[s.index(after: dot)..<end]
        guard digits.count > 3 else { return s }
        return String(s[..<dot]) + "." + digits.prefix(3) + String(s[end...])
    }

    public static func relativeCountdown(to target: Date, now: Date = Date()) -> String {
        let seconds = Int(target.timeIntervalSince(now))
        if seconds <= 0 {
            return "Reset"
        }

        let days = seconds / 86_400
        let hours = (seconds % 86_400) / 3_600
        let minutes = (seconds % 3_600) / 60

        if days > 0 {
            return hours > 0 ? "Resets in \(days)d \(hours)h" : "Resets in \(days)d"
        } else if hours > 0 {
            return minutes > 0 ? "Resets in \(hours)h \(minutes)m" : "Resets in \(hours)h"
        } else if minutes > 0 {
            return "Resets in \(minutes)m"
        } else {
            return "Resets in <1m"
        }
    }

    public static func localTimestampString(for target: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let timeFormatter = DateFormatter()
        timeFormatter.locale = .current
        timeFormatter.dateStyle = .none
        timeFormatter.timeStyle = .short
        let timePart = timeFormatter.string(from: target)

        if calendar.isDate(target, inSameDayAs: now) {
            return "Today, \(timePart)"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(target, inSameDayAs: tomorrow) {
            return "Tomorrow, \(timePart)"
        }

        let dayFormatter = DateFormatter()
        dayFormatter.locale = .current
        dayFormatter.setLocalizedDateFormatFromTemplate("EEE, MMM d")
        return "\(dayFormatter.string(from: target)), \(timePart)"
    }

    /// Short age label: `now`, `4m`, `2h`, `3d`.
    public static func shortAge(since date: Date, now: Date = Date()) -> String {
        let secs = max(0, Int(now.timeIntervalSince(date)))
        if secs < 60 { return "now" }
        if secs < 3_600 { return "\(secs / 60)m" }
        if secs < 86_400 { return "\(secs / 3_600)h" }
        return "\(secs / 86_400)d"
    }
}
