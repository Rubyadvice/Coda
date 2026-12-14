import Foundation

public protocol UsageFetching: Sendable {
    func fetchUsage() async throws -> UsageSnapshot
}

public enum ClaudeUsageError: LocalizedError, Sendable, Equatable {
    case notSignedIn
    case loginExpired
    case unauthorized
    case rateLimited
    case http(Int)
    case network(String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .notSignedIn:
            return "No Claude Code login found. Install Claude Code and run `claude` once to sign in."
        case .loginExpired:
            return "Claude Code's saved login has expired. Run any `claude` command to refresh it."
        case .unauthorized:
            return "Claude rejected the saved login (401). Run `claude` to sign in again."
        case .rateLimited:
            return "Claude's usage endpoint is rate limiting requests. Coda will try again later."
        case .http(let code):
            return "Claude's usage endpoint returned HTTP \(code)."
        case .network(let detail):
            return "Network error: \(detail)"
        case .invalidResponse(let detail):
            return "Couldn't read Claude's usage response: \(detail)"
        }
    }
}

/// Reads Claude Code's saved OAuth login. Coda only ever *reads* it: it never refreshes the token,
/// because Claude Code's refresh token is single-use and spending it would sign Claude Code out.
public struct ClaudeCredentialsReader: Sendable {
    public static let keychainService = "Claude Code-credentials"

    public init() {}

    public func load() -> ClaudeCodeCredentials? {
        if let data = readKeychain(), let creds = ClaudeCodeCredentials.parse(data) {
            return creds
        }
        for url in credentialFileCandidates() {
            if let data = try? Data(contentsOf: url), let creds = ClaudeCodeCredentials.parse(data) {
                return creds
            }
        }
        return nil
    }

    func credentialFileCandidates() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var urls: [URL] = []
        if let configDir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !configDir.isEmpty {
            urls.append(URL(fileURLWithPath: configDir).appendingPathComponent(".credentials.json"))
        }
        urls.append(home.appendingPathComponent(".claude/.credentials.json"))
        urls.append(home.appendingPathComponent(".config/claude/.credentials.json"))
        return urls
    }

    /// Uses `/usr/bin/security`, the same tool Claude Code writes the item with, so macOS
    /// normally doesn't show an access prompt.
    private func readKeychain() -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", Self.keychainService, "-w"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let trimmed = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : Data(trimmed.utf8)
    }
}

/// Fetches usage from `GET https://api.anthropic.com/api/oauth/usage` (the data behind Claude Code's `/usage`).
/// Undocumented: if Anthropic changes it, Coda falls back to the status line file.
public actor ClaudeUsageService: UsageFetching {
    public static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    private let credentials: ClaudeCredentialsReader
    private let session: URLSession

    public init(credentials: ClaudeCredentialsReader = ClaudeCredentialsReader()) {
        self.credentials = credentials
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    public func fetchUsage() async throws -> UsageSnapshot {
        guard let creds = credentials.load() else {
            throw ClaudeUsageError.notSignedIn
        }
        if creds.isExpired() {
            throw ClaudeUsageError.loginExpired
        }

        var request = URLRequest(url: Self.usageURL)
        request.httpMethod = "GET"
        request.setValue("Bearer \(creds.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Coda/1.0 (macOS usage widget)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ClaudeUsageError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ClaudeUsageError.invalidResponse("not an HTTP response")
        }
        switch http.statusCode {
        case 200:
            break
        case 401, 403:
            throw ClaudeUsageError.unauthorized
        case 429:
            throw ClaudeUsageError.rateLimited
        default:
            throw ClaudeUsageError.http(http.statusCode)
        }

        do {
            let decoded = try JSONDecoder().decode(OAuthUsageResponse.self, from: data)
            return try decoded.snapshot(fetchedAt: Date(), plan: creds.subscriptionType)
        } catch let error as UsageParseError {
            throw error
        } catch {
            throw ClaudeUsageError.invalidResponse(error.localizedDescription)
        }
    }
}

/// The file `coda-statusline.sh` writes from Claude Code's status line payload.
public enum StatusLineFile {
    public static let darwinNotification = "dev.evan.coda.statusline"

    public static var directoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/coda", isDirectory: true)
    }

    public static var payloadURL: URL {
        directoryURL.appendingPathComponent("statusline.json")
    }

    public static var installedScriptURL: URL {
        directoryURL.appendingPathComponent("coda-statusline.sh")
    }

    /// Reads the latest rate limits, stamped with the file's modification time.
    public static func read() -> StatusLineRateLimits? {
        let url = payloadURL
        guard let data = try? Data(contentsOf: url) else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = (attrs?[.modificationDate] as? Date) ?? Date()
        return try? StatusLineRateLimits.parse(data, capturedAt: modified)
    }

    public static var lastWrittenAt: Date? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: payloadURL.path)
        return attrs?[.modificationDate] as? Date
    }

    /// Copies the bundled hook script to `~/.claude/coda/coda-statusline.sh` and makes it executable.
    public static func installScript() throws {
        guard let bundled = Bundle.main.url(forResource: "coda-statusline", withExtension: "sh") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        if fm.fileExists(atPath: installedScriptURL.path) {
            try fm.removeItem(at: installedScriptURL)
        }
        try fm.copyItem(at: bundled, to: installedScriptURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installedScriptURL.path)
    }

    public static var isScriptInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: installedScriptURL.path)
    }

    /// The `statusLine` block to add to `~/.claude/settings.json`.
    public static var settingsSnippet: String {
        """
        "statusLine": {
          "type": "command",
          "command": "~/.claude/coda/coda-statusline.sh"
        }
        """
    }
}
