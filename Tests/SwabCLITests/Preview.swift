import XCTest
import SwabCore
@testable import SwabCLI

/// Not a test of anything: prints what the commands look like. Run with SWAB_PREVIEW=1.
final class Preview: XCTestCase {
    func testPreview() throws {
        guard ProcessInfo.processInfo.environment["SWAB_PREVIEW"] != nil else { throw XCTSkip("set SWAB_PREVIEW=1") }
        let host = FakeSystem()
        var settings = AutoQuitSettings()
        settings.idleQuit = true
        settings.idleExclusions = ["com.apple.Music"]
        try host.autoQuitStore.save(settings)
        try host.startAgent(apps: [
            TrackedApp(bundleID: "com.apple.Safari", name: "Safari", pid: 1, lastUsed: host.now, active: true),
            TrackedApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", pid: 2, lastUsed: host.now.addingTimeInterval(-1080), active: false),
            TrackedApp(bundleID: "com.apple.Music", name: "Music", pid: 3, lastUsed: host.now.addingTimeInterval(-9000), active: false),
        ])
        for command in ["help", "status", "top", "clean --dry-run", "clean logs xcode --dry-run", "clean --yes", "purge --dry-run", "purge", "autoquit", "autoquit after 4h", "autoquit exclude Slack", "autoquit last-window on", "autoquit reset Slack", "autoquit --json", "help clean", "help autoquit", "nope", "clean --force", "status --json", "clean logs --dry-run --json"] {
            let terminal = Terminal()
            let code = CLI.run(arguments: command.split(separator: " ").map(String.init), console: terminal.console, host: host)
            print("\n$ swab \(command)   [exit \(code.rawValue)]")
            print(terminal.out, terminator: "")
            if !terminal.messages.isEmpty { print("(stderr) " + terminal.messages, terminator: "") }
        }
    }
}
