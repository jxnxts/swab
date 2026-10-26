import AppKit
import SwiftUI

struct PanelView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            MeterCard(
                title: "Memória", symbol: "memorychip",
                fraction: model.memory.usedFraction, tint: memoryTint,
                primary: "\(formatBytes(model.memory.used)) de \(formatBytes(model.memory.total))",
                secondary: "Pressão \(model.memory.pressure.label) · swap \(formatBytes(model.memory.swapUsed)) · cache \(formatBytes(model.memory.cached))")
            MeterCard(
                title: "Disco", symbol: "internaldrive",
                fraction: model.disk.usedFraction, tint: diskTint,
                primary: "\(formatBytes(model.disk.free)) livres",
                secondary: "de \(formatBytes(model.disk.total))")

            actions
            status

            Divider()
            targets

            Divider()
            processes
        }
        .padding(14)
        .frame(width: 350)
        .onAppear {
            model.tick()
            if model.sizes.isEmpty { model.scan() }
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Text("Faxina").font(.headline)
            Spacer()
            Menu {
                Toggle("Mostrar % da RAM na barra", isOn: $model.showPercent)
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
            .fixedSize()
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button { model.quickClean() } label: {
                Label("Limpeza rápida", systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button { model.freeMemory() } label: {
                Label("Liberar RAM", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .help("Roda o purge (pede senha de administrador) para tirar o cache de arquivos da RAM")
        }
        .controlSize(.large)
        .disabled(model.busy != nil)
    }

    @ViewBuilder
    private var status: some View {
        if let busy = model.busy {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(busy)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if let result = model.lastResult {
            Label(result, systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionTitle("O que limpar")
                Spacer()
                if model.scanning {
                    ProgressView().controlSize(.mini)
                } else {
                    Text(formatBytes(model.selectedSize))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                    Button { model.scan() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .help("Medir de novo")
                }
            }
            ForEach(Catalog.targets) { target in
                TargetRow(
                    target: target,
                    size: model.sizes[target.id],
                    measured: model.sizes.keys.contains(target.id),
                    isOn: Binding(
                        get: { model.enabled.contains(target.id) },
                        set: { model.setEnabled(target.id, $0) }))
            }
        }
    }

    private var processes: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("Quem está usando a memória")
            ForEach(model.groups) { group in
                ProcessRow(group: group) { model.terminate(group) }
            }
        }
    }

    private var memoryTint: Color {
        switch model.memory.pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    private var diskTint: Color {
        model.disk.free < AppModel.lowDisk ? .red : model.disk.usedFraction > 0.85 ? .orange : .blue
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

private struct MeterCard: View {
    let title: String
    let symbol: String
    let fraction: Double
    let tint: Color
    let primary: String
    let secondary: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: symbol).font(.subheadline.weight(.medium))
                Spacer()
                Text(primary).font(.subheadline).monospacedDigit()
            }
            ProgressView(value: fraction).tint(tint)
            Text(secondary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct TargetRow: View {
    let target: CleanTarget
    let size: Int64?
    let measured: Bool
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Toggle("", isOn: $isOn).toggleStyle(.checkbox).labelsHidden()
            Image(systemName: target.symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(target.title)
                Text(target.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(sizeText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }

    private var sizeText: String {
        guard measured else { return "…" }
        guard let size else { return target.id == "docker" ? "parado" : "—" }
        return formatBytes(size)
    }
}

private struct ProcessRow: View {
    let group: ProcessGroup
    let onQuit: () -> Void
    @State private var confirming = false

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 18, height: 18)
            Text(group.name).lineLimit(1)
            if group.pids.count > 1 {
                Text("×\(group.pids.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(formatBytes(group.bytes))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if confirming {
                Button("Fechar") { confirming = false; onQuit() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
            } else {
                Button {
                    confirming = true
                    Task {
                        try? await Task.sleep(for: .seconds(4))
                        confirming = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Fechar \(group.name)")
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let path = group.appPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
        } else {
            Image(systemName: group.id == "vm" ? "cube.transparent" : "terminal")
                .foregroundStyle(.secondary)
        }
    }
}
