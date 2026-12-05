import Foundation
import SwabCore

/// Everything the commands ask of the Mac. Tests swap in a fake, so no test
/// measures a real disk or deletes a real file.
public protocol System {
    /// True when running as root, which needs no password to purge or to empty the system queue.
    var isRoot: Bool { get }
    var now: Date { get }

    func cpu() -> CPUSnapshot
    func memory() -> MemorySnapshot
    func disk() -> DiskSnapshot
    func battery() -> BatterySnapshot?
    func topProcesses(sort: ProcessSort, limit: Int) -> [ProcessGroup]

    /// The size of what `clean` would delete, or nil when it cannot be read.
    func measure(_ target: CleanTarget) -> Int64?
    /// Deletes and returns the bytes removed.
    func clean(_ target: CleanTarget, admin: Admin.Method) -> Int64
    func purge(admin: Admin.Method) -> Admin.Outcome
    /// Gives macOS a moment to update its memory counters after a purge.
    func settle()

    var autoQuitStore: AutoQuitStore { get }
    func isRunning(pid: Int32) -> Bool
    /// The app a name or bundle id refers to, or nil when there is none.
    func findApp(_ query: String) -> AppIdentity?
    func appName(for bundleID: String) -> String?
}

#if canImport(AppKit)
import AppKit

public struct LiveSystem: System {
    public init() {}

    public var isRoot: Bool { geteuid() == 0 }
    public var now: Date { Date() }

    /// CPU use is a rate, so it takes two readings a moment apart.
    public func cpu() -> CPUSnapshot {
        let sampler = CPUSampler()
        _ = sampler.sample()
        Thread.sleep(forTimeInterval: 0.4)
        return sampler.sample()
    }

    public func memory() -> MemorySnapshot { SystemStats.memory() }
    public func disk() -> DiskSnapshot { SystemStats.disk() }
    public func battery() -> BatterySnapshot? { Battery.read() }

    public func topProcesses(sort: ProcessSort, limit: Int) -> [ProcessGroup] {
        // The first reading is only the baseline for CPU use.
        _ = ProcessMonitor.topGroups(limit: limit, sortedBy: sort)
        Thread.sleep(forTimeInterval: 0.5)
        return ProcessMonitor.topGroups(limit: limit, sortedBy: sort)
    }

    public func measure(_ target: CleanTarget) -> Int64? { Cleaner.size(of: target) }
    public func clean(_ target: CleanTarget, admin: Admin.Method) -> Int64 { Cleaner.clean(target, admin: admin) }
    public func purge(admin: Admin.Method) -> Admin.Outcome { MemoryTools.purge(via: admin) }
    public func settle() { Thread.sleep(forTimeInterval: 1) }

    public var autoQuitStore: AutoQuitStore { AutoQuitStore() }
    public func isRunning(pid: Int32) -> Bool { kill(pid, 0) == 0 || errno == EPERM }
    public func findApp(_ query: String) -> AppIdentity? { AppLookup.find(query) }
    public func appName(for bundleID: String) -> String? { AppLookup.name(for: bundleID) }
}
#endif
