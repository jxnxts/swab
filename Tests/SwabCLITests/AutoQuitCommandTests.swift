import XCTest
import SwabCore
@testable import SwabCLI

final class AutoQuitCommandTests: XCTestCase {
    private func runningHost() throws -> FakeSystem {
        let host = FakeSystem()
        try host.startAgent(apps: [
            TrackedApp(bundleID: "com.apple.Safari", name: "Safari", pid: 1, lastUsed: host.now, active: true),
            TrackedApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", pid: 2, lastUsed: host.now.addingTimeInterval(-1080), active: false),
        ])
        return host
    }

    func testEverythingIsOffAtFirst() {
        let run = swab("autoquit", terminal: piped())
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.terminal.out, """
            Idle quit                  off
            Last-window quit           off
            Stay open without windows  Music, Podcasts, Spotify, VLC

            """)
    }

    func testTurningItOnWithoutTheAppSaysSo() {
        let run = swab("autoquit on")
        XCTAssertEqual(run.code, .ok)
        XCTAssertTrue(run.host.autoQuitStore.loadSettings().idleQuit)
        XCTAssertEqual(run.terminal.out, """
            Idle quit is on. An app left unused for 8h will be asked to quit.
            Swab.app is not running, so no app will be quit. Open it to start the timers.

            """)
    }

    func testStatusListsTheTimers() throws {
        let host = try runningHost()
        swab("autoquit on", host: host)
        let out = swab("autoquit", host: host, terminal: piped()).terminal.out
        XCTAssertTrue(out.contains("Idle quit                  on, after 8h"))
        XCTAssertTrue(out.hasSuffix("""
            APP     QUITS IN
            Safari  in use
            Slack   7h 42m

            """))
    }

    func testAfterSetsTheTime() throws {
        let host = try runningHost()
        let run = swab("autoquit after 30m", host: host)
        XCTAssertEqual(host.autoQuitStore.loadSettings().idleMinutes, 30)
        XCTAssertTrue(run.terminal.out.contains("Idle quit is off. Turn it on with 'swab autoquit on'."))
    }

    func testExcludeAndInclude() throws {
        let host = try runningHost()
        swab("autoquit on", host: host)
        XCTAssertEqual(swab("autoquit exclude slack", host: host).terminal.out, "Slack will not be quit for being idle.\n")
        XCTAssertEqual(host.autoQuitStore.loadSettings().idleExclusions, ["com.tinyspeck.slackmacgap"])
        XCTAssertTrue(swab("autoquit", host: host, terminal: piped()).terminal.out.contains("Slack   never"))

        swab("autoquit include com.tinyspeck.slackmacgap", host: host)
        XCTAssertEqual(host.autoQuitStore.loadSettings().idleExclusions, [])
    }

    func testLastWindowList() throws {
        let host = try runningHost()
        swab("autoquit exclude Safari --last-window", host: host)
        XCTAssertTrue(host.autoQuitStore.loadSettings().excludesFromLastWindowQuit("com.apple.Safari"))
        XCTAssertFalse(host.autoQuitStore.loadSettings().excludesFromIdleQuit("com.apple.Safari"))

        swab("autoquit include Music --last-window", host: host)
        XCTAssertFalse(host.autoQuitStore.loadSettings().excludesFromLastWindowQuit("com.apple.Music"))
    }

    func testUnknownAppsFail() {
        let run = swab("autoquit exclude Photoshop")
        XCTAssertEqual(run.code, .failure)
        XCTAssertTrue(run.terminal.err.contains("no app named \"Photoshop\""))
        XCTAssertEqual(run.host.autoQuitStore.loadSettings().idleExclusions, [])
    }

    func testABundleIDOfAnAppThatIsNotInstalledIsAccepted() {
        let run = swab("autoquit exclude com.example.notinstalled")
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.autoQuitStore.loadSettings().idleExclusions, ["com.example.notinstalled"])
    }

    func testFinderNeedsNoExclusion() {
        let run = swab("autoquit exclude Finder")
        XCTAssertEqual(run.code, .failure)
        XCTAssertTrue(run.terminal.err.contains("Finder is never quit"))
    }

    func testResetRestartsTheTimer() throws {
        let host = try runningHost()
        swab("autoquit on", host: host)
        XCTAssertEqual(swab("autoquit reset Slack", host: host).terminal.out, "Restarted the timer of Slack.\n")
        XCTAssertTrue(swab("autoquit", host: host, terminal: piped()).terminal.out.contains("Slack   8h"))

        XCTAssertEqual(swab("autoquit reset", host: host).terminal.out, "Restarted the timer of every app.\n")
        XCTAssertEqual(host.autoQuitStore.loadSettings().timerResets.count, 2)
    }

    func testResetNeedsTheAppRunning() throws {
        let stopped = swab("autoquit reset")
        XCTAssertEqual(stopped.code, .failure)
        XCTAssertTrue(stopped.terminal.err.contains("Swab.app is not running"))

        let run = swab("autoquit reset Music", host: try runningHost())
        XCTAssertEqual(run.code, .failure)
        XCTAssertTrue(run.terminal.err.contains("Music is not running"))
    }

    func testLastWindowWithoutAccessibilityExplainsWhatToDo() throws {
        let host = FakeSystem()
        try host.startAgent(apps: [], accessibility: false)
        let out = swab("autoquit last-window on", host: host).terminal.out
        XCTAssertTrue(out.contains("needs Accessibility access"))
        XCTAssertTrue(host.autoQuitStore.loadSettings().lastWindowQuit)
    }

    func testJSON() throws {
        let host = try runningHost()
        // A change with --json prints the same report as status.
        let json = swab("autoquit on --json", host: host, terminal: piped()).terminal.out
        let report = try JSONDecoder().decode(AutoQuitReport.self, from: Data(json.utf8))
        XCTAssertTrue(report.agentRunning)
        XCTAssertTrue(report.idleQuit)
        XCTAssertEqual(report.idleMinutes, 480)
        XCTAssertEqual(report.accessibilityGranted, true)
        XCTAssertEqual(report.apps.map(\.state), ["in-use", "counting"])
        XCTAssertEqual(report.apps.last?.secondsLeft, 8 * 3600 - 1080)
        XCTAssertNil(report.apps.first?.secondsLeft)

        let stopped = swab("autoquit --json", terminal: piped()).terminal.out
        let idle = try JSONDecoder().decode(AutoQuitReport.self, from: Data(stopped.utf8))
        XCTAssertFalse(idle.agentRunning)
        XCTAssertNil(idle.accessibilityGranted)
        XCTAssertTrue(idle.apps.isEmpty)
    }

    func testAStateFileLeftByADeadAppIsIgnored() throws {
        let host = try runningHost()
        host.runningPIDs = []
        let json = swab("autoquit --json", host: host, terminal: piped()).terminal.out
        XCTAssertFalse(try JSONDecoder().decode(AutoQuitReport.self, from: Data(json.utf8)).agentRunning)
    }
}
