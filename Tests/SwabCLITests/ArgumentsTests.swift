import XCTest
import SwabCore
@testable import SwabCLI

final class ArgumentsTests: XCTestCase {
    private func command(_ line: String) throws -> Command {
        try parse(line.split(separator: " ").map(String.init)).command
    }

    private func assertUsage(_ line: String, mentions text: String, file: StaticString = #filePath, line number: UInt = #line) {
        XCTAssertThrowsError(try parse(line.split(separator: " ").map(String.init)), file: file, line: number) { error in
            let message = (error as? UsageError)?.message ?? ""
            XCTAssertTrue(message.contains(text), "\"\(message)\" does not mention \"\(text)\"", file: file, line: number)
        }
    }

    func testNoArgumentsShowsHelp() throws {
        XCTAssertEqual(try command(""), .help(nil))
        XCTAssertEqual(try command("--help"), .help(nil))
        XCTAssertEqual(try command("help clean"), .help(.clean))
        XCTAssertEqual(try command("clean -h"), .help(.clean))
        XCTAssertEqual(try command("top --help --sort cpu"), .help(.top))
    }

    func testVersion() throws {
        XCTAssertEqual(try command("--version"), .version)
        XCTAssertEqual(try command("-V"), .version)
    }

    func testGlobalOptionsWorkBeforeAndAfterTheCommand() throws {
        XCTAssertEqual(try parse(["--json", "status"]), Invocation(command: .status, json: true))
        XCTAssertEqual(try parse(["status", "--json", "--no-color"]), Invocation(command: .status, json: true, noColor: true))
    }

    func testTop() throws {
        XCTAssertEqual(try command("top"), .top(sort: .memory, limit: 10))
        XCTAssertEqual(try command("top --sort cpu -n 5"), .top(sort: .cpu, limit: 5))
        XCTAssertEqual(try command("top --sort=cpu --limit=3"), .top(sort: .cpu, limit: 3))
        assertUsage("top --sort disk", mentions: "memory or cpu")
        assertUsage("top -n 0", mentions: "1 to 100")
        assertUsage("top -n", mentions: "needs a value")
        assertUsage("top extra", mentions: "takes no arguments")
    }

    func testClean() throws {
        XCTAssertEqual(try command("clean"), .clean(CleanRequest()))
        XCTAssertEqual(try command("clean --dry-run"), .clean(CleanRequest(dryRun: true)))
        XCTAssertEqual(try command("clean -a -y"), .clean(CleanRequest(all: true, yes: true)))
        XCTAssertEqual(
            try command("clean xcode logs --yes"),
            .clean(CleanRequest(categories: ["xcode", "logs"], yes: true)),
            "categories come back in catalog order")
        assertUsage("clean cookies", mentions: "unknown category")
        assertUsage("clean --dry-run --yes", mentions: "cannot be used together")
    }

    func testPurge() throws {
        XCTAssertEqual(try command("purge"), .purge(dryRun: false))
        XCTAssertEqual(try command("purge --dry-run"), .purge(dryRun: true))
    }

    func testAutoQuit() throws {
        XCTAssertEqual(try command("unused"), .autoQuit(.status))
        XCTAssertEqual(try command("unused status"), .autoQuit(.status))
        XCTAssertEqual(try command("unused on"), .autoQuit(.setIdleQuit(true)))
        XCTAssertEqual(try command("unused off"), .autoQuit(.setIdleQuit(false)))
        XCTAssertEqual(try command("unused after 8h"), .autoQuit(.setAfter(minutes: 480)))
        XCTAssertEqual(try command("unused last-window on"), .autoQuit(.setLastWindowQuit(true)))
        XCTAssertEqual(try command("unused exclude Safari Slack"), .autoQuit(.setExcluded(true, apps: ["Safari", "Slack"], lastWindow: false)))
        XCTAssertEqual(try command("unused include Safari --last-window"), .autoQuit(.setExcluded(false, apps: ["Safari"], lastWindow: true)))
        XCTAssertEqual(try command("unused reset"), .autoQuit(.reset(apps: [])))
        XCTAssertEqual(try command("unused reset Safari"), .autoQuit(.reset(apps: ["Safari"])))
        assertUsage("unused after 3h", mentions: "15m, 30m, 1h")
        assertUsage("unused after", mentions: "15m, 30m, 1h")
        assertUsage("unused last-window", mentions: "on or off")
        assertUsage("unused exclude", mentions: "needs an app")
        assertUsage("unused on --last-window", mentions: "exclude or include")
        assertUsage("unused nap", mentions: "unused has no command")
    }

    func testTheOldNameStillWorks() throws {
        XCTAssertEqual(try command("autoquit"), .autoQuit(.status))
        XCTAssertEqual(try command("autoquit after 8h"), .autoQuit(.setAfter(minutes: 480)))
        XCTAssertEqual(try command("autoquit exclude Safari --last-window"), .autoQuit(.setExcluded(true, apps: ["Safari"], lastWindow: true)))
        XCTAssertEqual(try command("help autoquit"), .help(.unused))
        XCTAssertEqual(try command("autoquit --help"), .help(.unused))
        assertUsage("autoquit after 3h", mentions: "unused after takes one of")
    }

    func testUnknownInputIsAnError() {
        assertUsage("sweep", mentions: "unknown command")
        assertUsage("status --verbose", mentions: "unknown option --verbose")
        assertUsage("status -x", mentions: "unknown option -x")
        assertUsage("status --dry-run", mentions: "not an option of status")
        assertUsage("status --json=yes", mentions: "does not take a value")
    }
}
