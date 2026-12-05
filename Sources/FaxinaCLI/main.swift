import Foundation
import FaxinaCore

// MARK: - Entry

let args = Array(CommandLine.arguments.dropFirst())
do {
    try run(args)
} catch let error as CLIError {
    if !error.message.isEmpty {
        FileHandle.standardError.write(Data((error.message + "\n").utf8))
    }
    if error.printUsage {
        FileHandle.standardError.write(Data(("\n" + usageText()).utf8))
    }
    exit(error.status)
} catch {
    FileHandle.standardError.write(Data(("erro: \(error.localizedDescription)\n").utf8))
    exit(1)
}

// MARK: - Errors

struct CLIError: Error {
    var message: String
    var status: Int32
    var printUsage = false

    static func usage(_ message: String) -> CLIError {
        CLIError(message: message, status: 2, printUsage: true)
    }

    static func fail(_ message: String) -> CLIError {
        CLIError(message: message, status: 1)
    }
}

// MARK: - Parsing

struct Options {
    var json = false
    var command: String?
    var positional: [String] = []
    var flags: [String: String] = [:]
    var switches: Set<String> = []
}

func run(_ raw: [String]) throws {
    let opts = try parse(raw)

    if opts.switches.contains("version") || opts.command == "version" {
        if opts.json {
            try printJSON(["name": FaxinaInfo.name, "version": FaxinaInfo.version])
        } else {
            print("\(FaxinaInfo.name) \(FaxinaInfo.version)")
        }
        return
    }

    if opts.switches.contains("help") || opts.command == "help" || opts.command == nil {
        print(usageText(), terminator: "")
        return
    }

    switch opts.command {
    case "status":
        try cmdStatus(opts)
    case "top":
        try cmdTop(opts)
    case "clean":
        try cmdClean(opts)
    case "ram":
        try cmdRam(opts)
    default:
        throw CLIError.usage("comando desconhecido: \(opts.command ?? "")")
    }
}

func parse(_ raw: [String]) throws -> Options {
    var opts = Options()
    var i = 0
    let valued = Set(["sort", "n", "only"])

    while i < raw.count {
        let token = raw[i]
        if token == "--" {
            opts.positional.append(contentsOf: raw[(i + 1)...])
            break
        }
        if token == "--json" || token == "-j" {
            opts.json = true
            i += 1
            continue
        }
        if token == "--help" || token == "-h" {
            opts.switches.insert("help")
            i += 1
            continue
        }
        if token == "--version" || token == "-V" {
            opts.switches.insert("version")
            i += 1
            continue
        }
        if token.hasPrefix("--") {
            let body = String(token.dropFirst(2))
            let name: String
            let inline: String?
            if let eq = body.firstIndex(of: "=") {
                name = String(body[..<eq])
                inline = String(body[body.index(after: eq)...])
            } else {
                name = body
                inline = nil
            }
            if valued.contains(name) {
                if let inline {
                    opts.flags[name] = inline
                } else {
                    guard i + 1 < raw.count, !raw[i + 1].hasPrefix("-") else {
                        throw CLIError.usage("faltou valor para --\(name)")
                    }
                    i += 1
                    opts.flags[name] = raw[i]
                }
            } else {
                opts.switches.insert(name)
            }
            i += 1
            continue
        }
        if token.hasPrefix("-"), token.count == 2 {
            let name = String(token.dropFirst())
            if valued.contains(name) {
                guard i + 1 < raw.count, !raw[i + 1].hasPrefix("-") else {
                    throw CLIError.usage("faltou valor para -\(name)")
                }
                i += 1
                opts.flags[name] = raw[i]
            } else if name == "y" {
                opts.switches.insert("yes")
            } else {
                throw CLIError.usage("flag desconhecida: \(token)")
            }
            i += 1
            continue
        }
        if opts.command == nil {
            opts.command = token
        } else {
            opts.positional.append(token)
        }
        i += 1
    }
    return opts
}

