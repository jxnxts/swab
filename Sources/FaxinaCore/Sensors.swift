import Foundation
import Darwin
import IOKit.ps
import UserNotifications

// Ideias de leitura (host_processor_info para CPU, IOPS para bateria) estudadas em
// exelban/stats (MIT, https://github.com/exelban/stats). Código reescrito para o Faxina.

public struct CPUSnapshot {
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

/// Mede o uso de CPU comparando os contadores de ticks entre duas leituras.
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

public struct BatterySnapshot {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    /// Minutos até esvaziar (na bateria) ou encher (carregando); nil quando o macOS ainda calcula.
    public var minutesLeft: Int?
}

public enum Battery {
    /// nil em Macs de mesa (sem bateria).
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

/// Avisos do macOS quando a memória fica crítica ou o disco quase acaba. Só roda se o usuário ligar.
public enum Alerts {
    private static var available: Bool { Bundle.main.bundleIdentifier != nil }

    public static func requestPermission() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    public static func send(title: String, body: String) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
