import Foundation
import SwabCore
@testable import SwabCLI

/// A Mac that exists only in memory. It records what was deleted instead of deleting.
final class FakeSystem: System {
    var isRoot = false
    var now = Date(timeIntervalSince1970: 1_800_000_000)

    var sizes: [String: Int64] = [
        "app-caches": 8_200_000_000, "dev-caches": 12_400_000_000, "xcode": 3_100_000_000,
        "logs": 210_000_000, "old-versions": 412_000_000, "claude-temp": 0,
        "tool-downloads": 5_600_000_000, "trash": 1_300_000_000,
    ]
    var diskFree: Int64 = 42_100_000_000
    var cached: UInt64 = 3_100_000_000
    var pressure = MemoryPressure.normal
    var batterySnapshot: BatterySnapshot? = BatterySnapshot(percent: 64, charging: false, pluggedIn: false, minutesLeft: 192)
    var purgeOutcome = Admin.Outcome.done

    private(set) var cleaned: [String] = []
    private(set) var adminMethods: [Admin.Method] = []
    private(set) var purges = 0

    var storeDirectory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("swab-cli-\(UUID().uuidString)")
    var runningPIDs: Set<Int32> = []
    var installed: [AppIdentity] = [
        AppIdentity(bundleID: "com.apple.Safari", name: "Safari"),
        AppIdentity(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"),
        AppIdentity(bundleID: "com.apple.finder", name: "Finder"),
        AppIdentity(bundleID: "com.apple.Music", name: "Music"),
    ]

    deinit { try? FileManager.default.removeItem(at: storeDirectory) }

    func cpu() -> CPUSnapshot { CPUSnapshot(user: 0.08, system: 0.04, cores: 8) }

    func memory() -> MemorySnapshot {
        var memory = MemorySnapshot()
        memory.total = 16_000_000_000
        memory.app = 7_400_000_000
        memory.wired = 2_500_000_000
        memory.compressed = 1_500_000_000
        memory.cached = cached
        memory.pressure = pressure
        return memory
    }

    func disk() -> DiskSnapshot { DiskSnapshot(free: diskFree, total: 245_000_000_000) }
    func battery() -> BatterySnapshot? { batterySnapshot }

    func topProcesses(sort: ProcessSort, limit: Int) -> [ProcessGroup] {
        let all = [
            ProcessGroup(id: "chrome", name: "Google Chrome", appPath: "/Applications/Google Chrome.app", pids: Array(1...23), bytes: 3_200_000_000, cpu: 12.4),
            ProcessGroup(id: "xcode", name: "Xcode", appPath: "/Applications/Xcode.app", pids: [30, 31], bytes: 2_100_000_000, cpu: 141.0),
            ProcessGroup(id: "node", name: "node", appPath: nil, pids: [40], bytes: 480_000_000, cpu: 0.3),
        ]
        let sorted = all.sorted { sort == .cpu ? $0.cpu > $1.cpu : $0.bytes > $1.bytes }
        return Array(sorted.prefix(limit))
    }

    func measure(_ target: CleanTarget) -> Int64? { sizes[target.id] }

    func clean(_ target: CleanTarget, admin: Admin.Method) -> Int64 {
        cleaned.append(target.id)
        adminMethods.append(admin)
        let freed = sizes[target.id] ?? 2_000_000_000
        sizes[target.id] = sizes[target.id] == nil ? nil : 0
        diskFree += freed
        return freed
    }

    func purge(admin: Admin.Method) -> Admin.Outcome {
        purges += 1
        adminMethods.append(admin)
        if purgeOutcome == .done { cached = 200_000_000 }
        return purgeOutcome
    }

    func settle() {}

    var autoQuitStore: AutoQuitStore { AutoQuitStore(directory: storeDirectory) }
    func isRunning(pid: Int32) -> Bool { runningPIDs.contains(pid) }

    func findApp(_ query: String) -> AppIdentity? {
        installed.first {
            $0.name.caseInsensitiveCompare(query) == .orderedSame || $0.bundleID.caseInsensitiveCompare(query) == .orderedSame
        }
    }

    func appName(for bundleID: String) -> String? {
        installed.first { $0.bundleID == bundleID }?.name
    }

    /// Makes Swab.app look like it is running and tracking these apps.
    func startAgent(apps: [TrackedApp], accessibility: Bool = true) throws {
        runningPIDs.insert(777)
        try autoQuitStore.save(AutoQuitState(updatedAt: now, agentPID: 777, accessibilityGranted: accessibility, apps: apps))
    }
}

/// Captures what a run printed and feeds it the answers it reads.
final class Terminal {
    var out = ""
    var err = ""
    var answers: [String] = []
    var isTTY = true
    var environment: [String: String] = [:]

    var console: Console {
        Console(
            write: { self.out += $0 },
            writeError: { self.err += $0 },
            readLine: { self.answers.isEmpty ? nil : self.answers.removeFirst() },
            stdinIsTTY: isTTY, stdoutIsTTY: isTTY, stderrIsTTY: isTTY,
            environment: environment)
    }

    /// stderr without the progress lines a terminal would have overwritten.
    var messages: String {
        err.components(separatedBy: "\r\u{1B}[2K").filter { !$0.hasSuffix("…") }.joined()
    }
}

@discardableResult
func swab(_ arguments: String, host: FakeSystem = FakeSystem(), terminal: Terminal = Terminal()) -> (code: ExitCode, terminal: Terminal, host: FakeSystem) {
    let code = CLI.run(arguments: arguments.split(separator: " ").map(String.init), console: terminal.console, host: host)
    return (code, terminal, host)
}

func piped() -> Terminal {
    let terminal = Terminal()
    terminal.isTTY = false
    return terminal
}
