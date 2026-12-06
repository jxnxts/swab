import Foundation

// Quit unused apps: closing apps that sit unused, and apps whose last window was closed.
// The types keep the feature's first name, auto-quit, and so do the files on disk.
// This file is the portable part: the settings, the file both the app and the
// command read, and the rule that decides when an app is due. The part that
// watches apps and asks them to quit is in AutoQuitAgent.swift.

public struct AutoQuitSettings: Codable, Equatable, Sendable {
    /// Quit apps that have not been used for `idleMinutes`.
    public var idleQuit = false
    public var idleMinutes = AutoQuit.defaultMinutes
    /// Bundle ids that are never quit for being idle.
    public var idleExclusions: [String] = []
    /// Quit an app when its last window closes.
    public var lastWindowQuit = false
    /// Bundle ids that stay open without windows.
    public var lastWindowExclusions: [String] = AutoQuit.mediaPlayers
    /// Bundle id to the moment its idle timer was restarted by hand.
    public var timerResets: [String: Date] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case idleQuit, idleMinutes, idleExclusions, lastWindowQuit, lastWindowExclusions, timerResets
    }

    /// Missing keys keep their defaults, so an older file still loads.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        idleQuit = try values.decodeIfPresent(Bool.self, forKey: .idleQuit) ?? idleQuit
        let minutes = try values.decodeIfPresent(Int.self, forKey: .idleMinutes) ?? idleMinutes
        idleMinutes = AutoQuit.steps.contains(minutes) ? minutes : AutoQuit.defaultMinutes
        idleExclusions = try values.decodeIfPresent([String].self, forKey: .idleExclusions) ?? idleExclusions
        lastWindowQuit = try values.decodeIfPresent(Bool.self, forKey: .lastWindowQuit) ?? lastWindowQuit
        lastWindowExclusions =
            try values.decodeIfPresent([String].self, forKey: .lastWindowExclusions) ?? lastWindowExclusions
        timerResets = try values.decodeIfPresent([String: Date].self, forKey: .timerResets) ?? timerResets
    }

    public func excludesFromIdleQuit(_ bundleID: String) -> Bool {
        AutoQuit.contains(idleExclusions, bundleID)
    }

    public func excludesFromLastWindowQuit(_ bundleID: String) -> Bool {
        AutoQuit.contains(lastWindowExclusions, bundleID)
    }

    public mutating func setExcluded(_ excluded: Bool, _ bundleID: String, lastWindow: Bool) {
        var list = lastWindow ? lastWindowExclusions : idleExclusions
        list.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
        if excluded { list.append(bundleID) }
        if lastWindow { lastWindowExclusions = list } else { idleExclusions = list }
    }

    /// True when no rule that is on can quit this app. With both rules off, it has to be on both lists.
    public func keepsOpen(_ bundleID: String) -> Bool {
        let idle = excludesFromIdleQuit(bundleID)
        let lastWindow = excludesFromLastWindowQuit(bundleID)
        switch (idleQuit, lastWindowQuit) {
        case (true, false): return idle
        case (false, true): return lastWindow
        default: return idle && lastWindow
        }
    }

    /// Puts the app on both lists, or takes it off both.
    public mutating func setKeptOpen(_ kept: Bool, _ bundleID: String) {
        setExcluded(kept, bundleID, lastWindow: false)
        setExcluded(kept, bundleID, lastWindow: true)
    }

    /// Resets older than the longest idle time can no longer change anything.
    public mutating func dropExpiredResets(now: Date) {
        let longest = TimeInterval((AutoQuit.steps.last ?? AutoQuit.defaultMinutes) * 60)
        timerResets = timerResets.filter { now.timeIntervalSince($0.value) < longest }
    }
}

