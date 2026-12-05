import Foundation

public enum MemoryPressure: String, Sendable {
    case normal, warning, critical

    public var label: String {
        switch self {
        case .normal: "normal"
        case .warning: "high"
        case .critical: "critical"
        }
    }
}

public struct MemorySnapshot: Sendable {
    public var total: UInt64 = ProcessInfo.processInfo.physicalMemory
    public var app: UInt64 = 0
    public var wired: UInt64 = 0
    public var compressed: UInt64 = 0
    public var cached: UInt64 = 0
    public var swapUsed: UInt64 = 0
    public var swapTotal: UInt64 = 0
    public var pressure: MemoryPressure = .normal

    public init() {}

    /// Same definition as Activity Monitor's "Memory Used".
    public var used: UInt64 { app + wired + compressed }
    public var usedFraction: Double { total == 0 ? 0 : min(1, Double(used) / Double(total)) }
}

public struct DiskSnapshot: Sendable {
    public var free: Int64 = 0
    public var total: Int64 = 0

    public init(free: Int64 = 0, total: Int64 = 0) {
        self.free = free
        self.total = total
    }

    public var usedFraction: Double { total == 0 ? 0 : 1 - Double(free) / Double(total) }
}

public struct CPUSnapshot: Sendable {
    public var user: Double = 0
    public var system: Double = 0
    public var cores: Int = ProcessInfo.processInfo.activeProcessorCount

    public var used: Double { min(1, user + system) }

    public init(user: Double = 0, system: Double = 0, cores: Int = ProcessInfo.processInfo.activeProcessorCount) {
        self.user = user
        self.system = system
        self.cores = cores
    }
}

public struct BatterySnapshot: Sendable {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    /// Minutes until empty (on battery) or full (charging); nil while macOS is still estimating.
    public var minutesLeft: Int?

    public init(percent: Int, charging: Bool, pluggedIn: Bool, minutesLeft: Int?) {
        self.percent = percent
        self.charging = charging
        self.pluggedIn = pluggedIn
        self.minutesLeft = minutesLeft
    }
}

/// Processes of the current user, grouped by owning .app bundle (helpers included)
/// or by executable name when they don't live inside an app.
public struct ProcessGroup: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let appPath: String?
    public var pids: [Int32]
    public var bytes: UInt64
    /// CPU use as a percent of one core (200 = two full cores), like Activity Monitor.
    public var cpu: Double = 0

    public init(id: String, name: String, appPath: String?, pids: [Int32], bytes: UInt64, cpu: Double = 0) {
        self.id = id
        self.name = name
        self.appPath = appPath
        self.pids = pids
        self.bytes = bytes
        self.cpu = cpu
    }
}

public enum ProcessSort: String, Sendable { case memory, cpu }