func usageText() -> String {
    """
    \(FaxinaInfo.name) \(FaxinaInfo.version) — monitor e limpeza do Mac (as mesmas regras do app)

    Uso:
      faxina status [--json]
      faxina top [--sort mem|cpu] [-n N] [--json]
      faxina clean [--dry-run | --yes] [--all] [--only id,...] [--json]
      faxina ram [--json]
      faxina --help
      faxina --version

    Comandos:
      status    CPU, memória, disco e bateria
      top       Processos que mais usam memória ou CPU
      clean     Mostra o que seria apagado (padrão: --dry-run).
                Só apaga com --yes. Categorias iguais às do app.
      ram       Libera o cache de arquivos da RAM (pede a senha de
                administrador, como o botão do app)

    Opções:
      --json, -j     Saída em JSON, pensada para agentes
      --sort mem|cpu Ordenação do top (padrão: mem)
      -n N           Quantos processos listar (padrão: 10)
      --dry-run      Só mede e lista; não apaga nada
      --yes, -y      Executa a limpeza de verdade
      --all          Inclui as categorias desligadas por padrão
                     (downloads, lixeira, fila do macOS)
      --only id,...  Limita a estas categorias (ids abaixo)
      --help, -h     Esta ajuda
      --version, -V  Versão

    Categorias de limpeza (ids para --only):
      appCaches, dev, xcode, logs, docker, oldTools, claudeTemp
      desligadas por padrão: downloads, trash, systemQueue

    Segurança:
      Nunca apaga Documentos, Mesa, Downloads, iCloud, chaves,
      Application Support, .ssh, .aws, .claude ou .config.
      Sem --yes, nada é removido.

    """
}

// MARK: - JSON

func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(value)
    var output = data
    if output.last != 0x0A { output.append(0x0A) }
    FileHandle.standardOutput.write(output)
}

func percent(_ fraction: Double) -> Int {
    Int((min(max(fraction, 0), 1) * 100).rounded())
}

func formatMinutes(_ minutes: Int) -> String {
    let hours = minutes / 60
    let mins = minutes % 60
    if hours > 0 && mins > 0 { return "\(hours)h \(mins)min" }
    if hours > 0 { return "\(hours)h" }
    return "\(mins)min"
}

func pressureKey(_ pressure: MemoryPressure) -> String {
    switch pressure {
    case .normal: "normal"
    case .warning: "warning"
    case .critical: "critical"
    }
}


func pad(_ text: String, _ width: Int, right: Bool = false) -> String {
    let chars = Array(text)
    if chars.count == width { return text }
    if chars.count > width {
        if width <= 1 { return String(chars.prefix(width)) }
        return String(chars.prefix(width - 1)) + "…"
    }
    let fill = String(repeating: " ", count: width - chars.count)
    return right ? fill + text : text + fill
}

// MARK: - status

struct StatusDTO: Encodable {
    var version: String
    var cpu: CPUDTO
    var memory: MemoryDTO
    var disk: DiskDTO
    var battery: BatteryDTO?
    var sensors: SensorsDTO
}

struct CPUDTO: Encodable {
    var used: Double
    var user: Double
    var system: Double
    var cores: Int
    var usedPercent: Int
}

struct MemoryDTO: Encodable {
    var totalBytes: UInt64
    var usedBytes: UInt64
    var appBytes: UInt64
    var wiredBytes: UInt64
    var compressedBytes: UInt64
    var cachedBytes: UInt64
    var swapUsedBytes: UInt64
    var swapTotalBytes: UInt64
    var usedFraction: Double
    var usedPercent: Int
    var pressure: String
    var pressureLabel: String
}

struct DiskDTO: Encodable {
    var freeBytes: Int64
    var totalBytes: Int64
    var usedFraction: Double
    var usedPercent: Int
}

struct BatteryDTO: Encodable {
    var percent: Int
    var charging: Bool
    var pluggedIn: Bool
    var minutesLeft: Int?
}

struct SensorsDTO: Encodable {
    var cpu: CPUDTO
    var battery: BatteryDTO?
}