/// An app by its bundle id, with the name Finder shows for it.
public struct AppIdentity: Equatable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// One running app as the agent sees it.
public struct TrackedApp: Codable, Equatable, Sendable, Identifiable {
    public var bundleID: String
    public var name: String
    public var pid: Int32
    /// When the app was last in front, or when it was launched if it never was.
    public var lastUsed: Date
    /// True while the app is the one in front.
    public var active: Bool

    public var id: String { bundleID }

    public init(bundleID: String, name: String, pid: Int32, lastUsed: Date, active: Bool) {
        self.bundleID = bundleID
        self.name = name
        self.pid = pid
        self.lastUsed = lastUsed
        self.active = active
    }
}

/// What the agent in Swab.app last wrote, so `swab autoquit` can show the timers.
public struct AutoQuitState: Codable, Equatable, Sendable {
    public var updatedAt: Date
    public var agentPID: Int32
    /// Whether macOS lets Swab.app count other apps' windows.
    public var accessibilityGranted: Bool
    public var apps: [TrackedApp]

    public init(updatedAt: Date, agentPID: Int32, accessibilityGranted: Bool, apps: [TrackedApp]) {
        self.updatedAt = updatedAt
        self.agentPID = agentPID
        self.accessibilityGranted = accessibilityGranted
        self.apps = apps
    }
}

public enum AutoQuit {
    /// The idle times on offer, in minutes: 15 minutes to 48 hours.
    public static let steps = [15, 30, 60, 120, 240, 480, 720, 1440, 2880]
    public static let defaultMinutes = 480

    /// Players keep playing with their window closed, so they start out excluded
    /// from quitting on last window close.
    public static let mediaPlayers = [
        "com.apple.Music", "com.spotify.client", "com.apple.podcasts", "org.videolan.vlc",
    ]

    /// Names for the list above, for a Mac where the player is not installed.
    public static let mediaPlayerNames = [
        "com.apple.Music": "Music", "com.spotify.client": "Spotify",
        "com.apple.podcasts": "Podcasts", "org.videolan.vlc": "VLC",
    ]

    /// Never quit, whatever the settings say.
    public static let protected = ["com.apple.finder", SwabInfo.bundleID]

    /// How often the agent writes its state. A state older than a few of these means the agent is gone.
    public static let stateInterval: TimeInterval = 15

    public static func isProtected(_ bundleID: String) -> Bool {
        contains(protected, bundleID)
    }

