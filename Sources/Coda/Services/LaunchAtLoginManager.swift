import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
public final class LaunchAtLoginManager {
    public static let launchAgentLabel = "dev.evan.coda"

    public private(set) var isEnabled: Bool = false
    public private(set) var errorMessage: String?

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.launchAgentLabel).plist")
    }

    public init() {
        refreshState()
    }

    public func refreshState() {
        if SMAppService.mainApp.status == .enabled {
            isEnabled = true
            return
        }
        isEnabled = FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    public func setEnabled(_ enabled: Bool) {
        errorMessage = nil

        if enabled {
            // Prefer native SMAppService when running inside an installed .app bundle;
            // fall back cleanly to ~/Library/LaunchAgents for ad-hoc local builds.
            if Bundle.main.bundleURL.pathExtension == "app" {
                do {
                    try SMAppService.mainApp.register()
                    if SMAppService.mainApp.status == .enabled {
                        removeLaunchAgentPlistIfPresent()
                        isEnabled = true
                        return
                    }
                } catch {
                    // Fall through to LaunchAgent plist fallback
                }
            }

            do {
                try writeLaunchAgentPlist()
                isEnabled = true
            } catch {
                errorMessage = "Could not enable Launch at Login: \(error.localizedDescription)"
                refreshState()
            }
        } else {
            if SMAppService.mainApp.status == .enabled {
                try? SMAppService.mainApp.unregister()
            }
            removeLaunchAgentPlistIfPresent()
            refreshState()
        }
    }

    private func preferredExecutablePath() -> String {
        let installedExec = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Coda.app/Contents/MacOS/Coda")
            .path
        if FileManager.default.isExecutableFile(atPath: installedExec) {
            return installedExec
        }
        return Bundle.main.executablePath ?? installedExec
    }

    private func writeLaunchAgentPlist() throws {
        let fm = FileManager.default
        let dir = launchAgentURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": Self.launchAgentLabel,
            "ProgramArguments": [preferredExecutablePath()],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: launchAgentURL, options: .atomic)
    }

    private func removeLaunchAgentPlistIfPresent() {
        try? FileManager.default.removeItem(at: launchAgentURL)
    }
}