func collectCPU() -> CPUSnapshot {
    let sampler = CPUSampler()
    _ = sampler.sample()
    Thread.sleep(forTimeInterval: 0.4)
    return sampler.sample()
}

func memoryDTO(_ memory: MemorySnapshot) -> MemoryDTO {
    MemoryDTO(
        totalBytes: memory.total,
        usedBytes: memory.used,
        appBytes: memory.app,
        wiredBytes: memory.wired,
        compressedBytes: memory.compressed,
        cachedBytes: memory.cached,
        swapUsedBytes: memory.swapUsed,
        swapTotalBytes: memory.swapTotal,
        usedFraction: memory.usedFraction,
        usedPercent: percent(memory.usedFraction),
        pressure: pressureKey(memory.pressure),
        pressureLabel: memory.pressure.label)
}

func cpuDTO(_ cpu: CPUSnapshot) -> CPUDTO {
    CPUDTO(used: cpu.used, user: cpu.user, system: cpu.system, cores: cpu.cores, usedPercent: percent(cpu.used))
}

func diskDTO(_ disk: DiskSnapshot) -> DiskDTO {
    DiskDTO(freeBytes: disk.free, totalBytes: disk.total, usedFraction: disk.usedFraction, usedPercent: percent(disk.usedFraction))
}

func batteryDTO(_ battery: BatterySnapshot?) -> BatteryDTO? {
    battery.map { BatteryDTO(percent: $0.percent, charging: $0.charging, pluggedIn: $0.pluggedIn, minutesLeft: $0.minutesLeft) }
}

func collectStatus() -> StatusDTO {
    let cpu = collectCPU()
    let memory = SystemStats.memory()
    let disk = SystemStats.disk()
    let battery = Battery.read()
    let cpuR = cpuDTO(cpu)
    let batteryR = batteryDTO(battery)
    return StatusDTO(
        version: FaxinaInfo.version,
        cpu: cpuR,
        memory: memoryDTO(memory),
        disk: diskDTO(disk),
        battery: batteryR,
        sensors: SensorsDTO(cpu: cpuR, battery: batteryR))
}

func cmdStatus(_ opts: Options) throws {
    let report = collectStatus()
    if opts.json {
        try printJSON(report)
        return
    }

    var lines: [String] = []
    lines.append("CPU       \(percent(report.cpu.used))%  (usuário \(percent(report.cpu.user))%, sistema \(percent(report.cpu.system))%, \(report.cpu.cores) núcleos)")
    lines.append("Memória   \(formatBytes(report.memory.usedBytes)) / \(formatBytes(report.memory.totalBytes))  (\(report.memory.usedPercent)%)  pressão \(report.memory.pressureLabel)")
    lines.append("          app \(formatBytes(report.memory.appBytes)) · wired \(formatBytes(report.memory.wiredBytes)) · compactada \(formatBytes(report.memory.compressedBytes)) · cache \(formatBytes(report.memory.cachedBytes))")
    if report.memory.swapUsedBytes > 0 {
        lines.append("          swap \(formatBytes(report.memory.swapUsedBytes)) / \(formatBytes(report.memory.swapTotalBytes))")
    } else {
        lines.append("          swap 0 bytes")
    }
    lines.append("Disco     \(formatBytes(report.disk.freeBytes)) livres / \(formatBytes(report.disk.totalBytes))  (\(report.disk.usedPercent)% usado)")
    if let battery = report.battery {
        var extra: [String] = []
        if battery.charging { extra.append("carregando") }
        else if battery.pluggedIn { extra.append("na tomada") }
        else { extra.append("na bateria") }
        if let minutes = battery.minutesLeft {
            extra.append(battery.charging ? "\(formatMinutes(minutes)) até completar" : "\(formatMinutes(minutes)) restantes")
        }
        lines.append("Bateria   \(battery.percent)%  " + extra.joined(separator: "  ·  "))
    } else {
        lines.append("Bateria   — (sem bateria)")
    }
    print(lines.joined(separator: "\n"))
}

// MARK: - top

struct ProcessDTO: Encodable {
    var name: String
    var memoryBytes: UInt64
    var cpuPercent: Double
    var pids: Int
    var appPath: String?
}

