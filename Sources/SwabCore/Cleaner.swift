import Foundation

public enum Docker {
    public static var isAvailable: Bool { Shell.which("docker") != nil }

    /// Reclaimable build cache plus unused images, in bytes, or nil when Docker isn't running.
    /// Volumes are left out on purpose: they hold database data.
    public static func reclaimable() -> Int64? {
        guard isAvailable else { return nil }
        let result = Shell.run("docker", ["system", "df", "--format", "{{.Type}}\t{{.Reclaimable}}"], timeout: 30)
        guard result.status == 0 else { return nil }
        return result.output.split(separator: "\n")
            .filter { $0.hasPrefix("Build Cache") || $0.hasPrefix("Images") }
            .reduce(0) { $0 + parseSize($1.split(separator: "\t").last.map(String.init) ?? "") }
    }

    /// Images are re-pulled when needed; containers, running or stopped, keep theirs.
    public static func prune() {
        Shell.run("docker", ["builder", "prune", "-af"], timeout: 600)
        Shell.run("docker", ["image", "prune", "-af"], timeout: 300)
    }

    /// Docker prints decimal units: "20.88GB", "653.7MB (99%)", "0B".
    public static func parseSize(_ text: String) -> Int64 {
        let scanner = Scanner(string: text)
        guard let number = scanner.scanDouble() else { return 0 }
        let unit = (scanner.scanCharacters(from: .letters) ?? "B").uppercased()
        let multiplier: Double = switch unit {
        case "KB": 1e3
        case "MB": 1e6
        case "GB": 1e9
        case "TB": 1e12
        default: 1
        }
        return Int64(number * multiplier)
    }
}

public enum OldTools {
    /// Folders holding one subfolder per release, and how to find the release in use.
    public static func items() -> [String] {
        var items: [String] = []
        for package in ["app-server-daemon", "standalone"] {
            let base = Catalog.h(".codex/packages/\(package)")
            items += stale(in: "\(base)/releases", current: link("\(base)/current"))
        }
        // ~/.local/bin/cursor-agent -> .../versions/<version>/cursor-agent
        let cursor = link(Catalog.h(".local/bin/cursor-agent")).map { ($0 as NSString).deletingLastPathComponent }
        items += stale(in: Catalog.h(".local/share/cursor-agent/versions"), current: cursor)

        let running = Shell.run("/bin/ps", ["-axo", "command="], timeout: 10).output
        return items.filter { !running.contains($0 + "/") }
    }

    private static func link(_ path: String) -> String? {
        try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    }

    /// Without a known current release nothing is stale: better keep all than break the tool.
    private static func stale(in dir: String, current: String?) -> [String] {
        guard let current, let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        let keep = (current as NSString).lastPathComponent
        return names.filter { $0 != keep && !$0.hasPrefix(".") }.map { "\(dir)/\($0)" }
    }
}

public enum ClaudeTemp {
    public static let root = "/private/tmp/claude-\(getuid())"
    /// A session touched this recently counts as open even if no process names it.
    public static let idle: TimeInterval = 24 * 3600

    public static func items() -> [String] {
        let fm = FileManager.default
        let running = Shell.run("/bin/ps", ["-axo", "command="], timeout: 10).output
        let projects = (try? fm.contentsOfDirectory(atPath: root)) ?? []
        return projects.flatMap { project -> [String] in
            let dir = "\(root)/\(project)"
            let sessions = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
            return sessions
                .filter { UUID(uuidString: $0) != nil && !running.contains($0) }
                .map { "\(dir)/\($0)" }
                .filter { !touchedRecently($0) }
        }
    }

    /// Checks the session folder and two levels below it (scratchpad, tasks and their files).
    private static func touchedRecently(_ path: String, depth: Int = 2) -> Bool {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-idle)
        if let date = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date, date > cutoff {
            return true
        }
        guard depth > 0, let names = try? fm.contentsOfDirectory(atPath: path) else { return false }
        return names.contains { touchedRecently("\(path)/\($0)", depth: depth - 1) }
    }
}

public enum SystemQueue {
    /// The folder is root-only, so it can't be measured; the gain shows up as free disk.
    public static func clean(via method: Admin.Method = .dialog) -> Admin.Outcome {
        Admin.run("/bin/rm -rf /private/var/dirs_cleaner/*", via: method)
    }
}

public enum Cleaner {
    public static func items(for target: CleanTarget) -> [String] {
        switch target.action {
        case .contents(let dirs):
            return dirs.flatMap(children)
        case .userCaches:
            return children(of: Catalog.h("Library/Caches")).filter { item in
                let name = (item as NSString).lastPathComponent
                return !Catalog.cacheExclusions.contains { name.hasPrefix($0) }
            }
        case .trash:
            return (try? FileManager.default.contentsOfDirectory(atPath: Catalog.h(".Trash")))?
                .map { Catalog.h(".Trash/\($0)") } ?? []
        case .oldToolVersions:
            return OldTools.items()
        case .claudeTemp:
            return ClaudeTemp.items()
        case .docker, .systemQueue:
            return []
        }
    }

    public static func size(of target: CleanTarget) -> Int64? {
        switch target.action {
        case .docker:
            return Docker.reclaimable()
        case .systemQueue:
            return nil
        default:
            return items(for: target).reduce(0) { $0 + allocatedSize($1) }
        }
    }

    /// Returns the bytes actually removed. `admin` is how to ask for root when a target needs it.
    public static func clean(_ target: CleanTarget, admin: Admin.Method = .dialog) -> Int64 {
        var freed: Int64 = 0
        switch target.action {
        case .docker:
            freed = Docker.reclaimable() ?? 0
            Docker.prune()
        case .trash:
            let size = self.size(of: target) ?? 0
            if Shell.appleScript("tell application \"Finder\" to empty trash") { freed = size }
        case .systemQueue:
            freed = cleanSystemQueue(via: admin)
        case .claudeTemp:
            for item in items(for: target) where Safety.canRemoveClaudeSession(item) {
                freed += remove(item)
            }
        case .contents, .userCaches, .oldToolVersions:
            for item in items(for: target) where Safety.canRemove(item) {
                freed += remove(item)
            }
        }
        for command in target.commands {
            Shell.run(command[0], Array(command.dropFirst()))
        }
        return freed
    }

    /// The queue can't be measured, so the bytes freed are read from the change in free disk space.
    private static func cleanSystemQueue(via admin: Admin.Method) -> Int64 {
        #if canImport(Darwin)
        let before = SystemStats.disk().free
        guard SystemQueue.clean(via: admin) == .done else { return 0 }
        return max(0, SystemStats.disk().free - before)
        #else
        return 0
        #endif
    }

    private static func remove(_ item: String) -> Int64 {
        let size = allocatedSize(item)
        return (try? FileManager.default.removeItem(atPath: item)) != nil ? size : 0
    }

    private static func children(of dir: String) -> [String] {
        guard Safety.isCleanableRoot(dir),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        return names.map { "\(dir)/\($0)" }
    }

    public static func allocatedSize(_ path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isSymbolicLink != true else { return 0 }
        guard values.isDirectory == true else { return Int64(values.totalFileAllocatedSize ?? 0) }

        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        while let file = enumerator?.nextObject() as? URL {
            total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }
}

public enum MemoryTools {
    /// Flushes the file cache from RAM. purge needs root, so macOS asks for the password.
    public static func purge(via method: Admin.Method = .dialog) -> Admin.Outcome {
        Admin.run("/usr/sbin/purge", via: method)
    }
}
