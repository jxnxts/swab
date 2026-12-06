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
        let run = swab("unused", terminal: piped())
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.terminal.out, """
            Quit when unused           off
            Quit on last window        off
            Stay open without windows  Music, Podcasts, Spotify, VLC

            """)
    }

    func testTurningItOnWithoutTheAppSaysSo() {
        let run = swab("unused on")
        XCTAssertEqual(run.code, .ok)
        XCTAssertTrue(run.host.autoQuitStore.loadSettings().idleQuit)
        XCTAssertEqual(run.terminal.out, """
            Quitting unused apps is on. An app left unused for 8h will be asked to quit.
            Swab.app is not running, so no app will be quit. Open it to start the timers.

            """)
    }

    func testStatusListsTheTimers() throws {
        let host = try runningHost()
        swab("unused on", host: host)
        let out = swab("unused", host: host, terminal: piped()).terminal.out
        XCTAssertTrue(out.contains("Quit when unused           on, after 8h"))
        XCTAssertTrue(out.hasSuffix("""
            APP     QUITS IN
            Safari  in use
            Slack   7h 42m

            """))
    }

    func testAfterSetsTheTime() throws {
        let host = try runningHost()
        let run = swab("unused after 30m", host: host)
        XCTAssertEqual(host.autoQuitStore.loadSettings().idleMinutes, 30)
        XCTAssertTrue(run.terminal.out.contains("Quitting unused apps is off. Turn it on with 'swab unused on'."))
    }

    func testExcludeAndInclude() throws {
        let host = try runningHost()
        swab("unused on", host: host)
        XCTAssertEqual(swab("unused exclude slack", host: host).terminal.out, "Slack will stay open when unused.\n")
        XCTAssertEqual(host.autoQuitStore.loadSettings().idleExclusions, ["com.tinyspeck.slackmacgap"])
        XCTAssertTrue(swab("unused", host: host, terminal: piped()).terminal.out.contains("Slack   never"))

        swab("unused include com.tinyspeck.slackmacgap", host: host)
        XCTAssertEqual(host.autoQuitStore.loadSettings().idleExclusions, [])
    }

    func testLastWindowList() throws {
        let host = try runningHost()
        swab("unused exclude Safari --last-window", host: host)
        XCTAssertTrue(host.autoQuitStore.loadSettings().excludesFromLastWindowQuit("com.apple.Safari"))
        XCTAssertFalse(host.autoQuitStore.loadSettings().excludesFromIdleQuit("com.apple.Safari"))

        swab("unused include Music --last-window", host: host)
        XCTAssertFalse(host.autoQuitStore.loadSettings().excludesFromLastWindowQuit("com.apple.Music"))
    }

    func testIncludeSaysWhatChanged() throws {
        let host = try runningHost()
        swab("unused exclude Slack Safari", host: host)
        XCTAssertEqual(swab("unused include Slack Safari", host: host).terminal.out, "Slack, Safari no longer stay open when unused.\n")
        XCTAssertEqual(swab("unused include Music --last-window", host: host).terminal.out, "Music no longer stays open without windows.\n")
    }

    func testTheOldNameRunsTheSameCommand() {
        let old = swab("autoquit", terminal: piped())
        XCTAssertEqual(old.code, .ok)
        XCTAssertEqual(old.terminal.out, swab("unused", terminal: piped()).terminal.out)
    }

    func testUnknownAppsFail() {
        let run = swab("unused exclude Photoshop")
        XCTAssertEqual(run.code, .failure)
        XCTAssertTrue(run.terminal.err.contains("no app named \"Photoshop\""))
        XCTAssertEqual(run.host.autoQuitStore.loadSettings().idleExclusions, [])
    }

    func testABundleIDOfAnAppThatIsNotInstalledIsAccepted() {
        let run = swab("unused exclude com.example.notinstalled")
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.autoQuitStore.loadSettings().idleExclusions, ["com.example.notinstalled"])
    }

    func testFinderNeedsNoExclusion() {
        let run = swab("unused exclude Finder")
        XCTAssertEqual(run.code, .failure)
        XCTAssertTrue(run.terminal.err.contains("Finder is never quit"))
    }

    func testResetRestartsTheTimer() throws {
        let host = try runningHost()
        swab("unused on", host: host)
        XCTAssertEqual(swab("unused reset Slack", host: host).terminal.out, "Restarted the timer of Slack.\n")
        XCTAssertTrue(swab("unused", host: host, terminal: piped()).terminal.out.contains("Slack   8h"))

        XCTAssertEqual(swab("unused reset", host: host).terminal.out, "Restarted the timer of every app.\n")
        XCTAssertEqual(host.autoQuitStore.loadSettings().timerResets.count, 2)
    }

    func testResetNeedsTheAppRunning() throws {
        let stopped = swab("unused reset")
        XCTAssertEqual(stopped.code, .failure)
        XCTAssertTrue(stopped.terminal.err.contains("Swab.app is not running"))

        let run = swab("unused reset Music", host: try runningHost())
        XCTAssertEqual(run.code, .failure)
        XCTAssertTrue(run.terminal.err.contains("Music is not running"))
    }

    func testLastWindowWithoutAccessibilityExplainsWhatToDo() throws {
        let host = FakeSystem()
        try host.startAgent(apps: [], accessibility: false)
        let out = swab("unused last-window on", host: host).terminal.out
        XCTAssertTrue(out.contains("needs Accessibility access"))
        XCTAssertTrue(host.autoQuitStore.loadSettings().lastWindowQuit)
    }

    func testJSON() throws {
        let host = try runningHost()
        // A change with --json prints the same report as status.
        let json = swab("unused on --json", host: host, terminal: piped()).terminal.out
        let report = try JSONDecoder().decode(AutoQuitReport.self, from: Data(json.utf8))
        XCTAssertTrue(report.agentRunning)
        XCTAssertTrue(report.idleQuit)
        XCTAssertEqual(report.idleMinutes, 480)
        XCTAssertEqual(report.accessibilityGranted, true)
        XCTAssertEqual(report.apps.map(\.state), ["in-use", "counting"])
        XCTAssertEqual(report.apps.last?.secondsLeft, 8 * 3600 - 1080)
        XCTAssertNil(report.apps.first?.secondsLeft)

        let stopped = swab("unused --json", terminal: piped()).terminal.out
        let idle = try JSONDecoder().decode(AutoQuitReport.self, from: Data(stopped.utf8))
        XCTAssertFalse(idle.agentRunning)
        XCTAssertNil(idle.accessibilityGranted)
        XCTAssertTrue(idle.apps.isEmpty)
    }

    func testAStateFileLeftByADeadAppIsIgnored() throws {
        let host = try runningHost()
        host.runningPIDs = []
        let json = swab("unused --json", host: host, terminal: piped()).terminal.out
        XCTAssertFalse(try JSONDecoder().decode(AutoQuitReport.self, from: Data(json.utf8)).agentRunning)
    }
}
