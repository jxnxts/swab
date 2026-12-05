import Foundation
import SwabCore

// What the commands print with --json. Field names are part of the public interface:
// add fields freely, but rename or remove one only in a major version.

/// Encodes nil as an explicit null, so every report always has the same keys.
@propertyWrapper
public struct Nullable<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var wrappedValue: Value?

    public init(wrappedValue: Value?) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        wrappedValue = container.decodeNil() ? nil : try container.decode(Value.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if let wrappedValue {
            try container.encode(wrappedValue)
        } else {
            try container.encodeNil()
        }
    }
}

/// A 0 to 1 fraction as a percent with one decimal: 0.7142 becomes 71.4.
func percent(_ fraction: Double) -> Double {
    (min(max(fraction, 0), 1) * 1000).rounded() / 10
}

public struct CPUReport: Codable, Equatable, Sendable {
    public var usedPercent: Double
    public var userPercent: Double
    public var systemPercent: Double
    public var cores: Int

    public init(usedPercent: Double, userPercent: Double, systemPercent: Double, cores: Int) {
        self.usedPercent = usedPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
        self.cores = cores
    }

    public init(_ cpu: CPUSnapshot) {
        self.init(
            usedPercent: percent(cpu.used), userPercent: percent(cpu.user),
            systemPercent: percent(cpu.system), cores: cpu.cores)
    }
}

public struct MemoryReport: Codable, Equatable, Sendable {
    public var totalBytes: UInt64
    public var usedBytes: UInt64
    public var usedPercent: Double
    public var appBytes: UInt64
    public var wiredBytes: UInt64
    public var compressedBytes: UInt64
    public var cachedBytes: UInt64
    public var swapUsedBytes: UInt64
    public var swapTotalBytes: UInt64
    /// "normal", "warning" or "critical".
    public var pressure: String

    public init(
        totalBytes: UInt64, usedBytes: UInt64, usedPercent: Double, appBytes: UInt64, wiredBytes: UInt64,
        compressedBytes: UInt64, cachedBytes: UInt64, swapUsedBytes: UInt64, swapTotalBytes: UInt64,
        pressure: String
    ) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.usedPercent = usedPercent
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
        self.pressure = pressure
    }

    public init(_ memory: MemorySnapshot) {
        self.init(
            totalBytes: memory.total, usedBytes: memory.used, usedPercent: percent(memory.usedFraction),
            appBytes: memory.app, wiredBytes: memory.wired, compressedBytes: memory.compressed,
            cachedBytes: memory.cached, swapUsedBytes: memory.swapUsed, swapTotalBytes: memory.swapTotal,
            pressure: memory.pressure.rawValue)
    }
}

public struct DiskReport: Codable, Equatable, Sendable {
    public var totalBytes: Int64
    public var freeBytes: Int64
    public var usedPercent: Double

    public init(totalBytes: Int64, freeBytes: Int64, usedPercent: Double) {
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.usedPercent = usedPercent
    }

    public init(_ disk: DiskSnapshot) {
        self.init(totalBytes: disk.total, freeBytes: disk.free, usedPercent: percent(disk.usedFraction))
    }
}

public struct BatteryReport: Codable, Equatable, Sendable {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    /// Minutes until empty or, while charging, until full. Null while macOS is still estimating.
    @Nullable public var minutesLeft: Int?

    public init(percent: Int, charging: Bool, pluggedIn: Bool, minutesLeft: Int?) {
        self.percent = percent
        self.charging = charging
        self.pluggedIn = pluggedIn
        self.minutesLeft = minutesLeft
    }

    public init(_ battery: BatterySnapshot) {
        self.init(
            percent: battery.percent, charging: battery.charging,
            pluggedIn: battery.pluggedIn, minutesLeft: battery.minutesLeft)
    }
}

public struct StatusReport: Codable, Equatable, Sendable {
    public var version: String
    public var cpu: CPUReport
    public var memory: MemoryReport
    public var disk: DiskReport
    /// Null on Macs without a battery.
    @Nullable public var battery: BatteryReport?

    public init(version: String, cpu: CPUReport, memory: MemoryReport, disk: DiskReport, battery: BatteryReport?) {
        self.version = version
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.battery = battery
    }
}

public struct ProcessReport: Codable, Equatable, Sendable {
    public var name: String
    public var memoryBytes: UInt64
    /// Percent of one core, like Activity Monitor: 200 is two full cores.
    public var cpuPercent: Double
    public var processCount: Int
    /// Null for processes that do not belong to an app bundle.
    @Nullable public var appPath: String?

    public init(name: String, memoryBytes: UInt64, cpuPercent: Double, processCount: Int, appPath: String?) {
        self.name = name
        self.memoryBytes = memoryBytes
        self.cpuPercent = cpuPercent
        self.processCount = processCount
        self.appPath = appPath
    }

    public init(_ group: ProcessGroup) {
        self.init(
            name: group.name, memoryBytes: group.bytes, cpuPercent: (group.cpu * 10).rounded() / 10,
            processCount: group.pids.count, appPath: group.appPath)
    }
}

