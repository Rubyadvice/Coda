import SwiftUI

struct UsageDashboardView: View {
    @Bindable var store: IOSUsageStore
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var trackColor: Color { Color.primary.opacity(0.09) }
    private var cardFill: Color { Color(.secondarySystemGroupedBackground) }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                ScrollView {
                    VStack(spacing: 16) {
                        if let snapshot = store.snapshot {
                            heroCard(snapshot: snapshot, now: context.date)
                            windowCard(snapshot.fiveHour, title: "5-Hour Session", subtitle: "Outer ring", now: context.date)
                            windowCard(snapshot.weekly, title: "Weekly Limit", subtitle: "Inner ring", now: context.date)
                            ForEach(snapshot.modelWindows) { window in
                                windowCard(window, title: window.kind.title, subtitle: "Model limit", now: context.date)
                            }
                            if let extra = snapshot.extraUsage, extra.isEnabled {
                                extraUsageCard(extra)
                            }
                        } else {
                            emptySyncCard
                        }
                        widgetThemeCard
                        syncFooter(now: context.date)
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))
                .refreshable {
                    store.syncFromCloud()
                }
            }
            .navigationTitle("Coda")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.syncFromCloud()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .tint(CodaTheme.clay)
    }

    private func heroCard(snapshot: UsageSnapshot, now: Date) -> some View {
        VStack(spacing: 14) {
            DualRingGaugeView(
                fiveHour: snapshot.fiveHour,
                weekly: snapshot.weekly,
                now: now,
                size: 140,
                lineWidth: 13,
                monochrome: false,
                trackColor: trackColor
            ) {
                VStack(spacing: 2) {
                    Text(snapshot.bottleneck(now: now)?.compactText(now: now) ?? "—")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("left")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)

            HStack(spacing: 6) {
                Image(systemName: "asterisk")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(CodaTheme.clay)
                Text("Claude usage left")
                    .font(.subheadline.weight(.semibold))
                if let plan = snapshot.planDisplayName {
                    Text(plan)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(CodaTheme.clay.opacity(0.18)))
                        .foregroundStyle(CodaTheme.clay)
                }
            }

            Text("Synced from Mac \(relativeAge(since: snapshot.fetchedAt, now: now))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardFill))
    }

    private func windowCard(_ window: UsageWindow?, title: String, subtitle: String, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(window?.compactText(now: now) ?? "—")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CodaTheme.statusColor(for: window, now: now, isDark: isDark))
            }

            UsageBarView(window: window, now: now, monochrome: false, trackColor: trackColor, cutoutColor: cardFill, isDark: isDark, height: 8)

            HStack {
                if let window, let resetsAt = window.resetsAt, !window.hasReset(now: now) {
                    Label(UsageDateParser.relativeCountdown(to: resetsAt, now: now), systemImage: "clock")
                    Spacer()
                    Text(UsageDateParser.localTimestampString(for: resetsAt, now: now))
                } else if let window, window.hasReset(now: now) {
                    Label("Reset · waiting for the next Mac sync", systemImage: "arrow.clockwise")
                    Spacer()
                } else {
                    Text("Not reported")
                    Spacer()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let window, let delta = window.paceDelta(now: now) {
                HStack(spacing: 6) {
                    PacePill(delta: delta, monochrome: false)
                    Text(delta >= 0 ? "More left than an even pace" : "Using faster than an even pace")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(window.usedPercentRounded(now: now))% used")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardFill))
    }

    private func extraUsageCard(_ extra: ExtraUsage) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Extra usage").font(.headline)
                Text("Pay-as-you-go beyond your plan this month").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(extra.utilization.map { "\(Int($0.rounded()))%" } ?? "On")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardFill))
    }

    private var emptySyncCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "laptopcomputer.and.iphone")
                .font(.system(size: 34))
                .foregroundStyle(CodaTheme.clay)
            Text("Waiting for your Mac")
                .font(.headline)
            Text("Coda on your Mac reads your Claude usage and syncs it here through iCloud. Open Coda on your Mac, signed in to the same Apple Account, and this fills in automatically.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(cardFill))
    }

    private var widgetThemeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Widget appearance").font(.headline)
            Picker("Widget appearance", selection: $store.widgetTheme) {
                ForEach(WidgetThemePreference.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cardFill))
    }

    private func syncFooter(now: Date) -> some View {
        VStack(spacing: 4) {
            if let source = store.snapshot?.source {
                Text("Source: \(source.label) on your Mac")
            }
            if let checked = store.lastCheckedAt {
                Text("Checked iCloud \(relativeAge(since: checked, now: now))")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }

    private func relativeAge(since date: Date, now: Date) -> String {
        let age = UsageDateParser.shortAge(since: date, now: now)
        return age == "now" ? "just now" : "\(age) ago"
    }
}
