import Foundation

public struct CleanTarget: Identifiable, Sendable {
    public enum Action: Sendable {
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
    /// What gets deleted. Empty when the title already says it.
    public let detail: String
    public let action: Action
    public var commands: [[String]] = []
    public var defaultOn = true
    /// Shown instead of a size when the target can't be measured.
    public var unmeasured = "—"
    /// True when cleaning works even though the size can't be read first.
    public var cleansUnmeasured = false
}

public enum Catalog {
    public static let home = NSHomeDirectory()
    public static func h(_ relative: String) -> String { "\(home)/\(relative)" }

    /// Skipped inside ~/Library/Caches: system/iCloud state, and downloads that
    /// are not really caches (deleting them breaks the tool until reinstall).
    public static let cacheExclusions = [
        "com.apple.", "CloudKit", "FamilyCircle", "ms-playwright", SwabInfo.bundleID,
    ]

    public static let targets: [CleanTarget] = [
        CleanTarget(
            id: "app-caches", title: "App caches",
            detail: "~/Library/Caches, except Apple and iCloud",
            action: .userCaches),
        CleanTarget(
            id: "dev-caches", title: "Developer caches",
            detail: "npm, yarn, bun, uv, pip, Gradle, Cargo, Homebrew",
            action: .contents([
                h(".npm/_cacache"), h(".npm/_logs"), h(".cache/yarn"), h(".yarn/berry/cache"),
                h(".bun/install/cache"), h(".cache/uv"), h(".cache/pip"), h(".cache/pypoetry"),
                h(".gradle/caches"), h(".cargo/registry/cache"), h(".cache/node-gyp"),
            ]),
            commands: [["brew", "cleanup", "-s", "--prune=all"]]),
        CleanTarget(
            id: "xcode", title: "Xcode and simulators",
            detail: "DerivedData, simulator caches, previews",
            action: .contents([
                h("Library/Developer/Xcode/DerivedData"), h("Library/Developer/CoreSimulator/Caches"),
                h("Library/Developer/Xcode/UserData/Previews"), h("Library/Developer/XCTestDevices"),
            ])),
        CleanTarget(
            id: "logs", title: "Logs", detail: "~/Library/Logs",
            action: .contents([h("Library/Logs")])),
        CleanTarget(
            id: "docker", title: "Docker", detail: "Build cache and images no container uses",
            action: .docker, unmeasured: "not running"),
        CleanTarget(
            id: "old-versions", title: "Old tool versions",
            detail: "Old Codex and cursor-agent releases",
            action: .oldToolVersions),
        CleanTarget(
            id: "claude-temp", title: "Claude Code temp files",
            detail: "Closed sessions in /private/tmp",
            action: .claudeTemp),
        CleanTarget(
            id: "tool-downloads", title: "Models and browsers",
            detail: "Hugging Face, Playwright and Puppeteer downloads",
            action: .contents([
                h(".cache/huggingface/hub"), h(".cache/huggingface/xet"), h(".cache/huggingface/datasets"),
                h("Library/Caches/ms-playwright"), h(".cache/ms-playwright"), h(".cache/puppeteer"),
            ]),
            defaultOn: false),
        CleanTarget(
            id: "trash", title: "Trash", detail: "",
            action: .trash, defaultOn: false),
        CleanTarget(
            id: "system-queue", title: "macOS cleanup queue",
            detail: "/private/var/dirs_cleaner, needs the admin password",
            action: .systemQueue, defaultOn: false, unmeasured: "unknown", cleansUnmeasured: true),
    ]
}
