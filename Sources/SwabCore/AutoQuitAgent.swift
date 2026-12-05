#if canImport(AppKit)
import AppKit
import ApplicationServices

/// Watches the running apps and asks the ones that are due to quit.
///
/// Apps are always quit the polite way, with the same request macOS sends for
/// Command-Q. An app with unsaved changes shows its own save prompt and stays
/// open until that is answered. Nothing here force-quits.
@MainActor
public final class AutoQuitAgent {
    public enum Reason: Sendable { case idle, lastWindow }

    public private(set) var settings: AutoQuitSettings
    public private(set) var apps: [TrackedApp] = []
    public private(set) var accessibilityGranted = AXIsProcessTrusted()

    /// Called after the settings or the list of apps change.
    public var onChange: (() -> Void)?
    /// Called with the name of an app that was just asked to quit.
    public var onQuit: ((String, Reason) -> Void)?

    private let store: AutoQuitStore
    private var settingsStamp: Date?
    private var lastUsed: [pid_t: Date] = [:]
    private var lastState: AutoQuitState?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let windows = WindowWatcher()

    public init(store: AutoQuitStore = AutoQuitStore()) {
        self.store = store
        settings = store.loadSettings()
        settingsStamp = store.settingsModified()
    }

    public func start() {
        guard timer == nil else { return }

        // Timers survive a restart of Swab as long as the app is still the same process.
        for app in store.loadState()?.apps ?? [] {
            let running = NSRunningApplication(processIdentifier: app.pid)
            if running?.bundleIdentifier == app.bundleID { lastUsed[app.pid] = app.lastUsed }
        }

        let center = NSWorkspace.shared.notificationCenter
        let touch: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
        ]
        for name in touch {
            observe(center, name) { agent, app in
                if let app { agent.lastUsed[app.processIdentifier] = Date() }
                agent.refresh()
            }
        }
        observe(center, NSWorkspace.didTerminateApplicationNotification) { agent, app in
            if let app { agent.lastUsed[app.processIdentifier] = nil }
            agent.refresh()
        }
        // Windows on another desktop only show up once that desktop is in front.
        observe(center, NSWorkspace.activeSpaceDidChangeNotification) { agent, _ in
            agent.windows.rescan()
        }

        windows.onLastWindowClosed = { [weak self] pid in self?.lastWindowClosed(pid) }

        let timer = Timer(timeInterval: AutoQuit.stateInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    /// Removes the state file, so `swab autoquit` stops showing timers nobody is running.
    public func stop() {
        timer?.invalidate()
        timer = nil
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
        windows.sync([])
        try? FileManager.default.removeItem(at: store.stateURL)
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name,
        _ handler: @escaping @MainActor (AutoQuitAgent, NSRunningApplication?) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self, app)
            }
        }
        observers.append(token)
    }

    // MARK: Settings

    /// Changes the settings on disk, where `swab autoquit` reads and writes them too.
    public func update(_ change: (inout AutoQuitSettings) -> Void) {
        if let saved = try? store.update(change) {
            settings = saved
        } else {
            change(&settings)
        }
        settingsStamp = store.settingsModified()
        refresh()
    }

    public func restartTimer(for bundleID: String) {
        update { $0.timerResets[bundleID] = Date() }
    }

    /// Shows the macOS prompt that sends the user to the Accessibility list in System Settings.
    public func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(options)
    }

    // MARK: Watching

    public func tick() {
        let stamp = store.settingsModified()
        if stamp != settingsStamp {
            settings = store.loadSettings()
            settingsStamp = stamp
        }
        accessibilityGranted = AXIsProcessTrusted()
        refresh()
        quitIdleApps()
    }

    /// Rebuilds the list of apps and brings the window watcher and the state file up to date.
    private func refresh() {
        let now = Date()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var seen: Set<String> = []
        var list: [TrackedApp] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular, !app.isTerminated,
                  let bundleID = app.bundleIdentifier, !AutoQuit.isProtected(bundleID),
                  seen.insert(bundleID).inserted else { continue }
            let pid = app.processIdentifier
            let used = lastUsed[pid] ?? now
            lastUsed[pid] = used
            list.append(TrackedApp(
                bundleID: bundleID, name: app.localizedName ?? bundleID, pid: pid,
                lastUsed: used, active: pid == front))
        }
        list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let running = Set(list.map(\.pid))
        lastUsed = lastUsed.filter { running.contains($0.key) }
        apps = list

        if settings.lastWindowQuit && accessibilityGranted {
            windows.sync(Set(list.filter { !settings.excludesFromLastWindowQuit($0.bundleID) }.map(\.pid)))
        } else {
            windows.sync([])
        }

        let state = AutoQuitState(
            updatedAt: now, agentPID: getpid(), accessibilityGranted: accessibilityGranted, apps: list)
        if state.apps != lastState?.apps || state.accessibilityGranted != lastState?.accessibilityGranted {
            try? store.save(state)
            lastState = state
        }
        onChange?()
    }

    private func quitIdleApps() {
        let now = Date()
        for app in AutoQuit.due(apps, settings: settings, now: now) {
            guard askToQuit(app.pid) else { continue }
            // An app that stays open, say to ask about unsaved changes, gets a full new period.
            lastUsed[app.pid] = now
            onQuit?(app.name, .idle)
        }
    }

    private func lastWindowClosed(_ pid: pid_t) {
        guard settings.lastWindowQuit,
              let app = apps.first(where: { $0.pid == pid }),
              !settings.excludesFromLastWindowQuit(app.bundleID),
              askToQuit(pid) else { return }
        onQuit?(app.name, .lastWindow)
    }

    /// The polite request, the same one Command-Q sends. Never a force quit.
    private func askToQuit(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular,
              let bundleID = app.bundleIdentifier, !AutoQuit.isProtected(bundleID) else { return false }
        return app.terminate()
    }
}

