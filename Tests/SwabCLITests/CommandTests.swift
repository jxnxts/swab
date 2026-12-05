import XCTest
import SwabCore
@testable import SwabCLI

final class CleanTests: XCTestCase {
    func testDryRunDeletesNothing() {
        let run = swab("clean --dry-run")
        XCTAssertEqual(run.code, .ok)
        XCTAssertTrue(run.host.cleaned.isEmpty)
        XCTAssertTrue(run.terminal.out.contains("Nothing was deleted. This was a dry run."))
        XCTAssertTrue(run.terminal.out.contains("24.3 GB"))
        XCTAssertTrue(run.terminal.out.contains("Off by default"))
    }

    func testAsksBeforeDeletingAndStopsOnNo() {
        for answer in ["n", "", "maybe"] {
            let terminal = Terminal()
            terminal.answers = [answer]
            let run = swab("clean", terminal: terminal)
            XCTAssertEqual(run.code, .cancelled, "answer \"\(answer)\"")
            XCTAssertTrue(run.host.cleaned.isEmpty)
            XCTAssertTrue(run.terminal.messages.contains("Delete 24.3 GB from 7 categories? This cannot be undone. [y/N]"))
            XCTAssertTrue(run.terminal.out.hasSuffix("Nothing was deleted.\n"))
        }
    }

    func testEndOfInputCountsAsNo() {
        let run = swab("clean")
        XCTAssertEqual(run.code, .cancelled)
        XCTAssertTrue(run.host.cleaned.isEmpty)
    }

    func testDeletesAfterYes() {
        let terminal = Terminal()
        terminal.answers = ["y"]
        let run = swab("clean", terminal: terminal)
        XCTAssertEqual(run.code, .ok)
        // Docker is not running and claude-temp is empty, so neither is touched.
        XCTAssertEqual(run.host.cleaned, ["app-caches", "dev-caches", "xcode", "logs", "old-versions"])
        XCTAssertTrue(run.terminal.out.contains("Deleted 24.3 GB. Free disk space went from 42.1 GB to 66.4 GB."))
    }

    func testYesSkipsTheQuestion() {
        let run = swab("clean logs --yes")
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.cleaned, ["logs"])
        XCTAssertFalse(run.terminal.err.contains("[y/N]"))
    }

    func testOffByDefaultCategoriesNeedAllOrAName() {
        XCTAssertFalse(swab("clean --yes").host.cleaned.contains("trash"))
        XCTAssertTrue(swab("clean --all --yes").host.cleaned.contains("trash"))
        XCTAssertEqual(swab("clean trash --yes").host.cleaned, ["trash"])
    }

    func testRefusesToDeleteWhereItCannotAsk() {
        for arguments in ["clean", "clean --json"] {
            let run = swab(arguments, terminal: arguments.contains("json") ? Terminal() : piped())
            XCTAssertEqual(run.code, .usage, arguments)
            XCTAssertTrue(run.host.cleaned.isEmpty)
            XCTAssertTrue(run.terminal.err.contains("--yes"))
            XCTAssertEqual(run.terminal.out, "")
        }
    }

    func testPipedRunsWorkWithYesOrDryRun() {
        XCTAssertEqual(swab("clean --dry-run", terminal: piped()).code, .ok)
        let run = swab("clean logs --yes", terminal: piped())
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.cleaned, ["logs"])
        XCTAssertEqual(run.terminal.err, "", "no progress lines outside a terminal")
        XCTAssertFalse(run.terminal.out.contains("\u{1B}"), "no color outside a terminal")
    }

    func testNothingToDelete() {
        let host = FakeSystem()
        host.sizes["logs"] = 0
        let run = swab("clean logs --yes", host: host)
        XCTAssertEqual(run.code, .ok)
        XCTAssertTrue(run.host.cleaned.isEmpty)
        XCTAssertTrue(run.terminal.out.contains("There is nothing to delete."))
    }

    func testTheSystemQueueIsCleanedWithoutASize() {
        let terminal = Terminal()
        terminal.answers = ["yes"]
        let run = swab("clean system-queue", terminal: terminal)
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.cleaned, ["system-queue"])
        XCTAssertTrue(run.terminal.messages.contains("Delete system-queue? This cannot be undone."))
        XCTAssertEqual(run.host.adminMethods, [.sudo], "in a terminal the password goes through sudo")
    }

    func testJSONReport() throws {
        let dry = swab("clean --dry-run --json", terminal: piped())
        let report = try JSONDecoder().decode(CleanReport.self, from: Data(dry.terminal.out.utf8))
        XCTAssertEqual(report.mode, "dry-run")
        XCTAssertEqual(report.categories.count, Catalog.targets.count)
        XCTAssertEqual(report.selectedBytes, 24_322_000_000)
        XCTAssertNil(report.freedBytes)
        XCTAssertEqual(report.categories.first { $0.id == "docker" }?.note, "not running")
        XCTAssertTrue(dry.terminal.out.contains("\"freedBytes\" : null"), "absent values are written as null")

        let done = swab("clean logs --yes --json", terminal: piped())
        let deleted = try JSONDecoder().decode(CleanReport.self, from: Data(done.terminal.out.utf8))
        XCTAssertEqual(deleted.mode, "deleted")
        XCTAssertEqual(deleted.freedBytes, 210_000_000)
        XCTAssertEqual(deleted.categories.first?.freedBytes, 210_000_000)
        XCTAssertEqual(deleted.diskFreeAfterBytes, 42_310_000_000)
    }
}

