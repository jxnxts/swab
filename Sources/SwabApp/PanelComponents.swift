import AppKit
import SwabCore
import SwiftUI

// The visual pieces of the panel. Presentation only: none of them reads or changes the system.

/// The metric shown in the detail card, remembered between openings.
enum Metric: String {
    case cpu, memory, disk, battery
}

/// The section of the panel that is open. One at a time, so the panel always fits the screen.
/// The raw values are saved in the preferences, so `autoQuit` keeps the feature's first name.
enum PanelSection: String {
    case none, processes, targets, autoQuit
}

/// Spacing and radius steps used across the panel.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 6
    static let m: CGFloat = 8
    static let l: CGFloat = 12
    static let xl: CGFloat = 16
    static let radius: CGFloat = 10
    static let rowRadius: CGFloat = 6
}

/// A background that lights up a little under the pointer.
struct HoverHighlight: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(.quaternary.opacity(hovering ? 0.6 : 0), in: RoundedRectangle(cornerRadius: Space.rowRadius))
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverHighlight() -> some View {
        modifier(HoverHighlight())
    }

    /// A grouped box in the style of System Settings.
    func groupedBox() -> some View {
        background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: Space.radius))
    }
}

// MARK: Gauges

/// A progress ring from 0 to 1.
struct RingGauge: View {
    let fraction: Double
    let tint: Color
    var lineWidth: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: fraction)
    }
}

/// One of the gauges at the top: a ring with its value, and the name below. Clicking shows its detail.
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
            VStack(spacing: Space.xs) {
                RingGauge(fraction: fraction, tint: tint)
                    .frame(width: 44, height: 44)
                    .overlay {
                        Text(value)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.8)
                            .lineLimit(1)
                            .padding(.horizontal, Space.s)
                    }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(selected ? HierarchicalShapeStyle.primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.m)
            .background(.quaternary.opacity(selected ? 0.75 : hovering ? 0.4 : 0),
                        in: RoundedRectangle(cornerRadius: Space.radius))
            .contentShape(RoundedRectangle(cornerRadius: Space.radius))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A small area chart of the last readings, values from 0 to 1.
/// Readings come in from the right. `capacity` is how many fit across.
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
                    .fill(tint.opacity(0.12))
                    line.stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func points(_ values: [Double], capacity: Int, in size: CGSize) -> [CGPoint] {
        let shown = Array(values.suffix(max(capacity, 2)))
        let step = size.width / CGFloat(max(capacity - 1, 1))
        let top: CGFloat = 1.5 // room so the stroke is not clipped
        let usable = max(size.height - top - 1, 1)
        return shown.enumerated().map { index, value in
            CGPoint(x: size.width - CGFloat(shown.count - 1 - index) * step,
                    y: top + usable * (1 - CGFloat(min(max(value, 0), 1))))
        }
    }

    /// Joins the points with smooth curves through their midpoints.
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

/// The detail of the chosen metric: what the ring does not already say.
struct MetricDetail<Graphic: View>: View {
    let title: String
    let primary: String
    var secondary: String?
    @ViewBuilder var graphic: Graphic

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.medium))
                Spacer(minLength: Space.m)
                Text(primary)
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            graphic
            if let secondary {
                Text(secondary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(Space.l)
        .groupedBox()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([primary, secondary].compactMap { $0 }.joined(separator: ". "))
    }
}

// MARK: Sections

/// A header that opens or closes its section when clicked. `trailing` holds the
/// section's summary while it is closed, or its controls while it is open.
struct SectionHeader<Trailing: View>: View {
    let title: String
    let expanded: Bool
    /// Command plus this key opens the section.
    var shortcut: KeyEquivalent?
    let toggle: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Space.s) {
            Button(action: toggle) {
                HStack(spacing: Space.s) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: Space.l)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: Space.xs)
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(shortcut.map { KeyboardShortcut($0, modifiers: .command) })
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? L("open") : L("closed"))
            .accessibilityAddTraits(.isHeader)
            trailing
        }
    }
}

/// The few words in a closed section's header that say what is inside.
struct SectionSummary: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

/// One or two sentences under an open section's header: what the section does.
struct SectionNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Space.l + Space.s)
            .padding(.bottom, Space.xs)
    }
}

// MARK: Rows

/// A setting that is on or off: its name, an optional control, and a switch at the trailing edge.
struct SwitchRow<Accessory: View>: View {
    let title: String
    /// What VoiceOver says, when the title only makes sense under its heading.
    var spoken: String?
    @Binding var isOn: Bool
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: Space.m) {
            Text(title)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            Spacer(minLength: Space.xs)
            accessory
            Toggle(spoken ?? title, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .frame(minHeight: 24)
    }
}

extension SwitchRow where Accessory == EmptyView {
    init(title: String, spoken: String? = nil, isOn: Binding<Bool>) {
        self.init(title: title, spoken: spoken, isOn: isOn) { EmptyView() }
    }
}

