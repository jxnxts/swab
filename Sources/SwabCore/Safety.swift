import Foundation

public enum Safety {
    public static let home = NSHomeDirectory()

    /// Never delete inside these, whatever the catalog says. Paths are relative to home.
    public static let deniedFolders: [String] = [
        "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
        "Library/Mobile Documents", "Library/CloudStorage", "Library/Application Support",
        "Library/Containers", "Library/Group Containers", "Library/Preferences", "Library/Keychains",
        "Library/Caches/CloudKit", "Library/Caches/com.apple.bird",
        ".ssh", ".aws", ".gnupg", ".kube", ".docker", ".claude", ".config", ".nvm",
    ]

    /// A catalog folder is usable only if it is inside home and reached without symlinks.
    public static func isCleanableRoot(_ dir: String, home: String = Safety.home) -> Bool {
        let std = (dir as NSString).standardizingPath
        guard std.hasPrefix(home + "/"), std != home else { return false }
        return URL(fileURLWithPath: std).resolvingSymlinksInPath().path == std
    }

    /// Claude Code session folders live outside home, so they get their own narrow check:
    /// exactly <root>/<project>/<session-uuid>, owned by this user, no symlinks.
    public static func canRemoveClaudeSession(_ path: String, root: String = ClaudeTemp.root) -> Bool {
        // realpath only: standardizingPath and resolvingSymlinksInPath both rewrite /private/tmp to /tmp.
        // Requiring the resolved path to equal the input rules out "..", "." and symlinks.
        guard let real = realpath(path, nil) else { return false }
        defer { free(real) }
        let std = String(cString: real)
        guard std == path, std.hasPrefix(root + "/") else { return false }
        let parts = std.dropFirst(root.count + 1).split(separator: "/")
        guard parts.count == 2, UUID(uuidString: String(parts[1])) != nil else { return false }
        let owner = (try? FileManager.default.attributesOfItem(atPath: std))?[.ownerAccountID] as? NSNumber
        return owner?.uint32Value == getuid()
    }

    public static func canRemove(_ path: String, home: String = Safety.home) -> Bool {
        let std = (path as NSString).standardizingPath
        guard std.hasPrefix(home + "/"), !std.contains("/../") else { return false }
        let parent = (std as NSString).deletingLastPathComponent
        guard isCleanableRoot(parent, home: home) else { return false }
        return !deniedFolders.contains {
            let denied = "\(home)/\($0)"
            return std == denied || std.hasPrefix(denied + "/")
        }
    }
}
