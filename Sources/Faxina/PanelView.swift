import AppKit
import FaxinaCore
import SwiftUI


struct PanelView: View {
    @Bindable var model: AppModel
    @AppStorage("selectedMetric") private var metric: Metric = .cpu
    @AppStorage("targetsExpanded") private var targetsExpanded = false
    @AppStorage("processesExpanded") private var processesExpanded = true
    @State private var confirmingClean = false

    var body: some View {
        // MenuBarExtra dimensiona a janela pelo tamanho intrínseco da view.
        // Por isso o painel NÃO fica dentro de um ScrollView (que não tem altura intrínseca
        // e já fez a janela abrir com altura zero). Só a lista "O que limpar" rola,
        // dentro de uma área com altura explícita.
        VStack(alignment: .leading, spacing: 10) {
            header
            metrics
            detail
            actions
            status
            targets
            processes
        }
        .padding(14)
        .frame(width: 350)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            model.tick()
            if model.sizes.isEmpty { model.scan() }
        }
        .onDisappear { confirmingClean = false }
    }

    // MARK: Cabeçalho

    private var header: some View {
        HStack(spacing: 8) {
            Text("Faxina").font(.headline)
            healthBadge
            Spacer()
            Menu {
                Toggle("Mostrar % da RAM na barra", isOn: $model.showPercent)
                Toggle("Mostrar % da CPU na barra", isOn: $model.showCPU)
                Toggle("Avisar se a memória ou o disco ficarem críticos", isOn: $model.notifyAlerts)
                Toggle("Abrir ao iniciar o Mac", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                Divider()
                Button("Sair do Faxina") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 24)
            .help("Opções")
            .accessibilityLabel("Opções")
        }
    }

    @ViewBuilder
    private var healthBadge: some View {
        if model.memory.pressure == .critical {
            badge("Memória crítica", "exclamationmark.triangle.fill", .red)
        } else if model.disk.free < AppModel.lowDisk {
            badge("Pouco espaço em disco", "exclamationmark.triangle.fill", .red)
        } else if model.memory.pressure == .warning {
            badge("Memória sob pressão", "exclamationmark.circle.fill", .orange)
        } else {
            Label("Tudo em ordem", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func badge(_ text: String, _ symbol: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
    }

    // MARK: Métricas

    private var shownMetric: Metric {
        metric == .battery && model.battery == nil ? .cpu : metric
    }

    private var metrics: some View {
        HStack(spacing: 6) {
            MetricTile(title: "CPU", value: formatPercent(model.cpu.used), fraction: model.cpu.used,
                       tint: cpuTint, selected: shownMetric == .cpu) { metric = .cpu }
            MetricTile(title: "Memória", value: formatPercent(model.memory.usedFraction),
                       fraction: model.memory.usedFraction,
                       tint: memoryTint, selected: shownMetric == .memory) { metric = .memory }
            MetricTile(title: "Disco", value: formatPercent(model.disk.usedFraction),
                       fraction: model.disk.usedFraction,
                       tint: diskTint, selected: shownMetric == .disk) { metric = .disk }
            if let battery = model.battery {
                MetricTile(title: "Bateria", value: "\(battery.percent)%",
                           fraction: Double(battery.percent) / 100,
                           tint: batteryTint(battery), selected: shownMetric == .battery) { metric = .battery }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch shownMetric {
        case .cpu:
            MetricDetail(
                title: "CPU", symbol: "cpu", primary: formatPercent(model.cpu.used),
                secondary: "Usuário \(formatPercent(model.cpu.user)) · sistema \(formatPercent(model.cpu.system)) · \(model.cpu.cores) núcleos"
            ) { history(model.cpuHistory, tint: cpuTint) }
        case .memory:
            MetricDetail(
                title: "Memória", symbol: "memorychip",
                primary: "\(formatBytes(model.memory.used)) de \(formatBytes(model.memory.total))",
                secondary: "Pressão \(model.memory.pressure.label) · swap \(formatBytes(model.memory.swapUsed)) · cache \(formatBytes(model.memory.cached))"
            ) { history(model.memoryHistory, tint: memoryTint) }
        case .disk:
            MetricDetail(
                title: "Disco", symbol: "internaldrive",
                primary: "\(formatBytes(model.disk.free)) livres",
                secondary: "\(formatPercent(model.disk.usedFraction)) em uso de \(formatBytes(model.disk.total))"
            ) { CapacityBar(fraction: model.disk.usedFraction, tint: diskTint) }
        case .battery:
            if let battery = model.battery {
                MetricDetail(
                    title: "Bateria", symbol: batterySymbol(battery),
                    primary: "\(battery.percent)%", secondary: batteryDetail(battery)
                ) { CapacityBar(fraction: Double(battery.percent) / 100, tint: batteryTint(battery)) }
            }
        }
    }

    @ViewBuilder
    private func history(_ values: [Double], tint: Color) -> some View {
        if values.count > 1 {
            Sparkline(values: values, tint: tint)
        } else {
            Text("Coletando leituras…")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Ações

    private var selectedTargets: [CleanTarget] {
        Catalog.targets.filter { model.enabled.contains($0.id) }
    }

    @ViewBuilder
    private var actions: some View {
        if confirmingClean {
            cleanConfirmation
        } else {
            HStack(spacing: 8) {
                Button { confirmingClean = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        // O título nunca trunca; quem cede espaço é o total.
                        Text("Limpeza rápida")
                            .lineLimit(1)
                            .fixedSize()
                            .layoutPriority(2)
                        Spacer(minLength: 0)
                        Group {
                            if model.scanning {
                                Text("medindo…")
                            } else if !selectedTargets.isEmpty {
                                Text(formatBytes(model.selectedSize)).monospacedDigit()
                            }
                        }
                        .font(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .opacity(0.75)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedTargets.isEmpty)
                .help(selectedTargets.isEmpty
                      ? "Marque pelo menos uma categoria em “O que limpar”"
                      : "Apaga as categorias marcadas em “O que limpar” (pede confirmação)")

                Button { model.freeMemory() } label: {
                    Text("Liberar RAM").lineLimit(1).fixedSize()
                }
                .buttonStyle(.bordered)
                .fixedSize()
                .help("Roda o purge (pede senha de administrador) para tirar o cache de arquivos da RAM. Não apaga nada.")
            }
            .controlSize(.large)
            .disabled(model.busy != nil)
        }
    }

    /// Confirmação explícita antes de apagar: mostra o total e as categorias.
    private var cleanConfirmation: some View {
        let selected = selectedTargets
        let unmeasured = selected.filter { model.sizes.keys.contains($0.id) && (model.sizes[$0.id] ?? nil) == nil }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "trash.fill")
                    .foregroundStyle(.red)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(confirmationTitle(selected.count))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(selected.map(\.title).joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                    if !unmeasured.isEmpty {
                        Text("O total não inclui: \(unmeasured.map(\.title).joined(separator: ", ")).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Text("Não dá para desfazer.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { confirmingClean = false }
                    .keyboardShortcut(.cancelAction)
                Button("Apagar agora") {
                    confirmingClean = false
                    model.quickClean()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selected.isEmpty || model.busy != nil)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.red.opacity(0.3)))
    }

    private func confirmationTitle(_ count: Int) -> String {
        let categories = count == 1 ? "1 categoria" : "\(count) categorias"
        if model.scanning { return "Apagar \(categories)? Ainda medindo o tamanho." }
        return "Apagar \(formatBytes(model.selectedSize)) de \(categories)?"
    }

    @ViewBuilder
    private var status: some View {
        if let busy = model.busy {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(busy).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        } else if let result = model.lastResult {
            let done = result.hasPrefix("Apagados") || result.hasPrefix("Cache de arquivos")
            Label(result, systemImage: done ? "checkmark.circle.fill" : "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: O que limpar

    private var targets: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "O que limpar", expanded: $targetsExpanded) {
                if model.scanning {
                    ProgressView().controlSize(.mini)
                    Text("Medindo…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(targetsSummary)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button { model.scan() } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Medir de novo")
                    .accessibilityLabel("Medir de novo")
                }
            }
            if targetsExpanded {
                // Única área que rola. Altura explícita e finita: sem ela o painel colapsa.
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Catalog.targets) { target in
                            TargetRow(
                                target: target,
                                size: model.sizes[target.id] ?? nil,
                                measured: model.sizes.keys.contains(target.id),
                                scanning: model.scanning,
                                isOn: Binding(
                                    get: { model.enabled.contains(target.id) },
                                    set: { model.setEnabled(target.id, $0) }))
                        }
                    }
                    .padding(4)
                }
                .frame(height: targetsListHeight)
                .groupedBox()
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var targetsSummary: String {
        let count = selectedTargets.count
        guard count > 0 else { return "Nada marcado" }
        return "\(count) de \(Catalog.targets.count) · \(formatBytes(model.selectedSize))"
    }

    /// ~5 linhas; encolhe em telas baixas para o painel inteiro caber sem rolar.
    /// O resto do painel ocupa até ~650 pt (com a confirmação de limpeza aberta).
    private var targetsListHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(110, min(182, screen - 680))
    }

    // MARK: Processos

    private var processes: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Processos", expanded: $processesExpanded) {
                if processesExpanded {
                    Picker("Ordenar por", selection: $model.processSort) {
                        Text("Memória").tag(ProcessSort.memory)
                        Text("CPU").tag(ProcessSort.cpu)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .controlSize(.small)
                    .help("Ordenar por quem usa mais memória ou mais CPU")
                }
            }
            if processesExpanded {
                VStack(spacing: 0) {
                    if model.groups.isEmpty {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Lendo processos…")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                    } else {
                        ForEach(model.groups) { group in
                            ProcessRow(group: group, sort: model.processSort) { model.terminate(group) }
                        }
                    }
                }
                .padding(4)
                .groupedBox()
            }
        }
    }

    // MARK: Cores e textos

    private var memoryTint: Color {
        switch model.memory.pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private var cpuTint: Color {
        model.cpu.used > 0.9 ? .red : model.cpu.used > 0.7 ? .orange : .accentColor
    }

    private var diskTint: Color {
        model.disk.free < AppModel.lowDisk ? .red : model.disk.usedFraction > 0.85 ? .orange : .accentColor
    }

    private func batterySymbol(_ b: BatterySnapshot) -> String {
        if b.charging { return "battery.100percent.bolt" }
        switch b.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private func batteryTint(_ b: BatterySnapshot) -> Color {
        if b.charging || b.pluggedIn { return .green }
        return b.percent <= 10 ? .red : b.percent <= 20 ? .orange : .green
    }

    private func batteryDetail(_ b: BatterySnapshot) -> String {
        func time(_ minutes: Int) -> String { "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min" }
        if b.charging {
            return b.minutesLeft.map { "Carregando · faltam \(time($0))" } ?? "Carregando"
        }
        if b.pluggedIn { return "Na tomada, carga completa" }
        return b.minutesLeft.map { "Na bateria · restam \(time($0))" } ?? "Na bateria"
    }
}
