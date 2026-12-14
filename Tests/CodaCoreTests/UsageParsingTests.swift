import Foundation
import XCTest
@testable import CodaCore

final class UsageParsingTests: XCTestCase {
    func testDecodesOAuthUsageResponse() throws {
        let json = """
        {
          "five_hour": { "utilization": 37.0, "resets_at": "2026-12-14T23:59:59.943648+00:00" },
          "seven_day": { "utilization": 12, "resets_at": "2026-12-19T15:00:00.000000+00:00" },
          "seven_day_oauth_apps": null,
          "seven_day_opus": { "utilization": 0.0, "resets_at": null },
          "seven_day_sonnet": null,
          "extra_usage": { "is_enabled": true, "monthly_limit": 5000, "used_credits": 1250, "utilization": 25.0 },
          "some_future_field": { "anything": [1, 2, 3] }
        }
        """.data(using: .utf8)!

        let response = try JSONDecoder().decode(OAuthUsageResponse.self, from: json)
        let now = UsageDateParser.parseISO8601("2026-12-14T20:00:00Z")!
        let snap = try response.snapshot(fetchedAt: now, plan: "max")

        XCTAssertEqual(snap.source, .oauthAPI)
        XCTAssertEqual(snap.planDisplayName, "Max")
        XCTAssertEqual(snap.fiveHour?.usedPercent, 37)
        XCTAssertEqual(snap.fiveHour?.remainingPercent(now: now), 63)
        XCTAssertEqual(snap.weekly?.remainingPercent(now: now), 88)
        XCTAssertNotNil(snap.fiveHour?.resetsAt)
        XCTAssertEqual(snap.weeklyOpus?.remainingPercent(now: now), 100)
        XCTAssertNil(snap.weeklyOpus?.resetsAt)
        XCTAssertNil(snap.weeklySonnet)
        XCTAssertEqual(snap.extraUsage, ExtraUsage(isEnabled: true, utilization: 25))
        XCTAssertEqual(snap.bottleneck(now: now)?.kind, .fiveHour)
        XCTAssertEqual(snap.formattedMenuBarTitle(for: .both, now: now), "63% · 88%")
    }

    func testFallsBackToOAuthAppsWeeklyAndToleratesBadTypes() throws {
        let json = """
        {
          "five_hour": { "utilization": "not a number", "resets_at": 5 },
          "seven_day": null,
          "seven_day_oauth_apps": { "utilization": 50, "resets_at": "2026-12-19T15:00:00Z" },
          "extra_usage": { "is_enabled": false, "utilization": null }
        }
        """.data(using: .utf8)!
        let snap = try JSONDecoder().decode(OAuthUsageResponse.self, from: json).snapshot()
        XCTAssertNil(snap.fiveHour)
        XCTAssertEqual(snap.weekly?.usedPercent, 50)
        XCTAssertNil(snap.extraUsage)
    }

    func testEmptyResponseThrows() throws {
        let response = try JSONDecoder().decode(OAuthUsageResponse.self, from: Data("{}".utf8))
        XCTAssertThrowsError(try response.snapshot()) { error in
            XCTAssertEqual(error as? UsageParseError, .noUsageWindows)
        }
    }

    func testParsesCredentials() {
        let json = """
        {"claudeAiOauth":{"accessToken":"sk-ant-oat01-abc","refreshToken":"r","expiresAt":1765756800000,"scopes":["user:inference","user:profile"],"subscriptionType":"pro"}}
        """
        let creds = ClaudeCodeCredentials.parse(Data(json.utf8))
        XCTAssertEqual(creds?.accessToken, "sk-ant-oat01-abc")
        XCTAssertEqual(creds?.subscriptionType, "pro")
        XCTAssertEqual(creds?.expiresAt, Date(timeIntervalSince1970: 1_765_756_800))
        XCTAssertEqual(creds?.isExpired(now: Date(timeIntervalSince1970: 1_765_756_801)), true)
        XCTAssertEqual(creds?.isExpired(now: Date(timeIntervalSince1970: 1_765_756_000)), false)
        XCTAssertNil(ClaudeCodeCredentials.parse(Data("{\"claudeAiOauth\":{}}".utf8)))
        XCTAssertNil(ClaudeCodeCredentials.parse(Data("garbage".utf8)))
    }

    func testParsesStatusLinePayloadAndMerges() throws {
        let json = """
        {"cwd":"/tmp","model":{"display_name":"Opus"},
         "rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1765756800},
                        "seven_day":{"used_percentage":41.2,"resets_at":1766188800}}}
        """
        let captured = Date(timeIntervalSince1970: 1_765_740_000)
        let limits = try StatusLineRateLimits.parse(Data(json.utf8), capturedAt: captured)
        XCTAssertEqual(limits.fiveHour?.usedPercent, 23.5)
        XCTAssertEqual(limits.fiveHour?.resetsAt, Date(timeIntervalSince1970: 1_765_756_800))
        XCTAssertEqual(limits.weekly?.remainingPercent(now: captured), 59)

        let merged = UsageSnapshot.previewSample.merging(statusLine: limits)
        XCTAssertEqual(merged.source, .statusLine)
        XCTAssertEqual(merged.fetchedAt, captured)
        XCTAssertEqual(merged.fiveHour?.usedPercent, 23.5)
        XCTAssertEqual(merged.weeklyOpus, UsageSnapshot.previewSample.weeklyOpus)
        XCTAssertEqual(merged.plan, "max")
    }

    func testStatusLineWithoutRateLimitsThrows() {
        XCTAssertThrowsError(try StatusLineRateLimits.parse(Data("{\"cwd\":\"/\"}".utf8), capturedAt: Date()))
        XCTAssertThrowsError(try StatusLineRateLimits.parse(Data("{\"rate_limits\":{}}".utf8), capturedAt: Date()))
    }

    func testSnapshotRoundTripsThroughJSON() throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let data = try enc.encode(UsageSnapshot.previewSample)
        let back = try dec.decode(UsageSnapshot.self, from: data)
        XCTAssertEqual(back.fiveHour?.usedPercent, UsageSnapshot.previewSample.fiveHour?.usedPercent)
        XCTAssertEqual(back.source, .preview)
        // iCloud key-value store values must stay well under 1 MB; Geodesic's were ~500 bytes.
        XCTAssertLessThan(data.count, 2_000)
    }
}