final class StatusTests: XCTestCase {
    func testPlainTextInAPipe() {
        let run = swab("status", terminal: piped())
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.terminal.out, """
            CPU      12%  user 8%, system 4%
            Memory   71%  11.4 GB of 16 GB, pressure normal
            Disk     83%  42.1 GB free of 245 GB
            Battery  64%  on battery, 3h 12m left

            """)
    }

    func testColorOnlyInATerminalAndNeverWithNoColor() {
        XCTAssertTrue(swab("status").terminal.out.contains("\u{1B}[1m"))
        XCTAssertFalse(swab("status --no-color").terminal.out.contains("\u{1B}"))
        let terminal = Terminal()
        terminal.environment = ["NO_COLOR": "1"]
        XCTAssertFalse(swab("status", terminal: terminal).terminal.out.contains("\u{1B}"))
    }

    func testDesktopsHaveNoBatteryRow() throws {
        let host = FakeSystem()
        host.batterySnapshot = nil
        XCTAssertFalse(swab("status", host: host, terminal: piped()).terminal.out.contains("Battery"))
        let json = swab("status --json", host: host, terminal: piped()).terminal.out
        XCTAssertTrue(json.contains("\"battery\" : null"))
        XCTAssertNil(try JSONDecoder().decode(StatusReport.self, from: Data(json.utf8)).battery)
    }

    func testTroubleGetsAHint() {
        let host = FakeSystem()
        host.pressure = .critical
        host.diskFree = 4_000_000_000
        let out = swab("status", host: host, terminal: piped()).terminal.out
        XCTAssertTrue(out.contains("pressure critical"))
        XCTAssertTrue(out.contains("Run 'swab top'"))
        XCTAssertTrue(out.contains("Run 'swab clean --dry-run'"))
    }

    func testTop() throws {
        let run = swab("top --sort cpu -n 2", terminal: piped())
        XCTAssertEqual(run.terminal.out, """
            NAME           MEMORY     CPU  PROCESSES
            Xcode          2.1 GB  141.0%          2
            Google Chrome  3.2 GB   12.4%         23

            """)
        let json = swab("top --json", terminal: piped()).terminal.out
        let report = try JSONDecoder().decode(TopReport.self, from: Data(json.utf8))
        XCTAssertEqual(report.sort, "memory")
        XCTAssertEqual(report.processes.first?.processCount, 23)
        XCTAssertNil(report.processes.last?.appPath)
    }

    func testVersionAndHelp() {
        XCTAssertEqual(swab("--version").terminal.out, "swab \(SwabInfo.version)\n")
        XCTAssertTrue(swab("").terminal.out.contains("Usage: swab <command> [options]"))
        for command in CommandName.allCases {
            let help = swab("help \(command.rawValue)").terminal.out
            XCTAssertTrue(help.hasPrefix("Usage: swab \(command.rawValue)"), command.rawValue)
        }
    }

    func testEveryCategoryIsInTheHelp() {
        let help = swab("help clean").terminal.out
        for target in Catalog.targets { XCTAssertTrue(help.contains(target.id), target.id) }
    }

    func testUsageErrorsGoToStderrWithStatusTwo() {
        let run = swab("clean --force")
        XCTAssertEqual(run.code, .usage)
        XCTAssertEqual(run.terminal.out, "")
        XCTAssertEqual(run.terminal.err, "swab: unknown option --force\nRun 'swab help clean' to see how it works.\n")
    }
}

final class PurgeTests: XCTestCase {
    func testDryRunChangesNothing() {
        let run = swab("purge --dry-run")
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.purges, 0)
        XCTAssertTrue(run.terminal.out.contains("3.1 GB"))
    }

    func testPurge() throws {
        let run = swab("purge")
        XCTAssertEqual(run.code, .ok)
        XCTAssertEqual(run.host.purges, 1)
        XCTAssertTrue(run.terminal.out.hasPrefix("Flushed 2.9 GB of file cache from memory.\n"))

        let json = swab("purge --json", terminal: piped())
        let report = try JSONDecoder().decode(PurgeReport.self, from: Data(json.terminal.out.utf8))
        XCTAssertEqual(report.mode, "purged")
        XCTAssertEqual(report.freedBytes, 2_900_000_000)
        XCTAssertEqual(json.host.adminMethods, [.dialog], "without a terminal the password goes through the macOS dialog")
    }

    func testRootNeedsNoPassword() {
        let host = FakeSystem()
        host.isRoot = true
        XCTAssertEqual(swab("purge", host: host).host.adminMethods, [.direct])
    }

    func testCancelledAndFailed() {
        let cancelled = FakeSystem()
        cancelled.purgeOutcome = .cancelled
        XCTAssertEqual(swab("purge", host: cancelled).code, .cancelled)

        let failed = FakeSystem()
        failed.purgeOutcome = .failed
        let run = swab("purge", host: failed)
        XCTAssertEqual(run.code, .failure)
        XCTAssertEqual(run.terminal.out, "")
    }
}