/// A cleanup category: what it deletes, how much it holds, and a switch that includes it in Clean up.
struct TargetRow: View {
    let target: CleanTarget
    let size: Int64?
    let measured: Bool
    let scanning: Bool
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L(target.title)).lineLimit(1)
                if !target.detail.isEmpty {
                    Text(L(target.detail))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: Space.s)
            if !measured && scanning {
                ProgressView().controlSize(.mini)
            } else if measured {
                Text(sizeText)
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isOn ? HierarchicalShapeStyle.primary : .secondary)
            }
            Toggle(L(target.title), isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xs)
        .frame(minHeight: 36)
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
        .hoverHighlight()
        .help(L(target.detail))
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { Text(spoken) }
        }
    }

    private var sizeText: String {
        guard let size else { return L(target.unmeasured) }
        return Wording.bytes(size)
    }

    private var spoken: String {
        var parts = [L(target.title), measured ? sizeText : L("measuring")]
        if !target.detail.isEmpty { parts.append(L(target.detail)) }
        return parts.joined(separator: ", ")
    }
}

/// The app's own icon, or an empty slot of the same size so names stay lined up.
struct AppIcon: View {
    let path: String?

    var body: some View {
        Group {
            if let path {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

struct ProcessRow: View {
    let group: ProcessGroup
    let sort: ProcessSort
    let onQuit: () -> Void
    @State private var confirming = false
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Space.m) {
            AppIcon(path: group.appPath)
            Text(group.name).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Spacer(minLength: Space.s)
            if confirming {
                Button(L("Cancel")) { confirming = false }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                Button(L("Quit")) { confirming = false; onQuit() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    .accessibilityLabel(L("Quit %@", group.name))
            } else {
                Text(valueText)
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.secondary)
                Button { confirming = true } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .opacity(hovering ? 1 : 0.55)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Quit %@", group.name))
                .accessibilityLabel(L("Quit %@", group.name))
            }
        }
        .padding(.leading, Space.m)
        .padding(.trailing, Space.xs)
        .frame(height: 28)
        .background(.quaternary.opacity(hovering ? 0.6 : 0), in: RoundedRectangle(cornerRadius: Space.rowRadius))
        .onHover { hovering = $0 }
        .help(summary)
        // The question goes away by itself after 4 seconds.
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
        sort == .cpu ? "\(Int(group.cpu.rounded()))%" : Wording.bytes(group.bytes)
    }

    private var summary: String {
        var parts = [L("%@ of memory", Wording.bytes(group.bytes)), L("%lld%% CPU", Int(group.cpu.rounded()))]
        if group.pids.count > 1 { parts.append(L("%lld processes", group.pids.count)) }
        return parts.joined(separator: ", ")
    }
}

/// One open app under Quit unused apps: when it will be quit, and a switch that keeps it open.
struct QuitRow: View {
    let app: TrackedApp
    let settings: AutoQuitSettings
    let now: Date
    let onKeepOpen: (Bool) -> Void
    let onExclude: (_ excluded: Bool, _ lastWindow: Bool) -> Void
    let onRestart: () -> Void

    static let height: CGFloat = 36

    var body: some View {
        let outlook = AutoQuit.outlook(of: app, settings: settings, now: now)
        let keepOpen = Binding(get: { settings.keepsOpen(app.bundleID) }, set: onKeepOpen)
        HStack(spacing: Space.m) {
            AppIcon(path: NSRunningApplication(processIdentifier: app.pid)?.bundleURL?.path)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).lineLimit(1).truncationMode(.middle)
                Text(Self.text(for: outlook))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: Space.s)
            Toggle(L("Keep open"), isOn: keepOpen)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
        }
        .padding(.horizontal, Space.m)
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .hoverHighlight()
        .contextMenu {
            if case .counting = outlook {
                Button(L("Restart timer"), action: onRestart)
                Divider()
            }
            Toggle(L("Keep open when unused"), isOn: Binding(
                get: { settings.excludesFromIdleQuit(app.bundleID) },
                set: { onExclude($0, false) }))
            Toggle(L("Keep open without windows"), isOn: Binding(
                get: { settings.excludesFromLastWindowQuit(app.bundleID) },
                set: { onExclude($0, true) }))
        }
        .accessibilityRepresentation {
            Toggle(isOn: keepOpen) {
                Text([app.name, Self.text(for: outlook), L("Keep open")].joined(separator: ", "))
            }
            .accessibilityAction(named: Text(L("Restart timer")), onRestart)
        }
    }

    static func text(for outlook: AutoQuit.Outlook) -> String {
        switch outlook {
        case .off: ""
        case .keptOpen: L("Kept open")
        case .inUse: L("In use")
        case .counting(let seconds): L("Quits in %@", Wording.timeLeft(seconds: seconds))
        case .lastWindowOnly: L("Quits when its last window closes")
        }
    }
}