    static func contains(_ list: [String], _ bundleID: String) -> Bool {
        list.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    public enum Standing: Equatable, Sendable {
        /// Idle quit is turned off.
        case off
        /// On the exclusion list.
        case excluded
        /// The app in front. Its timer starts when you leave it.
        case inUse
        /// Counting down. At zero the app is asked to quit.
        case counting(secondsLeft: Int)
    }

    public static func standing(of app: TrackedApp, settings: AutoQuitSettings, now: Date) -> Standing {
        guard settings.idleQuit else { return .off }
        if settings.excludesFromIdleQuit(app.bundleID) || isProtected(app.bundleID) { return .excluded }
        if app.active { return .inUse }
        let left = TimeInterval(settings.idleMinutes * 60) - idleTime(of: app, settings: settings, now: now)
        return .counting(secondsLeft: max(0, Int(left.rounded(.up))))
    }

    /// Seconds since the app was last used or had its timer restarted.
    public static func idleTime(of app: TrackedApp, settings: AutoQuitSettings, now: Date) -> TimeInterval {
        if app.active { return 0 }
        var since = app.lastUsed
        if let reset = settings.timerResets.first(where: { $0.key.caseInsensitiveCompare(app.bundleID) == .orderedSame }) {
            since = max(since, reset.value)
        }
        return max(0, now.timeIntervalSince(since))
    }

    /// The apps whose time is up.
    public static func due(_ apps: [TrackedApp], settings: AutoQuitSettings, now: Date) -> [TrackedApp] {
        apps.filter { standing(of: $0, settings: settings, now: now) == .counting(secondsLeft: 0) }
    }

    /// What the rules that are on will do with an app, in the words of the panel's list.
    public enum Outlook: Equatable, Sendable {
        /// Both rules are off.
        case off
        /// No rule that is on can quit it.
        case keptOpen
        case inUse
        case counting(secondsLeft: Int)
        /// Only closing its last window quits it.
        case lastWindowOnly
    }

    public static func outlook(of app: TrackedApp, settings: AutoQuitSettings, now: Date) -> Outlook {
        guard settings.idleQuit || settings.lastWindowQuit else { return .off }
        if isProtected(app.bundleID) || settings.keepsOpen(app.bundleID) { return .keptOpen }
        switch standing(of: app, settings: settings, now: now) {
        case .inUse: return .inUse
        case .counting(let seconds): return .counting(secondsLeft: seconds)
        case .off, .excluded: return .lastWindowOnly
        }
    }

    /// The app that will be asked to quit first for being unused, and the seconds it has left.
    public static func next(
        _ apps: [TrackedApp], settings: AutoQuitSettings, now: Date
    ) -> (app: TrackedApp, secondsLeft: Int)? {
        var first: (app: TrackedApp, secondsLeft: Int)?
        for app in apps {
            guard case .counting(let seconds) = standing(of: app, settings: settings, now: now) else { continue }
            if first == nil || seconds < first!.secondsLeft { first = (app, seconds) }
        }
        return first
    }

    /// "15m", "8h" or "2d" as minutes. Nil when the text is not a time on the list of steps.
    public static func parseStep(_ text: String) -> Int? {
        let trimmed = text.lowercased().filter { !$0.isWhitespace }
        guard let unit = trimmed.last, let number = Int(trimmed.dropLast()), number > 0 else { return nil }
        let minutes: Int
        switch unit {
        case "m": minutes = number
        case "h": minutes = number * 60
        case "d": minutes = number * 1440
        default: return nil
        }
        return steps.contains(minutes) ? minutes : nil
    }

    /// 480 as "8h", 15 as "15m".
    public static func formatStep(_ minutes: Int) -> String {
        formatMinutes(minutes)
    }

    public static var stepList: String {
        steps.map(formatStep).joined(separator: ", ")
    }

    /// Seconds left as "7h 42m", "12m" or "under 1m".
    public static func formatTimeLeft(_ seconds: Int) -> String {
        seconds < 60 ? "under 1m" : formatMinutes(seconds / 60)
    }
}

/// The folder where the settings and the agent's state live. The app and the command both read it.
public struct AutoQuitStore: Sendable {
    public var directory: URL

    public init(directory: URL = AutoQuitStore.defaultDirectory) {
        self.directory = directory
    }

    public static var defaultDirectory: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/Swab", isDirectory: true)
    }

    public var settingsURL: URL { directory.appendingPathComponent("auto-quit.json") }
    public var stateURL: URL { directory.appendingPathComponent("auto-quit-state.json") }

    /// A missing or unreadable file gives the defaults.
    public func loadSettings() -> AutoQuitSettings {
        load(AutoQuitSettings.self, from: settingsURL) ?? AutoQuitSettings()
    }

    public func save(_ settings: AutoQuitSettings) throws {
        try write(settings, to: settingsURL)
    }

    public func loadState() -> AutoQuitState? {
        load(AutoQuitState.self, from: stateURL)
    }

    public func save(_ state: AutoQuitState) throws {
        try write(state, to: stateURL)
    }

    /// Reads the settings, applies the change and writes them back.
    @discardableResult
    public func update(now: Date = Date(), _ change: (inout AutoQuitSettings) -> Void) throws -> AutoQuitSettings {
        var settings = loadSettings()
        change(&settings)
        settings.dropExpiredResets(now: now)
        try save(settings)
        return settings
    }

    public func settingsModified() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: settingsURL.path))?[.modificationDate] as? Date
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
