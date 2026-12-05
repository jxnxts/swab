import Foundation
import FaxinaCore
import Observation
import ServiceManagement


@MainActor
@Observable
final class AppModel {
    var memory = SystemStats.memory()
    var disk = SystemStats.disk()
    var cpu = CPUSnapshot()
    var battery: BatterySnapshot? = Battery.read()
    var groups: [ProcessGroup] = []
    /// Últimas leituras (uma a cada 3 s, ~3 min) para os gráficos pequenos.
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

    private var timer: Timer?
    private let cpuSampler = CPUSampler()
    private var alerted = false
    private static let historyLength = 60

    static let lowDisk: Int64 = 10_000_000_000

    init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.array(forKey: "enabledTargets") as? [String] {
            enabled = Set(saved)
        } else {
            enabled = Set(Catalog.targets.filter(\.defaultOn).map(\.id))
        }
        showPercent = defaults.bool(forKey: "showPercent")
        showCPU = defaults.bool(forKey: "showCPU")
        notifyAlerts = defaults.bool(forKey: "notifyAlerts")
        _ = cpuSampler.sample() // primeira leitura só serve de base para a variação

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

    /// Texto ao lado do ícone na barra: "45%" (RAM), "CPU 12%" ou os dois.
    var menuText: String? {
        let ram = "\(Int(memory.usedFraction * 100))%"
        let cpuText = "\(Int(cpu.used * 100))%"
        switch (showPercent, showCPU) {
        case (true, true): return "RAM \(ram) · CPU \(cpuText)"
        case (true, false): return ram
        case (false, true): return "CPU \(cpuText)"
        default: return nil
        }
    }

    var selectedSize: Int64 {
        Catalog.targets.filter { enabled.contains($0.id) }.compactMap { sizes[$0.id] ?? nil }.reduce(0, +)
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

    /// Avisa uma vez quando passa a precisar de atenção; só de novo depois que voltar ao normal.
    private func checkAlerts() {
        guard notifyAlerts else { alerted = needsAttention; return }
        if needsAttention && !alerted {
            if memory.pressure == .critical {
                Alerts.send(title: "Memória crítica", body: "A pressão de memória está crítica. Abra o Faxina para ver quem está usando.")
            } else {
                Alerts.send(title: "Pouco espaço em disco", body: "Só restam \(formatBytes(disk.free)). Abra o Faxina para limpar.")
            }
        }
        alerted = needsAttention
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
                await MainActor.run { _ = self.sizes.updateValue(size, forKey: target.id) }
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