public struct TopReport: Codable, Equatable, Sendable {
    /// "memory" or "cpu".
    public var sort: String
    public var processes: [ProcessReport]

    public init(sort: String, processes: [ProcessReport]) {
        self.sort = sort
        self.processes = processes
    }
}

public struct CleanCategoryReport: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var defaultOn: Bool
    public var selected: Bool
    /// Null when the size cannot be read. `note` then says why.
    @Nullable public var bytes: Int64?
    @Nullable public var note: String?
    /// Bytes removed from this category. Null unless the run deleted it.
    @Nullable public var freedBytes: Int64?

    public init(
        id: String, title: String, detail: String, defaultOn: Bool, selected: Bool,
        bytes: Int64?, note: String?, freedBytes: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.defaultOn = defaultOn
        self.selected = selected
        self.bytes = bytes
        self.note = note
        self.freedBytes = freedBytes
    }
}

public struct CleanReport: Codable, Equatable, Sendable {
    /// "dry-run" or "deleted".
    public var mode: String
    public var categories: [CleanCategoryReport]
    /// Sum of the measured sizes of the selected categories.
    public var selectedBytes: Int64
    @Nullable public var freedBytes: Int64?
    @Nullable public var diskFreeBeforeBytes: Int64?
    @Nullable public var diskFreeAfterBytes: Int64?

    public init(
        mode: String, categories: [CleanCategoryReport], selectedBytes: Int64,
        freedBytes: Int64? = nil, diskFreeBeforeBytes: Int64? = nil, diskFreeAfterBytes: Int64? = nil
    ) {
        self.mode = mode
        self.categories = categories
        self.selectedBytes = selectedBytes
        self.freedBytes = freedBytes
        self.diskFreeBeforeBytes = diskFreeBeforeBytes
        self.diskFreeAfterBytes = diskFreeAfterBytes
    }
}

public struct PurgeReport: Codable, Equatable, Sendable {
    /// "dry-run" or "purged".
    public var mode: String
    public var cachedBeforeBytes: UInt64
    @Nullable public var cachedAfterBytes: UInt64?
    @Nullable public var freedBytes: UInt64?
    /// Memory after the purge, or as it is now on a dry run.
    public var memory: MemoryReport

    public init(mode: String, cachedBeforeBytes: UInt64, cachedAfterBytes: UInt64?, freedBytes: UInt64?, memory: MemoryReport) {
        self.mode = mode
        self.cachedBeforeBytes = cachedBeforeBytes
        self.cachedAfterBytes = cachedAfterBytes
        self.freedBytes = freedBytes
        self.memory = memory
    }
}

public struct AutoQuitAppReport: Codable, Equatable, Sendable {
    public var name: String
    public var bundleID: String
    /// "in-use", "counting", "excluded" or "off".
    public var state: String
    /// Seconds since the app was last in front. Zero for the app in front.
    public var idleSeconds: Int
    /// Seconds until the app is asked to quit. Null unless `state` is "counting".
    @Nullable public var secondsLeft: Int?
    public var excludedFromIdleQuit: Bool
    public var excludedFromLastWindowQuit: Bool

    public init(
        name: String, bundleID: String, state: String, idleSeconds: Int, secondsLeft: Int?,
        excludedFromIdleQuit: Bool, excludedFromLastWindowQuit: Bool
    ) {
        self.name = name
        self.bundleID = bundleID
        self.state = state
        self.idleSeconds = idleSeconds
        self.secondsLeft = secondsLeft
        self.excludedFromIdleQuit = excludedFromIdleQuit
        self.excludedFromLastWindowQuit = excludedFromLastWindowQuit
    }
}

public struct AutoQuitReport: Codable, Equatable, Sendable {
    /// False when Swab.app is not running. Nothing is quit then, and `apps` is empty.
    public var agentRunning: Bool
    public var idleQuit: Bool
    public var idleMinutes: Int
    /// Bundle ids that are never quit for being idle.
    public var idleExclusions: [String]
    public var lastWindowQuit: Bool
    /// Bundle ids that stay open without windows.
    public var lastWindowExclusions: [String]
    /// Whether Swab.app may count windows. Null when Swab.app is not running.
    @Nullable public var accessibilityGranted: Bool?
    public var apps: [AutoQuitAppReport]

    public init(
        agentRunning: Bool, idleQuit: Bool, idleMinutes: Int, idleExclusions: [String],
        lastWindowQuit: Bool, lastWindowExclusions: [String], accessibilityGranted: Bool?,
        apps: [AutoQuitAppReport]
    ) {
        self.agentRunning = agentRunning
        self.idleQuit = idleQuit
        self.idleMinutes = idleMinutes
        self.idleExclusions = idleExclusions
        self.lastWindowQuit = lastWindowQuit
        self.lastWindowExclusions = lastWindowExclusions
        self.accessibilityGranted = accessibilityGranted
        self.apps = apps
    }
}

func encodeJSON<T: Encodable>(_ value: T) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(value) else { return "{}\n" }
    return String(decoding: data, as: UTF8.self) + "\n"
}
