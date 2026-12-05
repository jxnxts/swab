import AppKit
import Foundation
import Observation
import ServiceManagement
import SwabCore

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var memory = SystemStats.memory()
    var disk = SystemStats.disk()
    var cpu = CPUSnapshot()
    var battery: BatterySnapshot? = Battery.read()
    var groups: [ProcessGroup] = []
    /// The last readings, one every 3 seconds for about 3 minutes, for the small charts.
    var cpuHistory: [Double] = []
    var memoryHistory: [Double] = []
    var processSort: ProcessSort = .memory {
        didSet { tick() }
    }
    /// A key with a nil value means "measured, but no size" (Docker stopped, root-only folder).
    var sizes: [String: Int64?] = [:]
    var scanning = false
    var busy: String?
    var lastResult: String?

    var enabled: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabled), forKey: "enabledTargets") }
    }
    var showPercent: Bool {
        didSet { UserDefaults.standard.set(showPercent, forKey: "showPercent") }
    }
    var showCPU: Bool {
        didSet { UserDefaults.standard.set(showCPU, forKey: "showCPU") }
    }
    var notifyAlerts: Bool {
        didSet {
            UserDefaults.standard.set(notifyAlerts, forKey: "notifyAlerts")
            if notifyAlerts { Alerts.requestPermission() }
        }
    }
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    /// The language of the panel. System follows the Mac.
    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            if language == .system {
                UserDefaults.standard.removeObject(forKey: L10n.defaultsKey)
            } else {
                UserDefaults.standard.set(language.rawValue, forKey: L10n.defaultsKey)
            }
            L10n.use(language)
            // Written in the language that was in use until now.
            lastResult = nil
        }
    }

    // Quit unused apps. The agent owns the truth, these mirror it so the panel redraws.
    @ObservationIgnored let autoQuit = AutoQuitAgent()
    var quitSettings = AutoQuitSettings()
    var quitApps: [TrackedApp] = []
    var accessibilityGranted = false

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let cpuSampler = CPUSampler()
    @ObservationIgnored private var alerted = false
    private static let historyLength = 60

    static let lowDisk: Int64 = 10_000_000_000

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.array(forKey: "enabledTargets") as? [String] {
            enabled = Set(saved)
        } else {
            enabled = Set(Catalog.targets.filter(\.defaultOn).map(\.id))
        }
        showPercent = defaults.bool(forKey: "showPercent")
        showCPU = defaults.bool(forKey: "showCPU")
        notifyAlerts = defaults.bool(forKey: "notifyAlerts")
        language = defaults.string(forKey: L10n.defaultsKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
        _ = cpuSampler.sample() // the first reading is only the baseline

        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()

        autoQuit.onChange = { [weak self] in self?.mirrorAutoQuit() }
        autoQuit.onQuit = { [weak self] name, reason in
            guard let self else { return }
            switch reason {
            case .idle:
                self.lastResult = L(
                    "Asked %@ to quit after %@ unused.", name, Wording.step(self.quitSettings.idleMinutes))
            case .lastWindow:
                self.lastResult = L("Asked %@ to quit after its last window closed.", name)
            }
        }
        autoQuit.start()
        mirrorAutoQuit()
    }

    // MARK: Status

    var needsAttention: Bool { memory.pressure == .critical || disk.free < Self.lowDisk }

    var menuSymbol: String {
        if needsAttention { return "exclamationmark.triangle.fill" }
        switch memory.usedFraction {
        case ..<0.34: return "gauge.with.dots.needle.0percent"
        case ..<0.5: return "gauge.with.dots.needle.33percent"
        case ..<0.67: return "gauge.with.dots.needle.50percent"
        case ..<0.85: return "gauge.with.dots.needle.67percent"
        default: return "gauge.with.dots.needle.100percent"
        }
    }

    /// The text next to the menu bar icon: "45%" for memory, "CPU 12%", or both.
    var menuText: String? {
        let ram = formatPercent(memory.usedFraction)
        let cpuText = formatPercent(cpu.used)
        switch (showPercent, showCPU) {
        case (true, true): return "RAM \(ram)  CPU \(cpuText)"
        case (true, false): return ram
        case (false, true): return "CPU \(cpuText)"
        default: return nil
        }
    }

    var selectedTargets: [CleanTarget] {
        Catalog.targets.filter { enabled.contains($0.id) }
    }

    var selectedSize: Int64 {
        selectedTargets.compactMap { sizes[$0.id] ?? nil }.reduce(0, +)
    }

    /// True when everything selected was measured and came out empty.
    var nothingToClean: Bool {
        !scanning && !selectedTargets.isEmpty && selectedTargets.allSatisfy { target in
            sizes.keys.contains(target.id) && (sizes[target.id] ?? nil) == 0
        }
    }

    func tick() {
        memory = SystemStats.memory()
        disk = SystemStats.disk()
        cpu = cpuSampler.sample()
        battery = Battery.read()
        cpuHistory = Self.appended(cpuHistory, cpu.used)
        memoryHistory = Self.appended(memoryHistory, memory.usedFraction)
        checkAlerts()
        let sort = processSort
        Task.detached(priority: .utility) {
            let groups = ProcessMonitor.topGroups(sortedBy: sort)
            await MainActor.run { self.groups = groups }
        }
    }

    private static func appended(_ values: [Double], _ value: Double) -> [Double] {
        var next = values + [value]
        if next.count > historyLength { next.removeFirst(next.count - historyLength) }
        return next
    }

    /// Notifies once when things turn critical, and again only after they went back to normal.
    private func checkAlerts() {
        guard notifyAlerts else { alerted = needsAttention; return }
        if needsAttention && !alerted {
            if memory.pressure == .critical {
                Alerts.send(
                    title: L("Memory pressure is critical"),
                    body: L("Open Swab to see what is using the memory."))
            } else {
                Alerts.send(
                    title: L("The disk is almost full"),
                    body: L("%@ left. Open Swab to clean up.", Wording.bytes(disk.free)))
            }
        }
        alerted = needsAttention
    }

    // MARK: Cleaning

    func setEnabled(_ id: String, _ on: Bool) {
        if on { enabled.insert(id) } else { enabled.remove(id) }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        Task.detached(priority: .utility) {
            for target in Catalog.targets {
                let size = Cleaner.size(of: target)
                await MainActor.run { _ = self.sizes.updateValue(size, forKey: target.id) }
            }
            await MainActor.run { self.scanning = false }
        }
    }

    func cleanUp() {
        guard busy == nil else { return }
        let selected = selectedTargets
        guard !selected.isEmpty else { return }
        let diskBefore = SystemStats.disk().free
        busy = L("Deleting…")
        lastResult = nil

        Task.detached(priority: .userInitiated) {
            var removed: Int64 = 0
            for target in selected {
                await MainActor.run { self.busy = L("Deleting %@…", L(target.title)) }
                removed += Cleaner.clean(target)
            }
            let diskAfter = SystemStats.disk().free
            let totalRemoved = removed
            await MainActor.run {
                self.busy = nil
                self.disk = SystemStats.disk()
                self.lastResult = diskAfter == diskBefore
                    ? L("Deleted %@.", Wording.bytes(totalRemoved))
                    : L("Deleted %@. Free disk space went from %@ to %@.",
                        Wording.bytes(totalRemoved), Wording.bytes(diskBefore), Wording.bytes(diskAfter))
                self.scan()
            }
        }
    }

    func freeMemory() {
        guard busy == nil else { return }
        let cachedBefore = memory.cached
        busy = L("Flushing the file cache…")
        lastResult = nil

        Task.detached(priority: .userInitiated) {
            let outcome = MemoryTools.purge()
            try? await Task.sleep(for: .seconds(1))
            let after = SystemStats.memory()
            await MainActor.run {
                self.busy = nil
                self.memory = after
                switch outcome {
                case .done:
                    let freed = cachedBefore > after.cached ? cachedBefore - after.cached : 0
                    self.lastResult = L("Flushed %@ of file cache from memory.", Wording.bytes(freed))
                case .cancelled:
                    self.lastResult = L("Cancelled. Nothing was changed.")
                case .failed:
                    self.lastResult = L("Memory was not freed. It needs an admin password.")
                }
            }
        }
    }

    func terminate(_ group: ProcessGroup) {
        ProcessMonitor.terminate(group)
        lastResult = L("Asked %@ to quit.", group.name)
        Task {
            try? await Task.sleep(for: .seconds(2))
            tick()
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            lastResult = L("Could not change the login item. %@", error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Quit unused apps

    private func mirrorAutoQuit() {
        if quitSettings != autoQuit.settings { quitSettings = autoQuit.settings }
        if quitApps != autoQuit.apps { quitApps = autoQuit.apps }
        if accessibilityGranted != autoQuit.accessibilityGranted { accessibilityGranted = autoQuit.accessibilityGranted }
    }

    func setIdleQuit(_ on: Bool) {
        autoQuit.update { $0.idleQuit = on }
    }

    func setIdleMinutes(_ minutes: Int) {
        autoQuit.update { $0.idleMinutes = minutes }
    }

    /// Turning this on is the moment to ask for Accessibility access, which counting windows needs.
    func setLastWindowQuit(_ on: Bool) {
        autoQuit.update { $0.lastWindowQuit = on }
        if on && !autoQuit.accessibilityGranted { autoQuit.requestAccessibility() }
    }

    func setExcluded(_ excluded: Bool, _ app: TrackedApp, lastWindow: Bool) {
        autoQuit.update { $0.setExcluded(excluded, app.bundleID, lastWindow: lastWindow) }
    }

    /// Keep open covers both rules, so one switch protects an app whatever is turned on.
    func setKeptOpen(_ kept: Bool, _ app: TrackedApp) {
        autoQuit.update { $0.setKeptOpen(kept, app.bundleID) }
    }

    func restartTimer(_ app: TrackedApp) {
        autoQuit.restartTimer(for: app.bundleID)
        lastResult = L("Restarted the timer of %@.", app.name)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
