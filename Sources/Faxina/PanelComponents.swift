import AppKit
import FaxinaCore
import SwiftUI


// Peças visuais do painel. Só apresentação: nenhuma lê ou altera o sistema.

func formatPercent(_ fraction: Double) -> String {
    "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
}

/// Métrica em destaque no cartão de detalhe (lembrada entre aberturas).
enum Metric: String {
    case cpu, memory, disk, battery
}

/// Fundo que acende de leve quando o ponteiro passa por cima.
struct HoverHighlight: ViewModifier {
    var cornerRadius: CGFloat = 6
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(.quaternary.opacity(hovering ? 0.6 : 0), in: RoundedRectangle(cornerRadius: cornerRadius))
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverHighlight(cornerRadius: CGFloat = 6) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius))
    }

    /// Caixa agrupada no estilo dos Ajustes do Sistema.
    func groupedBox() -> some View {
        background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: Medidores

/// Anel de progresso (0 a 1) com o valor no centro.
struct RingGauge: View {
    let fraction: Double
    let tint: Color
    var lineWidth: CGFloat = 4.5

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(.easeOut(duration: 0.35), value: fraction)
    }
}

/// Mini-indicador do cabeçalho: anel + nome. Clicar mostra o detalhe no cartão abaixo.
struct MetricTile: View {
    let title: String
    let value: String
    let fraction: Double
    let tint: Color
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                RingGauge(fraction: fraction, tint: tint)
                    .frame(width: 44, height: 44)
                    .overlay {
                        Text(value)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.8)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                    }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(selected ? HierarchicalShapeStyle.primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(selected ? 0.75 : hovering ? 0.4 : 0),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Ver detalhes de \(title)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityHint("Mostra os detalhes")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Barra fina de capacidade (disco, bateria).
struct CapacityBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(tint)
                    .frame(width: max(6, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: 6)
        .animation(.easeOut(duration: 0.35), value: fraction)
        .accessibilityHidden(true)
    }
}

/// Gráfico de área pequeno com as últimas leituras (valores de 0 a 1).
/// As leituras entram pela direita; `capacity` é quantas cabem na largura.
struct Sparkline: View {
    let values: [Double]
    let tint: Color
    var capacity = 60

    var body: some View {
        GeometryReader { geo in
            let points = Self.points(values, capacity: capacity, in: geo.size)
            ZStack(alignment: .bottom) {
                Rectangle().fill(.quaternary).frame(height: 1)
                if let first = points.first, let last = points.last, points.count > 1 {
                    let line = Self.smoothLine(points)
                    Path { path in
                        path.addPath(line)
                        path.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                        path.addLine(to: CGPoint(x: first.x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [tint.opacity(0.3), tint.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom))
                    line.stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private static func points(_ values: [Double], capacity: Int, in size: CGSize) -> [CGPoint] {
        let shown = Array(values.suffix(max(capacity, 2)))
        let step = size.width / CGFloat(max(capacity - 1, 1))
        let top: CGFloat = 1.5 // folga para o traço não ser cortado
        let usable = max(size.height - top - 1, 1)
        return shown.enumerated().map { index, value in
            CGPoint(x: size.width - CGFloat(shown.count - 1 - index) * step,
                    y: top + usable * (1 - CGFloat(min(max(value, 0), 1))))
        }
    }

    /// Liga os pontos com curvas suaves (passando pelos pontos médios).
    private static func smoothLine(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        for index in 1..<points.count {
            let previous = points[index - 1]
            let mid = CGPoint(x: (previous.x + points[index].x) / 2, y: (previous.y + points[index].y) / 2)
            if index == 1 { path.addLine(to: mid) } else { path.addQuadCurve(to: mid, control: previous) }
        }
        path.addLine(to: last)
        return path
    }
}

/// Cartão único de detalhe da métrica escolhida (no lugar dos quatro cartões altos).
struct MetricDetail<Graphic: View>: View {
    let title: String
    let symbol: String
    let primary: String
    let secondary: String
    @ViewBuilder var graphic: Graphic

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: symbol)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Text(primary)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            graphic
                .frame(height: 30)
            Text(secondary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(10)
        .groupedBox()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(primary). \(secondary)")
    }
}

// MARK: Seções

/// Cabeçalho clicável que recolhe ou mostra a seção.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @Binding var expanded: Bool
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 12)
                    Text(title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Recolher \(title)" : "Mostrar \(title)")
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? "aberta" : "recolhida")
            .accessibilityHint(expanded ? "Recolhe a seção" : "Mostra a seção")
            trailing
        }
    }
}

// MARK: Linhas

struct TargetRow: View {
    let target: CleanTarget
    let size: Int64?
    let measured: Bool
    let scanning: Bool
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Toggle("", isOn: $isOn).toggleStyle(.checkbox).labelsHidden()
            Image(systemName: target.symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(target.title).lineLimit(1)
                Text(target.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if !measured && scanning {
                ProgressView().controlSize(.mini)
            } else {
                Text(sizeText)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(isOn ? HierarchicalShapeStyle.primary : .secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
        .hoverHighlight()
        .help(target.detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(target.title), \(target.detail)")
        .accessibilityValue("\(isOn ? "marcado" : "desmarcado"), \(measured ? sizeText : "medindo")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isOn.toggle() }
    }

    private var sizeText: String {
        guard measured else { return "—" }
        guard let size else { return target.unmeasured }
        return formatBytes(size)
    }
}

struct ProcessRow: View {
    let group: ProcessGroup
    let sort: ProcessSort
    let onQuit: () -> Void
    @State private var confirming = false
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 18, height: 18)
            Text(group.name).lineLimit(1).truncationMode(.middle)
            if group.pids.count > 1 {
                Text("×\(group.pids.count)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            if confirming {
                Button("Cancelar") { confirming = false }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Fechar app") { confirming = false; onQuit() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    .help("Pede para \(group.name) fechar")
            } else {
                Text(valueText)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button { confirming = true } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(hovering ? HierarchicalShapeStyle.secondary : .tertiary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Fechar \(group.name)")
                .accessibilityLabel("Fechar \(group.name)")
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: 28)
        .background(.quaternary.opacity(hovering ? 0.6 : 0), in: RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
        .help(summary)
        // A confirmação some sozinha depois de 4 s.
        .task(id: confirming) {
            guard confirming else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            confirming = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.name)
        .accessibilityValue(summary)
    }

    private var valueText: String {
        sort == .cpu ? "\(Int(group.cpu.rounded()))%" : formatBytes(group.bytes)
    }

    private var summary: String {
        let count = group.pids.count > 1 ? " · \(group.pids.count) processos" : ""
        return "\(formatBytes(group.bytes)) de memória · \(Int(group.cpu.rounded()))% de CPU\(count)"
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
