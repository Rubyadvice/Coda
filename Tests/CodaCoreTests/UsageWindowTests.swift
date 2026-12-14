import Foundation
import XCTest
@testable import CodaCore

final class UsageWindowTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testRemainingIsInverseOfUsedAndClamped() {
        XCTAssertEqual(UsageWindow(kind: .fiveHour, usedPercent: 0, resetsAt: nil).remainingPercent(now: now), 100)
        XCTAssertEqual(UsageWindow(kind: .fiveHour, usedPercent: 72.4, resetsAt: nil).remainingPercent(now: now), 28)
        XCTAssertEqual(UsageWindow(kind: .fiveHour, usedPercent: 130, resetsAt: nil).remainingPercent(now: now), 0)
        XCTAssertEqual(UsageWindow(kind: .fiveHour, usedPercent: -5, resetsAt: nil).remainingPercent(now: now), 100)
    }

    func testWindowCountsAsFullAfterReset() {
        let w = UsageWindow(kind: .fiveHour, usedPercent: 95, resetsAt: now.addingTimeInterval(-1))
        XCTAssertTrue(w.hasReset(now: now))
        XCTAssertEqual(w.remainingPercent(now: now), 100)
        XCTAssertNil(w.expectedRemainingFraction(now: now))
    }

    func testHealthTiers() {
        XCTAssertEqual(UsageWindow(kind: .weekly, usedPercent: 50, resetsAt: nil).healthTier(now: now), .healthy)
        XCTAssertEqual(UsageWindow(kind: .weekly, usedPercent: 51, resetsAt: nil).healthTier(now: now), .warning)
        XCTAssertEqual(UsageWindow(kind: .weekly, usedPercent: 80, resetsAt: nil).healthTier(now: now), .warning)
        XCTAssertEqual(UsageWindow(kind: .weekly, usedPercent: 81, resetsAt: nil).healthTier(now: now), .critical)
    }

    func testPace() {
        // Halfway through a 5h window with 30% used → 70% left vs 50% expected → +20 ahead.
        let w = UsageWindow(kind: .fiveHour, usedPercent: 30, resetsAt: now.addingTimeInterval(2.5 * 3_600))
        XCTAssertEqual(w.expectedRemainingFraction(now: now) ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(w.paceDelta(now: now), 20)

        let behind = UsageWindow(kind: .weekly, usedPercent: 90, resetsAt: now.addingTimeInterval(3.5 * 86_400))
        XCTAssertEqual(behind.paceDelta(now: now), -40)
    }

    func testBottleneckAndMenuTitles() {
        let snap = UsageSnapshot(
            fetchedAt: now,
            source: .oauthAPI,
            fiveHour: UsageWindow(kind: .fiveHour, usedPercent: 10, resetsAt: nil),
            weekly: UsageWindow(kind: .weekly, usedPercent: 60, resetsAt: nil)
        )
        XCTAssertEqual(snap.bottleneck(now: now)?.kind, .weekly)
        XCTAssertEqual(snap.formattedMenuBarTitle(for: .bottleneck, now: now), "40%")
        XCTAssertEqual(snap.formattedMenuBarTitle(for: .fiveHourOnly, now: now), "90%")
        XCTAssertEqual(snap.formattedMenuBarTitle(for: .weeklyOnly, now: now), "40%")
        XCTAssertEqual(snap.formattedMenuBarTitle(for: .ringsOnly, now: now), "")
    }

    func testDateParsing() {
        let micro = UsageDateParser.parseISO8601("2026-12-14T23:59:59.943648+00:00")
        let plain = UsageDateParser.parseISO8601("2026-12-14T23:59:59Z")
        XCTAssertNotNil(micro)
        XCTAssertNotNil(plain)
        XCTAssertEqual(micro!.timeIntervalSince(plain!), 0.943, accuracy: 0.001)
        XCTAssertNil(UsageDateParser.parseISO8601(""))
        XCTAssertNil(UsageDateParser.parseISO8601("yesterday"))
        XCTAssertEqual(UsageDateParser.truncateFractionalSeconds("a.123456Z"), "a.123Z")
        XCTAssertEqual(UsageDateParser.truncateFractionalSeconds("a.12Z"), "a.12Z")
    }

    func testCountdownText() {
        XCTAssertEqual(UsageDateParser.relativeCountdown(to: now.addingTimeInterval(2 * 86_400 + 3 * 3_600 + 60), now: now), "Resets in 2d 3h")
        XCTAssertEqual(UsageDateParser.relativeCountdown(to: now.addingTimeInterval(3 * 3_600 + 25 * 60), now: now), "Resets in 3h 25m")
        XCTAssertEqual(UsageDateParser.relativeCountdown(to: now.addingTimeInterval(30), now: now), "Resets in <1m")
        XCTAssertEqual(UsageDateParser.relativeCountdown(to: now.addingTimeInterval(-5), now: now), "Reset")
        XCTAssertEqual(UsageDateParser.shortAge(since: now.addingTimeInterval(-125), now: now), "2m")
    }
}