// MARK: - Windows

/// Tells when an app closes its last window, using the Accessibility API.
///
/// The API only lists the windows on the desktop in front, so the watcher keeps
/// every window it has seen and takes one off the list when macOS reports it
/// destroyed. An app is reported once that list is empty.
@MainActor
final class WindowWatcher {
    var onLastWindowClosed: ((pid_t) -> Void)?

    private final class Watch {
        let pid: pid_t
        let element: AXUIElement
        var observer: AXObserver?
        var listening = false
        var windows: [AXUIElement] = []
        var hadWindow = false
        var check: DispatchWorkItem?

        init(pid: pid_t) {
            self.pid = pid
            element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.5)
        }
    }

    private var watched: [pid_t: Watch] = [:]

    /// Watches exactly these apps, and looks for windows that appeared since the last call.
    func sync(_ pids: Set<pid_t>) {
        for pid in watched.keys where !pids.contains(pid) { unwatch(pid) }
        for pid in pids where watched[pid] == nil { watched[pid] = Watch(pid: pid) }
        rescan()
    }

    func rescan() {
        for watch in watched.values {
            listen(watch)
            scan(watch)
        }
    }

    private func unwatch(_ pid: pid_t) {
        guard let watch = watched.removeValue(forKey: pid) else { return }
        watch.check?.cancel()
        if let observer = watch.observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }

    /// An app that is still starting can refuse the observer, so this is tried again on every scan.
    private func listen(_ watch: Watch) {
        guard !watch.listening else { return }
        if watch.observer == nil {
            var observer: AXObserver?
            guard AXObserverCreate(watch.pid, windowEvent, &observer) == .success, let observer else { return }
            watch.observer = observer
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        guard let observer = watch.observer else { return }
        let result = AXObserverAddNotification(observer, watch.element, "AXWindowCreated" as CFString, refcon)
        watch.listening = result == .success || result == .notificationAlreadyRegistered
    }

    private var refcon: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    /// Adds the windows the app lists now to the ones already known.
    private func scan(_ watch: Watch) {
        guard let listed = attribute(watch.element, "AXWindows", as: [AXUIElement].self) else { return }
        for window in listed where !watch.windows.contains(where: { CFEqual($0, window) }) {
            guard let subrole = attribute(window, "AXSubrole", as: String.self),
                  subrole == "AXStandardWindow" || subrole == "AXDialog" else { continue }
            watch.windows.append(window)
            if let observer = watch.observer {
                AXObserverAddNotification(observer, window, "AXUIElementDestroyed" as CFString, refcon)
            }
        }
        if !watch.windows.isEmpty { watch.hadWindow = true }
    }

    fileprivate func handle(_ notification: String, from element: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, let watch = watched[pid] else { return }
        if notification == "AXUIElementDestroyed" {
            watch.windows.removeAll { CFEqual($0, element) }
        } else {
            scan(watch)
        }
        // Wait a moment before deciding: an app often opens a new window right after closing one.
        watch.check?.cancel()
        let check = DispatchWorkItem { [weak self, weak watch] in
            MainActor.assumeIsolated {
                guard let self, let watch else { return }
                self.check(watch)
            }
        }
        watch.check = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: check)
    }

    private func check(_ watch: Watch) {
        guard watched[watch.pid] === watch else { return }
        scan(watch)
        watch.windows.removeAll { isGone($0) }
        guard watch.windows.isEmpty, watch.hadWindow else { return }
        // Reported once. The app has to show a window again before it can be reported again.
        watch.hadWindow = false
        onLastWindowClosed?(watch.pid)
    }

    /// True only when macOS says the window no longer exists. Any other answer keeps it.
    private func isGone(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, "AXRole" as CFString, &value) == .invalidUIElement
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String, as type: T.Type) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }
}

/// The Accessibility API calls back on the main run loop, where the observer's source was added.
private func windowEvent(
    _ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let name = notification as String
    MainActor.assumeIsolated {
        Unmanaged<WindowWatcher>.fromOpaque(refcon).takeUnretainedValue().handle(name, from: element)
    }
}

// MARK: - Finding apps

/// Turns what someone typed, a name or a bundle id, into an app.
public enum AppLookup {
    public static func find(_ query: String) -> AppIdentity? {
        func same(_ text: String?) -> Bool { text?.caseInsensitiveCompare(query) == .orderedSame }

        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundleID = app.bundleIdentifier else { continue }
            if same(bundleID) || same(app.localizedName) {
                return AppIdentity(bundleID: bundleID, name: app.localizedName ?? bundleID)
            }
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: query),
           let identity = identity(at: url) {
            return identity
        }
        let folders = [
            "/Applications", "/System/Applications", "/Applications/Utilities",
            "/System/Applications/Utilities", NSHomeDirectory() + "/Applications",
        ]
        for folder in folders {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for file in names where file.hasSuffix(".app") && same(String(file.dropLast(4))) {
                if let identity = identity(at: URL(fileURLWithPath: "\(folder)/\(file)")) { return identity }
            }
        }
        return nil
    }

    /// The app's name as Finder shows it, or nil when the app is not installed.
    public static func name(for bundleID: String) -> String? {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            return running.localizedName
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).flatMap(identity)?.name
    }

    private static func identity(at url: URL) -> AppIdentity? {
        guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return nil }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        return AppIdentity(bundleID: bundleID, name: name)
    }
}
#endif
