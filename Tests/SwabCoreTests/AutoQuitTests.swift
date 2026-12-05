import XCTest
@testable import SwabCore

final class AutoQuitTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func app(_ bundleID: String = "com.example.editor", idleFor seconds: TimeInterval, active: Bool = false) -> TrackedApp {
        TrackedApp(bundleID: bundleID, name: "Editor", pid: 100, lastUsed: now.addingTimeInterval(-seconds), active: active)
    }

    private func settings(on: Bool = true, minutes: Int = 60) -> AutoQuitSettings {
        var settings = AutoQuitSettings()
        settings.idleQuit = on
        settings.idleMinutes = minutes
        return settings
    }

    func testDefaults() {
        let settings = AutoQuitSettings()
        XCTAssertFalse(settings.idleQuit)
        XCTAssertFalse(settings.lastWindowQuit)
        XCTAssertEqual(settings.idleMinutes, 480)
        XCTAssertTrue(settings.excludesFromLastWindowQuit("com.spotify.client"))
        XCTAssertEqual(AutoQuit.steps.first, 15)
        XCTAssertEqual(AutoQuit.steps.last, 48 * 60)
    }

    func testNothingCountsDownWhileIdleQuitIsOff() {
        let idle = app(idleFor: 100_000)
        XCTAssertEqual(AutoQuit.standing(of: idle, settings: settings(on: false), now: now), .off)
        XCTAssertTrue(AutoQuit.due([idle], settings: settings(on: false), now: now).isEmpty)
    }

    func testCountdown() {
        XCTAssertEqual(
            AutoQuit.standing(of: app(idleFor: 600), settings: settings(), now: now),
            .counting(secondsLeft: 3000))
        XCTAssertEqual(
            AutoQuit.standing(of: app(idleFor: 3600), settings: settings(), now: now),
            .counting(secondsLeft: 0))
    }

    func testTheAppInFrontIsNeverDue() {
        let front = app(idleFor: 100_000, active: true)
        XCTAssertEqual(AutoQuit.standing(of: front, settings: settings(), now: now), .inUse)
        XCTAssertTrue(AutoQuit.due([front], settings: settings(), now: now).isEmpty)
    }

    func testOnlyAppsPastTheirTimeAreDue() {
        let fresh = app("com.example.fresh", idleFor: 60)
        let stale = app("com.example.stale", idleFor: 3601)
        XCTAssertEqual(AutoQuit.due([fresh, stale], settings: settings(), now: now).map(\.bundleID), ["com.example.stale"])
    }

    func testExcludedAppsAreNeverDue() {
        var settings = settings()
        settings.setExcluded(true, "com.example.Editor", lastWindow: false)
        let stale = app(idleFor: 100_000)
        XCTAssertEqual(AutoQuit.standing(of: stale, settings: settings, now: now), .excluded)
        XCTAssertTrue(AutoQuit.due([stale], settings: settings, now: now).isEmpty)

        settings.setExcluded(false, "com.example.editor", lastWindow: false)
        XCTAssertEqual(AutoQuit.due([stale], settings: settings, now: now).count, 1)
    }

    func testFinderAndSwabAreNeverDue() {
        for bundleID in ["com.apple.finder", SwabInfo.bundleID] {
            let stale = app(bundleID, idleFor: 100_000)
            XCTAssertEqual(AutoQuit.standing(of: stale, settings: settings(), now: now), .excluded)
        }
    }

    func testARestartedTimerCountsFromTheRestart() {
        var settings = settings()
        settings.timerResets["com.example.editor"] = now.addingTimeInterval(-300)
        XCTAssertEqual(
            AutoQuit.standing(of: app(idleFor: 100_000), settings: settings, now: now),
            .counting(secondsLeft: 3300))
    }

    func testExpiredRestartsAreDropped() {
        var settings = settings()
        settings.timerResets["old"] = now.addingTimeInterval(-49 * 3600)
        settings.timerResets["recent"] = now.addingTimeInterval(-3600)
        settings.dropExpiredResets(now: now)
        XCTAssertEqual(Array(settings.timerResets.keys), ["recent"])
    }

    func testKeepOpenCoversTheRulesThatAreOn() {
        var settings = settings()
        XCTAssertFalse(settings.keepsOpen("com.example.editor"))
        settings.setKeptOpen(true, "com.example.Editor")
        XCTAssertTrue(settings.keepsOpen("com.example.editor"))
        XCTAssertTrue(settings.excludesFromIdleQuit("com.example.editor"))
        XCTAssertTrue(settings.excludesFromLastWindowQuit("com.example.editor"))
        XCTAssertEqual(AutoQuit.outlook(of: app(idleFor: 100_000), settings: settings, now: now), .keptOpen)

        settings.setKeptOpen(false, "com.example.editor")
        XCTAssertFalse(settings.keepsOpen("com.example.editor"))
        XCTAssertEqual(settings.idleExclusions, [])
        XCTAssertEqual(settings.lastWindowExclusions, AutoQuit.mediaPlayers)
    }

    func testAnAppOnOneListIsKeptOpenOnlyWhileTheOtherRuleIsOff() {
        var settings = settings()
        // Music starts out on the last-window list only.
        XCTAssertFalse(settings.keepsOpen("com.apple.Music"))
        settings.idleQuit = false
        settings.lastWindowQuit = true
        XCTAssertTrue(settings.keepsOpen("com.apple.Music"))
        settings.idleQuit = true
        XCTAssertFalse(settings.keepsOpen("com.apple.Music"))
    }

    func testOutlook() {
        let idle = app(idleFor: 600)
        var settings = settings(on: false)
        XCTAssertEqual(AutoQuit.outlook(of: idle, settings: settings, now: now), .off)

        settings.idleQuit = true
        XCTAssertEqual(AutoQuit.outlook(of: idle, settings: settings, now: now), .counting(secondsLeft: 3000))
        XCTAssertEqual(AutoQuit.outlook(of: app(idleFor: 0, active: true), settings: settings, now: now), .inUse)
        XCTAssertEqual(AutoQuit.outlook(of: app("com.apple.finder", idleFor: 600), settings: settings, now: now), .keptOpen)

        settings.idleQuit = false
        settings.lastWindowQuit = true
        XCTAssertEqual(AutoQuit.outlook(of: idle, settings: settings, now: now), .lastWindowOnly)

        settings.idleQuit = true
        settings.setExcluded(true, idle.bundleID, lastWindow: false)
        XCTAssertEqual(AutoQuit.outlook(of: idle, settings: settings, now: now), .lastWindowOnly)
    }

    func testNextIsTheAppWithTheLeastTimeLeft() {
        let apps = [
            app("com.example.fresh", idleFor: 60), app("com.example.stale", idleFor: 3000),
            app("com.example.front", idleFor: 0, active: true),
        ]
        let next = AutoQuit.next(apps, settings: settings(), now: now)
        XCTAssertEqual(next?.app.bundleID, "com.example.stale")
        XCTAssertEqual(next?.secondsLeft, 600)

        var kept = settings()
        kept.setKeptOpen(true, "com.example.stale")
        XCTAssertEqual(AutoQuit.next(apps, settings: kept, now: now)?.app.bundleID, "com.example.fresh")
        XCTAssertNil(AutoQuit.next(apps, settings: settings(on: false), now: now))
        XCTAssertNil(AutoQuit.next([], settings: settings(), now: now))
    }

    func testStepsParse() {
        XCTAssertEqual(AutoQuit.parseStep("15m"), 15)
        XCTAssertEqual(AutoQuit.parseStep("8h"), 480)
        XCTAssertEqual(AutoQuit.parseStep("8 H"), 480)
        XCTAssertEqual(AutoQuit.parseStep("2d"), 2880)
        XCTAssertEqual(AutoQuit.parseStep("60m"), 60)
        XCTAssertNil(AutoQuit.parseStep("5m"))
        XCTAssertNil(AutoQuit.parseStep("3h"))
        XCTAssertNil(AutoQuit.parseStep("8"))
        XCTAssertNil(AutoQuit.parseStep("soon"))
        XCTAssertEqual(AutoQuit.stepList, "15m, 30m, 1h, 2h, 4h, 8h, 12h, 24h, 48h")
    }

    func testTimeLeft() {
        XCTAssertEqual(AutoQuit.formatTimeLeft(27_720), "7h 42m")
        XCTAssertEqual(AutoQuit.formatTimeLeft(59), "under 1m")
    }

    func testStoreRoundTrip() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("swab-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AutoQuitStore(directory: directory)

        XCTAssertEqual(store.loadSettings(), AutoQuitSettings())
        XCTAssertNil(store.loadState())

        let saved = try store.update(now: now) {
            $0.idleQuit = true
            $0.idleMinutes = 240
            $0.timerResets["com.example.editor"] = self.now
        }
        XCTAssertEqual(store.loadSettings(), saved)
        XCTAssertEqual(store.loadSettings().idleMinutes, 240)

        let state = AutoQuitState(updatedAt: now, agentPID: 42, accessibilityGranted: true, apps: [app(idleFor: 60)])
        try store.save(state)
        XCTAssertEqual(store.loadState(), state)
    }

    func testOlderSettingsFilesStillLoad() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("swab-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = AutoQuitStore(directory: directory)
        try Data(#"{"idleQuit": true, "idleMinutes": 7}"#.utf8).write(to: store.settingsURL)

        let settings = store.loadSettings()
        XCTAssertTrue(settings.idleQuit)
        XCTAssertEqual(settings.idleMinutes, 480, "a time that is not one of the steps falls back to the default")
        XCTAssertEqual(settings.lastWindowExclusions, AutoQuit.mediaPlayers)
    }
}
