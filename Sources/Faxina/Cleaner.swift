import Foundation

struct CleanTarget: Identifiable {
    enum Action {
        /// Delete everything *inside* these folders; the folders themselves stay.
        case contents([String])
        /// Everything inside ~/Library/Caches except Apple/iCloud and the exclusions below.
        case userCaches
        case docker
        case trash
    }

    let id: String
    let title: String
    let detail: String
    let symbol: String
    let action: Action
    var commands: [[String]] = []
    var defaultOn = true
}

enum Catalog {
    static let home = NSHomeDirectory()
    static func h(_ relative: String) -> String { "\(home)/\(relative)" }

    /// Skipped inside ~/Library/Caches: system/iCloud state, and downloads that
    /// are not really caches (deleting them breaks the tool until reinstall).
    static let cacheExclusions = [
        "com.apple.", "CloudKit", "FamilyCircle", "ms-playwright", "com.jonatassoares.faxina",
    ]

    static let targets: [CleanTarget] = [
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
            id: "docker", title: "Docker", detail: "Build cache e imagens sem tag",
            symbol: "shippingbox", action: .docker),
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
    ]
}

enum Safety {
    static let home = NSHomeDirectory()

    /// Never delete inside these, whatever the catalog says.
    static let denied: [String] = [
        "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
        "Library/Mobile Documents", "Library/CloudStorage", "Library/Application Support",
        "Library/Containers", "Library/Group Containers", "Library/Preferences", "Library/Keychains",
        "Library/Caches/CloudKit", "Library/Caches/com.apple.bird",
        ".ssh", ".aws", ".gnupg", ".kube", ".docker", ".claude", ".config", ".nvm",
    ].map { "\(home)/\($0)" }

    /// A catalog folder is usable only if it is inside home and reached without symlinks.
    static func isCleanableRoot(_ dir: String) -> Bool {
        let std = (dir as NSString).standardizingPath
        guard std.hasPrefix(home + "/"), std != home else { return false }
        return URL(fileURLWithPath: std).resolvingSymlinksInPath().path == std
    }

    static func canRemove(_ path: String) -> Bool {
        let std = (path as NSString).standardizingPath
        guard std.hasPrefix(home + "/"), !std.contains("/../") else { return false }
        let parent = (std as NSString).deletingLastPathComponent
        guard isCleanableRoot(parent) else { return false }
        return !denied.contains { std == $0 || std.hasPrefix($0 + "/") }
    }
}

enum Docker {
    static var isAvailable: Bool { Shell.which("docker") != nil }

    /// Reclaimable build cache in bytes, or nil when Docker isn't running.
    static func reclaimable() -> Int64? {
        guard isAvailable else { return nil }
        let result = Shell.run("docker", ["system", "df", "--format", "{{.Type}}\t{{.Reclaimable}}"], timeout: 10)
        guard result.status == 0 else { return nil }
        for line in result.output.split(separator: "\n") where line.hasPrefix("Build Cache") {
            return parseSize(line.split(separator: "\t").last.map(String.init) ?? "")
        }
        return 0
    }

    static func prune() {
        Shell.run("docker", ["builder", "prune", "-af"], timeout: 600)
        Shell.run("docker", ["image", "prune", "-f"], timeout: 300)
    }

    /// Docker prints decimal units: "20.88GB", "653.7MB (99%)", "0B".
    static func parseSize(_ text: String) -> Int64 {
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

enum Cleaner {
    static func items(for target: CleanTarget) -> [String] {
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
        case .docker:
            return []
        }
    }

    static func size(of target: CleanTarget) -> Int64? {
        switch target.action {
        case .docker:
            return Docker.reclaimable()
        default:
            return items(for: target).reduce(0) { $0 + allocatedSize($1) }
        }
    }

    /// Returns the bytes actually removed.
    static func clean(_ target: CleanTarget) -> Int64 {
        var freed: Int64 = 0
        switch target.action {
        case .docker:
            freed = Docker.reclaimable() ?? 0
            Docker.prune()
        case .trash:
            let size = self.size(of: target) ?? 0
            if Shell.appleScript("tell application \"Finder\" to empty trash") { freed = size }
        case .contents, .userCaches:
            for item in items(for: target) where Safety.canRemove(item) {
                let size = allocatedSize(item)
                if (try? FileManager.default.removeItem(atPath: item)) != nil { freed += size }
            }
        }
        for command in target.commands {
            Shell.run(command[0], Array(command.dropFirst()))
        }
        return freed
    }

    private static func children(of dir: String) -> [String] {
        guard Safety.isCleanableRoot(dir),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        return names.map { "\(dir)/\($0)" }
    }

    static func allocatedSize(_ path: String) -> Int64 {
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

enum MemoryTools {
    /// Flushes the disk cache from RAM. Needs admin, so macOS asks for the password.
    static func purge() -> Bool {
        Shell.appleScript("do shell script \"/usr/sbin/purge\" with administrator privileges")
    }
}
