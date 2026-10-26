import AppKit
import Darwin

/// Processes of the current user, grouped by owning .app bundle (helpers included)
/// or by executable name when they don't live inside an app.
struct ProcessGroup: Identifiable {
    let id: String
    let name: String
    let appPath: String?
    var pids: [pid_t]
    var bytes: UInt64
}

enum ProcessMonitor {
    static func topGroups(limit: Int = 6) -> [ProcessGroup] {
        let me = getpid()
        let uid = getuid()
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let n = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size)))

        var groups: [String: ProcessGroup] = [:]
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for pid in pids.prefix(max(0, n)) where pid > 0 && pid != me {
            var short = proc_bsdshortinfo()
            let shortSize = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, shortSize) == shortSize,
                  short.pbsi_uid == uid else { continue }

            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard ok == 0 else { continue }

            let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            let path = len > 0 ? String(cString: pathBuf) : ""
            let (key, name, appPath) = identify(path: path, short: short)

            groups[key, default: ProcessGroup(id: key, name: name, appPath: appPath, pids: [], bytes: 0)].pids.append(pid)
            groups[key]?.bytes += usage.ri_phys_footprint
        }

        return Array(groups.values.sorted { $0.bytes > $1.bytes }.prefix(limit))
    }

    private static func identify(path: String, short: proc_bsdshortinfo) -> (key: String, name: String, appPath: String?) {
        if let range = path.range(of: ".app/") {
            let appPath = String(path[..<range.lowerBound]) + ".app"
            let name = ((appPath as NSString).lastPathComponent as NSString).deletingPathExtension
            return (appPath, name, appPath)
        }
        if path.contains("Virtualization.VirtualMachine") {
            return ("vm", "Máquina virtual (Docker/VM)", nil)
        }
        var comm = short.pbsi_comm
        let shortName = withUnsafeBytes(of: &comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let name = path.isEmpty ? shortName : (path as NSString).lastPathComponent
        return (name, name, nil)
    }

    /// Quits GUI apps politely; plain processes get SIGTERM.
    static func terminate(_ group: ProcessGroup) {
        let apps = group.pids.compactMap { NSRunningApplication(processIdentifier: $0) }
        if apps.isEmpty {
            group.pids.forEach { kill($0, SIGTERM) }
        } else {
            apps.forEach { $0.terminate() }
        }
    }
}
