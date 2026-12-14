import AppKit
import SwiftUI

struct UsagePopoverView: View {
    @Bindable var monitor: UsageMonitor
    @Bindable var loginManager: LaunchAtLoginManager
    let onClosePopover: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hookMessage: String?
    @State private var showSettings = false
    @State private var hookEnabled = false

    private var isDark: Bool { colorScheme == .dark }
    private var trackColor: Color { isDark ? CodaTheme.darkTrack : CodaTheme.lightTrack }
    private var cardFill: Color { isDark ? CodaTheme.darkCard : CodaTheme.lightCard }
    private var cardBorder: Color { isDark ? CodaTheme.darkBorder : CodaTheme.lightBorder }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header
                if let snapshot = monitor.snapshot {
                    hero(snapshot: snapshot, now: context.date)
                    if !snapshot.modelWindows.isEmpty || snapshot.extraUsage != nil {
                        extrasCard(snapshot: snapshot, now: context.date)
                    }
                } else {
                    emptyState
                }
                if let error = monitor.lastError {
                    errorBanner(error)
                }
                if showSettings {
                    settingsCard
                }
                footer(now: context.date)
            }
            .padding(14)
            .frame(width: 340)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            CodaMark(weight: .small)
                .foregroundStyle(CodaTheme.coral)
                .frame(height: 16)
            Text("Claude Usage")
                .font(.system(size: 14, weight: .semibold))
            if let plan = monitor.snapshot?.planDisplayName {
                Text(plan)
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(CodaTheme.clay.opacity(0.18)))
                    .foregroundStyle(CodaTheme.clay)
            }
            Spacer()
            Button {
                Task { await monitor.refresh(reason: .manual) }
            } label: {
                if monitor.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .disabled(monitor.isRefreshing)
            .help("Refresh now")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showSettings.toggle() }
            } label: {
                Image(systemName: showSettings ? "gearshape.fill" : "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
        }
    }

    // MARK: - Usage

    private func hero(snapshot: UsageSnapshot, now: Date) -> some View {
        HStack(alignment: .center, spacing: 14) {
            DualRingGaugeView(
                fiveHour: snapshot.fiveHour,
                weekly: snapshot.weekly,
                now: now,
                size: 92,
                lineWidth: 9,
                monochrome: false,
                trackColor: trackColor
            ) {
                VStack(spacing: 0) {
                    Text(snapshot.bottleneck(now: now)?.compactText(now: now) ?? "—")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("left")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 10) {
                windowRow(snapshot.fiveHour, title: "5-Hour Session", ring: "Outer ring", now: now)
                windowRow(snapshot.weekly, title: "Weekly Limit", ring: "Inner ring", now: now)
            }
        }
        .padding(12)
        .background(card)
    }

    private func windowRow(_ window: UsageWindow?, title: String, ring: String, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text(window?.compactText(now: now) ?? "—")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CodaTheme.statusColor(for: window, now: now, isDark: isDark))
            }
            UsageBarView(window: window, now: now, monochrome: false, trackColor: trackColor, cutoutColor: cardFill, isDark: isDark, height: 5.5)
            HStack(spacing: 4) {
                Text(resetText(window, now: now))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(window?.resetsAt.map { UsageDateParser.localTimestampString(for: $0, now: now) } ?? ring)
                Spacer(minLength: 4)
                if let delta = window?.paceDelta(now: now) {
                    PacePill(delta: delta, monochrome: false)
                        .help("Compared with using this window at an even pace until it resets")
                }
            }
        }
    }

    private func resetText(_ window: UsageWindow?, now: Date) -> String {
        guard let window else { return "Not reported" }
        if window.hasReset(now: now) { return "Reset · refreshing soon" }
        guard let resetsAt = window.resetsAt else { return "\(window.usedPercentRounded(now: now))% used" }
        return "\(window.usedPercentRounded(now: now))% used · \(UsageDateParser.relativeCountdown(to: resetsAt, now: now))"
    }

    private func extrasCard(snapshot: UsageSnapshot, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(snapshot.modelWindows) { window in
                HStack {
                    Text(window.kind.title).font(.system(size: 11, weight: .medium))
                    Spacer()
                    if let resetsAt = window.resetsAt, !window.hasReset(now: now) {
                        Text(UsageDateParser.relativeCountdown(to: resetsAt, now: now))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                    Text("\(window.compactText(now: now)) left")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(CodaTheme.statusColor(for: window, now: now, isDark: isDark))
                }
            }
            if let extra = snapshot.extraUsage, extra.isEnabled {
                HStack {
                    Text("Extra usage this month").font(.system(size: 11, weight: .medium))
                    Spacer()
                    Text(extra.utilization.map { "\(Int($0.rounded()))% of limit" } ?? "On")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(card)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            if monitor.isRefreshing {
                ProgressView()
                Text("Checking Claude usage…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                Text("No usage yet").font(.system(size: 13, weight: .semibold))
                Text("Coda reads the login Claude Code saved on this Mac. Run `claude` once to sign in, then refresh.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(card)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(CodaTheme.amber)
                .font(.system(size: 11))
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(CodaTheme.amber.opacity(0.12)))
    }

    // MARK: - Status line hook (shown in Settings)

    private var statusLineSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(
                get: { hookEnabled },
                set: { setHook(enabled: $0) }
            )) {
                HStack(spacing: 5) {
                    Image(systemName: "bolt.horizontal.circle")
                        .foregroundStyle(CodaTheme.clay)
                    Text("Instant updates from Claude Code")
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 11.5))

            Text(hookStatusText)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button(StatusLineFile.isScriptInstalled ? "Reinstall Hook" : "Install Hook") {
                    do {
                        try StatusLineFile.installScript()
                        hookMessage = "Installed to ~/.claude/coda/coda-statusline.sh"
                    } catch {
                        hookMessage = "Couldn't install: \(error.localizedDescription)"
                    }
                }
                Button("Copy settings.json Snippet") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(StatusLineFile.settingsSnippet, forType: .string)
                    hookMessage = "Copied. Paste it into ~/.claude/settings.json."
                }
            }
            .controlSize(.small)

            if let hookMessage {
                Text(hookMessage).font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .onAppear { hookEnabled = StatusLineFile.isConfiguredInClaudeSettings }
    }

    private var hookStatusText: String {
        guard hookEnabled else {
            return "Claude Code tells its status line your limits after every reply. Turn this on and Coda adds its hook to ~/.claude/settings.json (any status line you already have keeps working)."
        }
        if let last = StatusLineFile.lastWrittenAt {
            let age = UsageDateParser.shortAge(since: last)
            return "Connected · last update \(age == "now" ? "just now" : "\(age) ago")"
        }
        return "Connected · waiting for Claude Code's next reply"
    }

    private func setHook(enabled: Bool) {
        do {
            if enabled {
                try StatusLineFile.enableInClaudeSettings()
                hookMessage = "Added to ~/.claude/settings.json (backup saved as settings.json.coda-backup)."
            } else {
                try StatusLineFile.disableInClaudeSettings()
                hookMessage = "Removed from ~/.claude/settings.json."
            }
        } catch {
            hookMessage = "Couldn't update ~/.claude/settings.json: \(error.localizedDescription)"
        }
        hookEnabled = StatusLineFile.isConfiguredInClaudeSettings
    }

    // MARK: - Settings

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            labeled("Menu bar") {
                Picker("", selection: $monitor.displayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { Text($0.shortLabel).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            labeled("Icon") {
                Picker("", selection: $monitor.ringStyle) {
                    ForEach(MenuBarRingStyle.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            labeled("Refresh") {
                Picker("", selection: $monitor.refreshInterval) {
                    ForEach(RefreshIntervalOption.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            labeled("Widgets") {
                Picker("", selection: $monitor.widgetTheme) {
                    ForEach(WidgetThemePreference.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Toggle("Launch at login", isOn: Binding(
                get: { loginManager.isEnabled },
                set: { loginManager.setEnabled($0) }
            ))
            .font(.system(size: 11.5))
            if let err = loginManager.errorMessage {
                Text(err).font(.system(size: 10)).foregroundStyle(CodaTheme.red)
            }
            Divider()
            statusLineSection
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    // MARK: - Footer

    private func footer(now: Date) -> some View {
        HStack {
            if let snapshot = monitor.snapshot {
                let age = UsageDateParser.shortAge(since: snapshot.fetchedAt, now: now)
                Text("Updated \(age == "now" ? "just now" : "\(age) ago") · \(snapshot.source.label)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(cardFill)
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(cardBorder, lineWidth: 0.75))
    }
}
