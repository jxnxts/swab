import AppKit
import SwabCore
import SwiftUI

struct PanelView: View {
    @Bindable var model: AppModel
    @AppStorage("selectedMetric") private var metric: Metric = .cpu
    @AppStorage("openSection") private var openSection: PanelSection = .processes
    @State private var confirmingClean = false

    var body: some View {
        // MenuBarExtra sizes its window from the view's own size, so the panel is
        // not inside a ScrollView (which has no height of its own and once made
        // the window open with zero height). Only the lists scroll, each inside
        // an area with a fixed height.
        VStack(alignment: .leading, spacing: Space.l) {
            header
            metrics
            detail
            actions
            status
            VStack(alignment: .leading, spacing: Space.xs) {
                processes
                targets
                autoQuit
            }
        }
        .padding(Space.xl)
        .frame(width: 350)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            model.tick()
            if model.sizes.isEmpty { model.scan() }
        }
        .onDisappear { confirmingClean = false }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.m) {
            Text(SwabInfo.name).font(.headline)
            if let warning {
                Text(warning.text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(warning.tint)
            }
            Spacer()
            Menu {
                Toggle("Show memory in the menu bar", isOn: $model.showPercent)
                Toggle("Show CPU in the menu bar", isOn: $model.showCPU)
                Toggle("Notify when memory or disk is critical", isOn: $model.notifyAlerts)
                Toggle("Open at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                Divider()
                Button("Quit Swab") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 24, height: 24)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }

    /// Shown next to the name only when something needs attention.
    private var warning: (text: String, tint: Color)? {
        if model.memory.pressure == .critical { return ("Memory pressure is critical", .red) }
        if model.disk.free < AppModel.lowDisk { return ("The disk is almost full", .red) }
        if model.memory.pressure == .warning { return ("Memory pressure is high", .orange) }
        return nil
    }

    // MARK: Metrics

    private var shownMetric: Metric {
        metric == .battery && model.battery == nil ? .cpu : metric
    }

    private var metrics: some View {
        HStack(spacing: Space.s) {
            MetricTile(title: "CPU", value: formatPercent(model.cpu.used), fraction: model.cpu.used,
                       tint: cpuTint, selected: shownMetric == .cpu) { metric = .cpu }
            MetricTile(title: "Memory", value: formatPercent(model.memory.usedFraction),
                       fraction: model.memory.usedFraction,
                       tint: memoryTint, selected: shownMetric == .memory) { metric = .memory }
            MetricTile(title: "Disk", value: formatPercent(model.disk.usedFraction),
                       fraction: model.disk.usedFraction,
                       tint: diskTint, selected: shownMetric == .disk) { metric = .disk }
            if let battery = model.battery {
                MetricTile(title: "Battery", value: "\(battery.percent)%",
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
                title: "CPU",
                primary: "User \(formatPercent(model.cpu.user)), system \(formatPercent(model.cpu.system))"
            ) { history(model.cpuHistory, tint: cpuTint) }
        case .memory:
            MetricDetail(
                title: "Memory",
                primary: "\(formatBytes(model.memory.used)) of \(formatBytes(model.memory.total))",
                secondary: memoryDetail
            ) { history(model.memoryHistory, tint: memoryTint) }
        case .disk:
            MetricDetail(
                title: "Disk",
                primary: "\(formatBytes(model.disk.free)) free of \(formatBytes(model.disk.total))"
            ) { EmptyView() }
        case .battery:
            if let battery = model.battery {
                MetricDetail(title: "Battery", primary: batteryDetail(battery)) { EmptyView() }
            }
        }
    }

    private var memoryDetail: String {
        var text = "Pressure \(model.memory.pressure.label), \(formatBytes(model.memory.cached)) file cache"
        if model.memory.swapUsed > 0 { text += ", \(formatBytes(model.memory.swapUsed)) swap" }
        return text
    }

    private func history(_ values: [Double], tint: Color) -> some View {
        Sparkline(values: values, tint: tint).frame(height: 30)
    }

    // MARK: Actions

    private var selectedTargets: [CleanTarget] {
        Catalog.targets.filter { model.enabled.contains($0.id) }
    }

    @ViewBuilder
    private var actions: some View {
        if confirmingClean {
            cleanConfirmation
        } else {
            HStack(spacing: Space.m) {
                Button { confirmingClean = true } label: {
                    HStack(spacing: Space.s) {
                        // The title never truncates. The size gives way.
                        Text("Clean up")
                            .lineLimit(1)
                            .fixedSize()
                            .layoutPriority(2)
                        Spacer(minLength: 0)
                        if !model.scanning && !selectedTargets.isEmpty {
                            Text(formatBytes(model.selectedSize))
                                .monospacedDigit()
                                .font(.callout)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .opacity(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedTargets.isEmpty)
                .help(selectedTargets.isEmpty
                      ? "Select a category under What to clean first"
                      : "Deletes the categories selected under What to clean. Asks first.")

                Button { model.freeMemory() } label: {
                    Text("Free memory").lineLimit(1).fixedSize()
                }
                .buttonStyle(.bordered)
                .fixedSize()
                .help("Flushes the file cache from memory. Deletes nothing, and asks for an admin password.")
            }
            .controlSize(.large)
            .disabled(model.busy != nil)
        }
    }

    /// Asks before deleting, with the total and the categories.
    private var cleanConfirmation: some View {
        let selected = selectedTargets
        let unmeasured = selected.filter { model.sizes.keys.contains($0.id) && (model.sizes[$0.id] ?? nil) == nil }
        return VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(confirmationTitle(selected.count))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(selected.map(\.title).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                if !unmeasured.isEmpty {
                    Text("The total leaves out \(unmeasured.map(\.title).joined(separator: ", ")).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.m) {
                Spacer()
                Button("Cancel") { confirmingClean = false }
                    .keyboardShortcut(.cancelAction)
                Button("Delete") {
                    confirmingClean = false
                    model.cleanUp()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(selected.isEmpty || model.busy != nil)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .groupedBox()
    }

    private func confirmationTitle(_ count: Int) -> String {
        let categories = count == 1 ? "1 category" : "\(count) categories"
        if model.scanning { return "Delete \(categories)? This cannot be undone." }
        return "Delete \(formatBytes(model.selectedSize)) from \(categories)? This cannot be undone."
    }

    @ViewBuilder
    private var status: some View {
        if let busy = model.busy {
            HStack(spacing: Space.s) {
                ProgressView().controlSize(.small)
                Text(busy).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        } else if let result = model.lastResult {
            Text(result)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Sections

    private func toggle(_ section: PanelSection) {
        openSection = openSection == section ? .none : section
    }

    /// About five rows. Shrinks on short screens so the whole panel fits without scrolling.
    private var listHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return max(112, min(176, screen - 560))
    }

    private var processes: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title: "Processes", expanded: openSection == .processes, toggle: { toggle(.processes) }) {
                if openSection == .processes {
                    Picker("Sort by", selection: $model.processSort) {
                        Text("Memory").tag(ProcessSort.memory)
                        Text("CPU").tag(ProcessSort.cpu)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .controlSize(.small)
                }
            }
            if openSection == .processes {
                VStack(spacing: 0) {
                    if model.groups.isEmpty {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    } else {
                        ForEach(model.groups) { group in
                            ProcessRow(group: group, sort: model.processSort) { model.terminate(group) }
                        }
                    }
                }
                .padding(Space.xs)
                .groupedBox()
            }
        }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title: "What to clean", expanded: openSection == .targets, toggle: { toggle(.targets) }) {
                if model.scanning {
                    ProgressView().controlSize(.mini)
                } else if openSection == .targets {
                    Button { model.scan() } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Measure again")
                    .accessibilityLabel("Measure again")
                } else {
                    Text("\(selectedTargets.count) of \(Catalog.targets.count)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if openSection == .targets {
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
                    .padding(Space.xs)
                }
                .frame(height: listHeight)
                .groupedBox()
                .clipShape(RoundedRectangle(cornerRadius: Space.radius))
            }
        }
    }

    // MARK: Auto-quit

    private var autoQuit: some View {
        let settings = model.quitSettings
        let anyOn = settings.idleQuit || settings.lastWindowQuit
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(title: "Auto-quit", expanded: openSection == .autoQuit, toggle: { toggle(.autoQuit) }) {
                if openSection != .autoQuit {
                    Text(anyOn ? "On" : "Off")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if openSection == .autoQuit {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack(spacing: Space.s) {
                        Toggle("Quit apps left unused for", isOn: Binding(
                            get: { settings.idleQuit },
                            set: { model.setIdleQuit($0) }))
                        Picker("Idle time", selection: Binding(
                            get: { settings.idleMinutes },
                            set: { model.setIdleMinutes($0) })
                        ) {
                            ForEach(AutoQuit.steps, id: \.self) { minutes in
                                Text(Self.stepLabel(minutes)).tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .disabled(!settings.idleQuit)
                    }
                    Toggle("Quit apps when their last window closes", isOn: Binding(
                        get: { settings.lastWindowQuit },
                        set: { model.setLastWindowQuit($0) }))
                    if settings.lastWindowQuit && !model.accessibilityGranted {
                        HStack(spacing: Space.m) {
                            Text("Counting windows needs Accessibility access.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button("Open Settings") { model.openAccessibilitySettings() }
                                .controlSize(.small)
                        }
                    }
                }
                .toggleStyle(.checkbox)
                .padding(Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .groupedBox()

                if anyOn && !model.quitApps.isEmpty {
                    let now = Date()
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            ForEach(model.quitApps) { app in
                                QuitRow(
                                    app: app, settings: settings, now: now,
                                    onExclude: { model.setExcluded($0, app, lastWindow: $1) },
                                    onRestart: { model.restartTimer(app) })
                            }
                        }
                        .padding(Space.xs)
                    }
                    .frame(height: min(listHeight, CGFloat(model.quitApps.count) * 28 + Space.xs * 2))
                    .groupedBox()
                    .clipShape(RoundedRectangle(cornerRadius: Space.radius))
                }
            }
        }
    }

    /// 480 as "8 hours", 15 as "15 minutes".
    private static func stepLabel(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) minutes" }
        return minutes == 60 ? "1 hour" : "\(minutes / 60) hours"
    }

    // MARK: Colors and wording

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

    private func batteryTint(_ battery: BatterySnapshot) -> Color {
        if battery.charging || battery.pluggedIn { return .green }
        return battery.percent <= 10 ? .red : battery.percent <= 20 ? .orange : .green
    }

    private func batteryDetail(_ battery: BatterySnapshot) -> String {
        if battery.charging {
            return battery.minutesLeft.map { "Charging, full in \(formatMinutes($0))" } ?? "Charging"
        }
        if battery.pluggedIn { return "Plugged in, not charging" }
        return battery.minutesLeft.map { "On battery, \(formatMinutes($0)) left" } ?? "On battery"
    }
}
