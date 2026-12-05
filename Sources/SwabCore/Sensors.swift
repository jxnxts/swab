#if canImport(Darwin)
import Foundation
import Darwin
import IOKit.ps

// The reading approach (host_processor_info for CPU, IOPS for battery) was studied in
// exelban/stats (MIT, https://github.com/exelban/stats). The code here is written from scratch.

/// Measures CPU use by comparing tick counters between two readings.
public final class CPUSampler: @unchecked Sendable {
    private var previous: [UInt32] = []
    private let lock = NSLock()

    public init() {}

    public func sample() -> CPUSnapshot {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return CPUSnapshot() }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        var current = [UInt32](repeating: 0, count: Int(cpuCount) * states)
        for i in 0..<current.count { current[i] = UInt32(bitPattern: info[i]) }

        lock.lock()
        defer { lock.unlock() }
        let last = previous
        previous = current
        guard last.count == current.count else { return CPUSnapshot(cores: Int(cpuCount)) }

        var user = 0.0, system = 0.0, total = 0.0
        for core in 0..<Int(cpuCount) {
            let base = core * states
            let u = Double(current[base + Int(CPU_STATE_USER)] &- last[base + Int(CPU_STATE_USER)])
            let n = Double(current[base + Int(CPU_STATE_NICE)] &- last[base + Int(CPU_STATE_NICE)])
            let s = Double(current[base + Int(CPU_STATE_SYSTEM)] &- last[base + Int(CPU_STATE_SYSTEM)])
            let i = Double(current[base + Int(CPU_STATE_IDLE)] &- last[base + Int(CPU_STATE_IDLE)])
            user += u + n
            system += s
            total += u + n + s + i
        }
        guard total > 0 else { return CPUSnapshot(cores: Int(cpuCount)) }
        return CPUSnapshot(user: user / total, system: system / total, cores: Int(cpuCount))
    }
}

public enum Battery {
    /// nil on desktop Macs, which have no battery.
    public static func read() -> BatterySnapshot? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }

            let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let plugged = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let key = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = desc[key] as? Int
            return BatterySnapshot(
                percent: Int((Double(current) / Double(max) * 100).rounded()),
                charging: charging, pluggedIn: plugged,
                minutesLeft: (minutes ?? -1) > 0 ? minutes : nil)
        }
        return nil
    }
}
#endif