struct TopDTO: Encodable {
    var sort: String
    var count: Int
    var processes: [ProcessDTO]
}

func cmdTop(_ opts: Options) throws {
    let sortFlag = opts.flags["sort"] ?? "mem"
    let sort: ProcessSort
    let sortName: String
    switch sortFlag.lowercased() {
    case "mem", "memory", "ram":
        sort = .memory
        sortName = "mem"
    case "cpu":
        sort = .cpu
        sortName = "cpu"
    default:
        throw CLIError.usage("use --sort mem ou --sort cpu")
    }

    let rawN = opts.flags["n"] ?? "10"
    guard let n = Int(rawN), n > 0, n <= 100 else {
        throw CLIError.usage("-n deve ser um número entre 1 e 100")
    }

    // A primeira leitura só serve de base para o cálculo de CPU.
    _ = ProcessMonitor.topGroups(limit: n, sortedBy: sort)
    Thread.sleep(forTimeInterval: 0.5)
    let groups = ProcessMonitor.topGroups(limit: n, sortedBy: sort)
    let processes = groups.map {
        ProcessDTO(name: $0.name, memoryBytes: $0.bytes, cpuPercent: $0.cpu, pids: $0.pids.count, appPath: $0.appPath)
    }
    let report = TopDTO(sort: sortName, count: processes.count, processes: processes)

    if opts.json {
        try printJSON(report)
        return
    }

    let header = sortName == "cpu" ? "CPU" : "MEMÓRIA"
    print("Top \(n) por \(header.lowercased())\n")
    print("\(pad("PROCESSO", 28)) \(pad("MEMÓRIA", 10, right: true)) \(pad("CPU", 10, right: true)) \(pad("PIDS", 6, right: true))")
    for item in processes {
        let cpu = String(format: "%.1f%%", item.cpuPercent)
        print("\(pad(item.name, 28)) \(pad(formatBytes(item.memoryBytes), 10, right: true)) \(pad(cpu, 10, right: true)) \(pad(String(item.pids), 6, right: true))")
    }
}

// MARK: - clean

struct CleanCategoryDTO: Encodable {
    var id: String
    var title: String
    var detail: String
    var defaultOn: Bool
    var selected: Bool
    var bytes: Int64?
    var unmeasured: String?
    var bytesLabel: String
}

struct CleanDTO: Encodable {
    var mode: String
    var selectedBytes: Int64
    var selectedBytesLabel: String
    var categories: [CleanCategoryDTO]
    var freedBytes: Int64?
    var diskGainedBytes: Int64?
    var message: String
}

func selectedTargets(_ opts: Options) throws -> [CleanTarget] {
    if let only = opts.flags["only"] {
        let ids = only.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !ids.isEmpty else { throw CLIError.usage("--only precisa de pelo menos um id") }
        let known = Dictionary(uniqueKeysWithValues: Catalog.targets.map { ($0.id, $0) })
        var selected: [CleanTarget] = []
        for id in ids {
            guard let target = known[id] else {
                let list = Catalog.targets.map(\.id).joined(separator: ", ")
                throw CLIError.usage("categoria desconhecida: \(id). ids: \(list)")
            }
            selected.append(target)
        }
        return selected
    }
    if opts.switches.contains("all") {
        return Catalog.targets
    }
    return Catalog.targets.filter(\.defaultOn)
}

func measure(_ target: CleanTarget) -> (bytes: Int64?, label: String) {
    if let size = Cleaner.size(of: target) {
        return (size, formatBytes(size))
    }
    return (nil, target.unmeasured)
}

