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
        XCTAssertEqual(try command("autoquit"), .autoQuit(.status))
        XCTAssertEqual(try command("autoquit status"), .autoQuit(.status))
        XCTAssertEqual(try command("autoquit on"), .autoQuit(.setIdleQuit(true)))
        XCTAssertEqual(try command("autoquit off"), .autoQuit(.setIdleQuit(false)))
        XCTAssertEqual(try command("autoquit after 8h"), .autoQuit(.setAfter(minutes: 480)))
        XCTAssertEqual(try command("autoquit last-window on"), .autoQuit(.setLastWindowQuit(true)))
        XCTAssertEqual(try command("autoquit exclude Safari Slack"), .autoQuit(.setExcluded(true, apps: ["Safari", "Slack"], lastWindow: false)))
        XCTAssertEqual(try command("autoquit include Safari --last-window"), .autoQuit(.setExcluded(false, apps: ["Safari"], lastWindow: true)))
        XCTAssertEqual(try command("autoquit reset"), .autoQuit(.reset(apps: [])))
        XCTAssertEqual(try command("autoquit reset Safari"), .autoQuit(.reset(apps: ["Safari"])))
        assertUsage("autoquit after 3h", mentions: "15m, 30m, 1h")
        assertUsage("autoquit after", mentions: "15m, 30m, 1h")
        assertUsage("autoquit last-window", mentions: "on or off")
        assertUsage("autoquit exclude", mentions: "needs an app")
        assertUsage("autoquit on --last-window", mentions: "exclude or include")
        assertUsage("autoquit nap", mentions: "unknown autoquit command")
    }

    func testUnknownInputIsAnError() {
        assertUsage("sweep", mentions: "unknown command")
        assertUsage("status --verbose", mentions: "unknown option --verbose")
        assertUsage("status -x", mentions: "unknown option -x")
        assertUsage("status --dry-run", mentions: "not an option of status")
        assertUsage("status --json=yes", mentions: "does not take a value")
    }
}
