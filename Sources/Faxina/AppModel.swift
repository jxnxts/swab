import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class AppModel {
    var memory = SystemStats.memory()
    var disk = SystemStats.disk()
    var groups: [ProcessGroup] = []
    var sizes: [String: Int64] = [:]
    var scanning = false
    var busy: String?
    var lastResult: String?

    var enabled: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabled), forKey: "enabledTargets") }
    }
    var showPercent: Bool {
        didSet { UserDefaults.standard.set(showPercent, forKey: "showPercent") }
    }
    var launchAtLogin = SMAppService.mainApp.status == .enabled

    private var timer: Timer?

    static let lowDisk: Int64 = 10_000_000_000

    init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.array(forKey: "enabledTargets") as? [String] {
            enabled = Set(saved)
        } else {
            enabled = Set(Catalog.targets.filter(\.defaultOn).map(\.id))
        }
        showPercent = defaults.bool(forKey: "showPercent")

        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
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

    var selectedSize: Int64 {
        Catalog.targets.filter { enabled.contains($0.id) }.compactMap { sizes[$0.id] }.reduce(0, +)
    }

    func tick() {
        memory = SystemStats.memory()
        disk = SystemStats.disk()
        Task.detached(priority: .utility) {
            let groups = ProcessMonitor.topGroups()
            await MainActor.run { self.groups = groups }
        }
    }

    // MARK: Actions

    func setEnabled(_ id: String, _ on: Bool) {
        if on { enabled.insert(id) } else { enabled.remove(id) }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        Task.detached(priority: .utility) {
            for target in Catalog.targets {
                let size = Cleaner.size(of: target)
                await MainActor.run { self.sizes[target.id] = size }
            }
            await MainActor.run { self.scanning = false }
        }
    }

    func quickClean() {
        guard busy == nil else { return }
        let selected = Catalog.targets.filter { enabled.contains($0.id) }
        guard !selected.isEmpty else {
            lastResult = "Nada marcado para limpar."
            return
        }
        let diskBefore = SystemStats.disk().free
        busy = "Limpando…"
        lastResult = nil

        Task.detached(priority: .userInitiated) {
            var removed: Int64 = 0
            for target in selected {
                await MainActor.run { self.busy = "Limpando \(target.title.lowercased())…" }
                removed += Cleaner.clean(target)
            }
            let diskAfter = SystemStats.disk().free
            let totalRemoved = removed
            await MainActor.run {
                self.busy = nil
                self.disk = SystemStats.disk()
                let gained = max(0, diskAfter - diskBefore)
                self.lastResult = "Apagados \(formatBytes(totalRemoved)) · disco ganhou \(formatBytes(gained))"
                self.scan()
            }
        }
    }

    func freeMemory() {
        guard busy == nil else { return }
        let cachedBefore = memory.cached
        busy = "Liberando memória…"
        lastResult = nil

        Task.detached(priority: .userInitiated) {
            let ok = MemoryTools.purge()
            try? await Task.sleep(for: .seconds(1))
            let after = SystemStats.memory()
            await MainActor.run {
                self.busy = nil
                self.memory = after
                if ok {
                    let freed = cachedBefore > after.cached ? cachedBefore - after.cached : 0
                    self.lastResult = "Cache de arquivos tirado da RAM: \(formatBytes(freed))"
                } else {
                    self.lastResult = "Liberação cancelada."
                }
            }
        }
    }

    func terminate(_ group: ProcessGroup) {
        ProcessMonitor.terminate(group)
        lastResult = "Pedi para \(group.name) fechar."
        Task {
            try? await Task.sleep(for: .seconds(2))
            tick()
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            lastResult = "Não consegui ajustar o login: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
