import Foundation

public struct CleanTarget: Identifiable {
    public enum Action {
        /// Delete everything *inside* these folders; the folders themselves stay.
        case contents([String])
        /// Everything inside ~/Library/Caches except Apple/iCloud and the exclusions below.
        case userCaches
        case docker
        case trash
        /// Superseded releases of self-updating CLIs; the active one is kept.
        case oldToolVersions
        /// Leftover session folders in Claude Code's /private/tmp area.
        case claudeTemp
        /// macOS's own /private/var/dirs_cleaner queue. Needs the admin password.
        case systemQueue
    }

    public let id: String
    public let title: String
    public let detail: String
    public let symbol: String
    public let action: Action
    public var commands: [[String]] = []
    public var defaultOn = true
    /// Shown instead of a size when the target can't be measured.
    public var unmeasured = "—"
}

public enum Catalog {
    public static let home = NSHomeDirectory()
    public static func h(_ relative: String) -> String { "\(home)/\(relative)" }

    /// Skipped inside ~/Library/Caches: system/iCloud state, and downloads that
    /// are not really caches (deleting them breaks the tool until reinstall).
    public static let cacheExclusions = [
        "com.apple.", "CloudKit", "FamilyCircle", "ms-playwright", "com.jonatassoares.faxina",
    ]

    public static let targets: [CleanTarget] = [
        CleanTarget(
            id: "appCaches", title: "Caches de apps",
            detail: "~/Library/Caches (sem Apple e iCloud)", symbol: "square.stack.3d.up",
            action: .userCaches),
        CleanTarget(
            id: "dev", title: "Caches de dev",
            detail: "npm, yarn, bun, uv, pip, Gradle, Cargo, Homebrew", symbol: "hammer",
            action: .contents([
                h(".npm/_cacache"), h(".npm/_logs"), h(".cache/yarn"), h(".yarn/berry/cache"),
                h(".bun/install/cache"), h(".cache/uv"), h(".cache/pip"), h(".cache/pypoetry"),
                h(".gradle/caches"), h(".cargo/registry/cache"), h(".cache/node-gyp"),
            ]),
            commands: [["brew", "cleanup", "-s", "--prune=all"]]),
        CleanTarget(
            id: "xcode", title: "Xcode e simuladores",
            detail: "DerivedData, caches do simulador, previews", symbol: "swift",
            action: .contents([
                h("Library/Developer/Xcode/DerivedData"), h("Library/Developer/CoreSimulator/Caches"),
                h("Library/Developer/Xcode/UserData/Previews"), h("Library/Developer/XCTestDevices"),
            ])),
        CleanTarget(
            id: "logs", title: "Logs", detail: "~/Library/Logs", symbol: "doc.text",
            action: .contents([h("Library/Logs")])),
        CleanTarget(
            id: "docker", title: "Docker", detail: "Build cache e imagens que nenhum container usa",
            symbol: "shippingbox", action: .docker, unmeasured: "parado"),
        CleanTarget(
            id: "oldTools", title: "Versões antigas de ferramentas",
            detail: "Codex e cursor-agent (mantém a versão em uso)", symbol: "clock.arrow.circlepath",
            action: .oldToolVersions),
        CleanTarget(
            id: "claudeTemp", title: "Temporários do Claude Code",
            detail: "Sessões encerradas em /private/tmp/claude", symbol: "terminal",
            action: .claudeTemp),
        CleanTarget(
            id: "downloads", title: "Modelos e navegadores baixados",
            detail: "Hugging Face, Playwright, Puppeteer (baixam de novo)", symbol: "brain",
            action: .contents([
                h(".cache/huggingface/hub"), h(".cache/huggingface/xet"), h(".cache/huggingface/datasets"),
                h("Library/Caches/ms-playwright"), h(".cache/ms-playwright"), h(".cache/puppeteer"),
            ]),
            defaultOn: false),
        CleanTarget(
            id: "trash", title: "Lixeira", detail: "Esvazia pelo Finder", symbol: "trash",
            action: .trash, defaultOn: false),
        CleanTarget(
            id: "systemQueue", title: "Fila de limpeza do macOS",
            detail: "/private/var/dirs_cleaner, pede senha", symbol: "lock.shield",
            action: .systemQueue, defaultOn: false, unmeasured: "pede senha"),
    ]
}

public enum Safety {
    public static let home = NSHomeDirectory()

    /// Never delete inside these, whatever the catalog says.
    public static let denied: [String] = [
        "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
        "Library/Mobile Documents", "Library/CloudStorage", "Library/Application Support",
        "Library/Containers", "Library/Group Containers", "Library/Preferences", "Library/Keychains",
        "Library/Caches/CloudKit", "Library/Caches/com.apple.bird",
        ".ssh", ".aws", ".gnupg", ".kube", ".docker", ".claude", ".config", ".nvm",
    ].map { "\(home)/\($0)" }

    /// A catalog folder is usable only if it is inside home and reached without symlinks.
    public static func isCleanableRoot(_ dir: String) -> Bool {
        let std = (dir as NSString).standardizingPath
        guard std.hasPrefix(home + "/"), std != home else { return false }
        return URL(fileURLWithPath: std).resolvingSymlinksInPath().path == std
    }

    /// Claude Code session folders live outside home, so they get their own narrow check:
    /// exactly <root>/<project>/<session-uuid>, owned by this user, no symlinks.
    public static func canRemoveClaudeSession(_ path: String) -> Bool {
        // realpath only: standardizingPath and resolvingSymlinksInPath both rewrite /private/tmp to /tmp.
        // Requiring the resolved path to equal the input rules out "..", "." and symlinks.
        let root = ClaudeTemp.root
        guard let real = realpath(path, nil) else { return false }
        defer { free(real) }
        let std = String(cString: real)
        guard std == path, std.hasPrefix(root + "/") else { return false }
        let parts = std.dropFirst(root.count + 1).split(separator: "/")
        guard parts.count == 2, UUID(uuidString: String(parts[1])) != nil else { return false }
        let owner = (try? FileManager.default.attributesOfItem(atPath: std))?[.ownerAccountID] as? NSNumber
        return owner?.uint32Value == getuid()
    }

    public static func canRemove(_ path: String) -> Bool {
        let std = (path as NSString).standardizingPath
        guard std.hasPrefix(home + "/"), !std.contains("/../") else { return false }
        let parent = (std as NSString).deletingLastPathComponent
        guard isCleanableRoot(parent) else { return false }
        return !denied.contains { std == $0 || std.hasPrefix($0 + "/") }
    }
}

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
    public static func clean() -> Bool {
        Shell.appleScript(
            "do shell script \"/bin/rm -rf /private/var/dirs_cleaner/*\" with administrator privileges")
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

    /// Returns the bytes actually removed.
    public static func clean(_ target: CleanTarget) -> Int64 {
        var freed: Int64 = 0
        switch target.action {
        case .docker:
            freed = Docker.reclaimable() ?? 0
            Docker.prune()
        case .trash:
            let size = self.size(of: target) ?? 0
            if Shell.appleScript("tell application \"Finder\" to empty trash") { freed = size }
        case .systemQueue:
            let before = SystemStats.disk().free
            if SystemQueue.clean() { freed = max(0, SystemStats.disk().free - before) }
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
    /// Flushes the disk cache from RAM. Needs admin, so macOS asks for the password.
    public static func purge() -> Bool {
        Shell.appleScript("do shell script \"/usr/sbin/purge\" with administrator privileges")
    }
}
