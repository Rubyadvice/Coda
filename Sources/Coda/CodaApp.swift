import AppKit
import SwiftUI

@main
struct CodaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = UsageMonitor()
    private let loginManager = LaunchAtLoginManager()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        popover.contentViewController = NSHostingController(
            rootView: UsagePopoverView(
                monitor: monitor,
                loginManager: loginManager,
                onClosePopover: { [weak self] in
                    self?.popover.performClose(nil)
                }
            )
        )
        popover.behavior = .transient
        popover.animates = true

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        monitor.onStateChange = { [weak self] in
            self?.updateStatusBarButton()
        }

        updateStatusBarButton()
        monitor.start()
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        if isRightClick {
            showContextMenu(on: sender)
        } else {
            togglePopover(relativeTo: sender)
        }
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(button)
        } else {
            loginManager.refreshState()
            monitor.refreshIfStaleOnPopoverOpen()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showContextMenu(on button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(button)
        }

        let menu = NSMenu()
        let refreshItem = NSMenuItem(
            title: monitor.isRefreshing ? "Refreshing…" : "Refresh Claude Usage",
            action: #selector(triggerManualRefresh),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        refreshItem.isEnabled = !monitor.isRefreshing
        menu.addItem(refreshItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Coda", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func triggerManualRefresh() {
        Task { @MainActor [weak self] in
            await self?.monitor.refresh(reason: .manual)
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    private func updateStatusBarButton() {
        guard let button = statusItem?.button else { return }

        button.image = MenuBarIconRenderer.makeDualRingImage(
            snapshot: monitor.snapshot,
            style: monitor.ringStyle,
            isInitialLoading: monitor.isRefreshing && monitor.snapshot == nil
        )

        let label: String
        if let snapshot = monitor.snapshot {
            label = snapshot.formattedMenuBarTitle(for: monitor.displayMode)
        } else {
            label = monitor.displayMode == .ringsOnly ? "" : (monitor.isRefreshing ? "…" : "—")
        }

        if label.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition = .imageOnly
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .medium),
                .baselineOffset: -0.25
            ]
            button.attributedTitle = NSAttributedString(string: " \(label)", attributes: attrs)
            button.imagePosition = .imageLeading
        }

        if let snapshot = monitor.snapshot {
            let fh = snapshot.fiveHour?.compactText() ?? "—"
            let wk = snapshot.weekly?.compactText() ?? "—"
            button.toolTip = "Claude usage left — 5h: \(fh) · Weekly: \(wk)"
        } else if let error = monitor.lastError {
            button.toolTip = "Coda — \(error)"
        } else {
            button.toolTip = "Coda — Checking Claude usage…"
        }
    }
}
