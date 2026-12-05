#if canImport(Darwin)
import Foundation
import Darwin

public enum SystemStats {
    private static let host = mach_host_self()

    public static func memory() -> MemorySnapshot {
        var snap = MemorySnapshot()

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let page = UInt64(vm_kernel_page_size)
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            snap.app = (internalPages > purgeable ? internalPages - purgeable : 0) * page
            snap.wired = UInt64(stats.wire_count) * page
            snap.compressed = UInt64(stats.compressor_page_count) * page
            snap.cached = (UInt64(stats.external_page_count) + purgeable) * page
        }

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            snap.swapUsed = swap.xsu_used
            snap.swapTotal = swap.xsu_total
        }

        var level: Int32 = 0
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            snap.pressure = level >= 4 ? .critical : level >= 2 ? .warning : .normal
        }
        return snap
    }

    public static func disk() -> DiskSnapshot {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        return DiskSnapshot(free: Int64(values?.volumeAvailableCapacity ?? 0),
                            total: Int64(values?.volumeTotalCapacity ?? 0))
    }
}
#endif