func cmdClean(_ opts: Options) throws {
    let wantsYes = opts.switches.contains("yes")
    let wantsDry = opts.switches.contains("dry-run") || opts.switches.contains("dryrun")
    if wantsYes && wantsDry {
        throw CLIError.usage("use --dry-run ou --yes, não os dois")
    }
    let execute = wantsYes
    let selected = try selectedTargets(opts)
    let selectedIDs = Set(selected.map(\.id))

    var categories: [CleanCategoryDTO] = []
    var selectedBytes: Int64 = 0
    for target in Catalog.targets {
        let measured = measure(target)
        let isSelected = selectedIDs.contains(target.id)
        if isSelected, let bytes = measured.bytes {
            selectedBytes += bytes
        }
        categories.append(CleanCategoryDTO(
            id: target.id,
            title: target.title,
            detail: target.detail,
            defaultOn: target.defaultOn,
            selected: isSelected,
            bytes: measured.bytes,
            unmeasured: measured.bytes == nil ? target.unmeasured : nil,
            bytesLabel: measured.label))
    }

    if !execute {
        let message = "Nada foi apagado. Para limpar de verdade: faxina clean --yes"
        let report = CleanDTO(
            mode: "dry-run",
            selectedBytes: selectedBytes,
            selectedBytesLabel: formatBytes(selectedBytes),
            categories: categories,
            freedBytes: nil,
            diskGainedBytes: nil,
            message: message)
        if opts.json {
            try printJSON(report)
            return
        }
        print("Limpeza (simulação) — categorias selecionadas:\n")
        for item in categories where item.selected {
            print("  \(pad(item.title, 36)) \(pad(item.bytesLabel, 10, right: true))")
        }
        let skipped = categories.filter { !$0.selected }
        if !skipped.isEmpty {
            print("\nNão selecionadas:")
            for item in skipped {
                print("  \(pad(item.title, 36)) \(pad(item.bytesLabel, 10, right: true))")
            }
        }
        print("  " + String(repeating: "─", count: 48))
        print("  \(pad("Total estimado", 36)) \(pad(formatBytes(selectedBytes), 10, right: true))")
        print("\n\(message)")
        return
    }

    let diskBefore = SystemStats.disk().free
    var freed: Int64 = 0
    for target in selected {
        FileHandle.standardError.write(Data(("Limpando \(target.title.lowercased())…\n").utf8))
        freed += Cleaner.clean(target)
    }
    let diskAfter = SystemStats.disk().free
    let gained = max(0, diskAfter - diskBefore)
    let message = "Apagados \(formatBytes(freed)) · disco ganhou \(formatBytes(gained))"
    let report = CleanDTO(
        mode: "executed",
        selectedBytes: selectedBytes,
        selectedBytesLabel: formatBytes(selectedBytes),
        categories: categories,
        freedBytes: freed,
        diskGainedBytes: gained,
        message: message)
    if opts.json {
        try printJSON(report)
        return
    }
    print(message)
}

// MARK: - ram

struct RamDTO: Encodable {
    var ok: Bool
    var cachedBeforeBytes: UInt64
    var cachedAfterBytes: UInt64
    var freedBytes: UInt64
    var memory: MemoryDTO
    var message: String
}

func cmdRam(_ opts: Options) throws {
    let before = SystemStats.memory()
    let cachedBefore = before.cached
    let ok: Bool
    if geteuid() == 0 {
        ok = Shell.run("/usr/sbin/purge", []).status == 0
    } else {
        ok = MemoryTools.purge()
    }
    Thread.sleep(forTimeInterval: 1)
    let after = SystemStats.memory()
    let freed: UInt64 = cachedBefore > after.cached ? cachedBefore - after.cached : 0
    let message = ok
        ? "Cache de arquivos tirado da RAM: \(formatBytes(freed))"
        : "Liberação cancelada."
    let report = RamDTO(
        ok: ok,
        cachedBeforeBytes: cachedBefore,
        cachedAfterBytes: after.cached,
        freedBytes: freed,
        memory: memoryDTO(after),
        message: message)
    if opts.json {
        try printJSON(report)
    } else {
        print(message)
        print("Memória   \(formatBytes(after.used)) / \(formatBytes(after.total))  (\(percent(after.usedFraction))%)  pressão \(after.pressure.label)")
        print("          cache \(formatBytes(after.cached)) · swap \(formatBytes(after.swapUsed))")
    }
    if !ok { throw CLIError.fail("") }
}
