import SwiftUI
import WidgetKit

struct CodaWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var systemColorScheme

    let entry: CodaWidgetEntry

    private var now: Date { entry.date }
    private var snapshot: UsageSnapshot? { entry.snapshot }

    private var isDark: Bool {
        switch entry.themePreference {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    private var isAccessoryFamily: Bool {
        #if os(iOS)
        return family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
        #else
        return false
        #endif
    }

    private var isFullColor: Bool { renderingMode == .fullColor }

    private var primaryText: Color {
        guard isFullColor else { return .primary }
        return isDark ? CodaTheme.darkInkPrimary : CodaTheme.lightInkPrimary
    }

    private var secondaryText: Color {
        guard isFullColor else { return .secondary }
        return isDark ? CodaTheme.darkInkSecondary : CodaTheme.lightInkSecondary
    }

    private var tertiaryText: Color {
        guard isFullColor else { return .secondary }
        return isDark ? CodaTheme.darkInkTertiary : CodaTheme.lightInkTertiary
    }

    private var cardFill: Color {
        guard isFullColor else { return Color.white.opacity(0.14) }
        return isDark ? CodaTheme.darkCard : CodaTheme.lightCard
    }

    private var cardBorder: Color {
        guard isFullColor else { return Color.white.opacity(0.18) }
        return isDark ? CodaTheme.darkBorder : CodaTheme.lightBorder
    }

    private var trackColor: Color {
        guard isFullColor else { return Color.primary.opacity(0.20) }
        return isDark ? CodaTheme.darkTrack : CodaTheme.lightTrack
    }

    var body: some View {
        widgetBody
            .containerBackground(for: .widget) {
                if isAccessoryFamily {
                    AccessoryWidgetBackground()
                } else if !isFullColor {
                    // Keeps the native frosted platter in Clear / Tinted Home Screen modes.
                    Rectangle().fill(.fill.tertiary)
                } else {
                    LinearGradient(
                        colors: isDark
                            ? [CodaTheme.darkBgTop, CodaTheme.darkBgBottom]
                            : [CodaTheme.lightBgTop, CodaTheme.lightBgBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
    }

    @ViewBuilder
    private var widgetBody: some View {
        switch family {
        case .systemSmall:
            smallView
        case .systemMedium:
            mediumView
        #if os(iOS)
        case .accessoryCircular:
            accessoryCircularView
        case .accessoryRectangular:
            accessoryRectangularView
        case .accessoryInline:
            accessoryInlineView
        #endif
        default:
            smallView
        }
    }

    // MARK: - Small

    private var smallView: some View {
        VStack(spacing: 9) {
            HStack(spacing: 5) {
                brandIcon(size: 11)
                Text("Claude")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryText)
                Spacer()
                if let snapshot {
                    Text(UsageDateParser.shortAge(since: snapshot.fetchedAt, now: now))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(tertiaryText)
                }
            }

            DualRingGaugeView(
                fiveHour: snapshot?.fiveHour,
                weekly: snapshot?.weekly,
                now: now,
                size: 64,
                lineWidth: 6.5,
                monochrome: !isFullColor,
                trackColor: trackColor
            ) {
                centerPercent(size: 13.5)
            }

            HStack(spacing: 7) {
                compactPill(window: snapshot?.fiveHour, label: "5h")
                compactPill(window: snapshot?.weekly, label: "Wk")
            }
        }
        .padding(2)
    }

    @ViewBuilder
    private func centerPercent(size: CGFloat) -> some View {
        if let bottleneck = snapshot?.bottleneck(now: now) {
            Text("\(bottleneck.remainingPercent(now: now))%")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryText)
        } else {
            Text("—")
                .font(.system(size: size - 0.5, weight: .semibold))
                .foregroundStyle(secondaryText)
        }
    }

    private func compactPill(window: UsageWindow?, label: String) -> some View {
        HStack(spacing: 4) {
            if isFullColor {
                Circle().fill(CodaTheme.dotColor(for: window, now: now)).frame(width: 6, height: 6)
            } else {
                Circle().fill(.primary).frame(width: 6, height: 6).widgetAccentable()
            }
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(secondaryText)
            Spacer(minLength: 0)
            Text(window?.compactText(now: now) ?? "—")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryText)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4.5)
        .background(card(cornerRadius: 8))
    }

    // MARK: - Medium

    private var mediumView: some View {
        HStack(spacing: 14) {
            DualRingGaugeView(
                fiveHour: snapshot?.fiveHour,
                weekly: snapshot?.weekly,
                now: now,
                size: 96,
                lineWidth: 9.0,
                monochrome: !isFullColor,
                trackColor: trackColor
            ) {
                VStack(spacing: 0) {
                    centerPercent(size: 19)
                    if snapshot != nil {
                        Text("left")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(tertiaryText)
                    }
                }
            }
            .frame(width: 102)

            VStack(spacing: 9) {
                mediumRow(title: "5-Hour Session", window: snapshot?.fiveHour)
                mediumRow(title: snapshot.flatMap { weeklyTitle($0) } ?? "Weekly Limit", window: snapshot?.weekly)
            }
        }
        .padding(2)
    }

    /// Adds the busiest model-specific weekly limit to the title, e.g. "Weekly · Opus 69%".
    private func weeklyTitle(_ snap: UsageSnapshot) -> String? {
        guard let model = snap.modelWindows.min(by: { $0.remainingFraction(now: now) < $1.remainingFraction(now: now) }),
              model.remainingPercent(now: now) < 100 else {
            return nil
        }
        return "Weekly · \(model.kind.shortLabel) \(model.compactText(now: now))"
    }

    private func mediumRow(title: String, window: UsageWindow?) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                if isFullColor {
                    Text(window?.compactText(now: now) ?? "—")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(CodaTheme.statusColor(for: window, now: now, isDark: isDark))
                } else {
                    Text(window?.compactText(now: now) ?? "—")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .widgetAccentable()
                }
            }

            UsageBarView(
                window: window,
                now: now,
                monochrome: !isFullColor,
                trackColor: trackColor,
                cutoutColor: cardFill,
                isDark: isDark
            )

            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 9))
                    .foregroundStyle(tertiaryText)
                Text(resetText(for: window))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let delta = window?.paceDelta(now: now) {
                    PacePill(delta: delta, monochrome: !isFullColor)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(card(cornerRadius: 11))
    }

    private func card(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(cardFill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 0.75)
            )
    }

    @ViewBuilder
    private func brandIcon(size: CGFloat) -> some View {
        let icon = Image(systemName: "asterisk")
            .font(.system(size: size, weight: .heavy))
        if isFullColor {
            icon.foregroundStyle(CodaTheme.clay)
        } else {
            icon.foregroundStyle(.primary).widgetAccentable()
        }
    }

    private func resetText(for window: UsageWindow?) -> String {
        guard let window else {
            #if os(iOS)
            return "Waiting for Mac sync"
            #else
            return "Waiting for data"
            #endif
        }
        if window.hasReset(now: now) { return "Reset · refreshing soon" }
        if let resetsAt = window.resetsAt {
            return UsageDateParser.relativeCountdown(to: resetsAt, now: now)
        }
        return "Active"
    }

    #if os(iOS)
    // MARK: - Lock Screen

    private var accessoryCircularView: some View {
        DualRingGaugeView(
            fiveHour: snapshot?.fiveHour,
            weekly: snapshot?.weekly,
            now: now,
            size: 50,
            lineWidth: 4.5,
            monochrome: true,
            trackColor: Color.primary.opacity(0.22)
        ) {
            if let bottleneck = snapshot?.bottleneck(now: now) {
                Text("\(bottleneck.remainingPercent(now: now))")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
            } else {
                Text("—").font(.system(size: 12, weight: .semibold))
            }
        }
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "asterisk").font(.system(size: 9, weight: .heavy))
                Text("CLAUDE LEFT")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.4)
                Spacer()
            }
            .foregroundStyle(.secondary)

            accessoryBarRow(label: "5h", window: snapshot?.fiveHour)
            accessoryBarRow(label: "Wk", window: snapshot?.weekly)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accessoryBarRow(label: String, window: UsageWindow?) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, alignment: .leading)
            Gauge(value: window?.remainingFraction(now: now) ?? 0.0, in: 0...1) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinearCapacity)
            .labelsHidden()
            Text(window?.compactText(now: now) ?? "—")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
        }
    }

    private var accessoryInlineView: some View {
        let fh = snapshot?.fiveHour?.compactText(now: now) ?? "—"
        let wk = snapshot?.weekly?.compactText(now: now) ?? "—"
        return Text("\(Image(systemName: "asterisk")) 5h \(fh) · Wk \(wk)")
    }
    #endif
}
