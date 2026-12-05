import AppKit
import SwabCore
import SwiftUI

struct PanelView: View {
    @Bindable var model: AppModel
    @AppStorage("selectedMetric") private var metric: Metric = .cpu
    @AppStorage("openSection") private var openSection: PanelSection = .processes
    @State private var confirmingClean: Bool
    @State private var showingSettings: Bool

    init(model: AppModel, showingSettings: Bool = false, confirmingClean: Bool = false) {
        self.model = model
        _showingSettings = State(initialValue: showingSettings)
        _confirmingClean = State(initialValue: confirmingClean)
    }

    var body: some View {
        // MenuBarExtra sizes its window from the view's own size, so the panel is
        // not inside a ScrollView (which has no height of its own and once made
        // the window open with zero height). Only the lists scroll, each inside
        // an area with a fixed height.
        VStack(alignment: .leading, spacing: Space.l) {
            if showingSettings {
                SettingsView(model: model) { showingSettings = false }
            } else {
                header
                metrics
                detail
                actions
                status
                // The question about deleting has the panel to itself.
                if !confirmingClean {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        processes
                        targets
                        quitUnused
                    }
                }
            }
        }
        // Every word is looked up again when the language changes.
        .id(model.language)
        .environment(\.locale, L10n.locale)
        .padding(Space.xl)
        .frame(width: 350)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            model.tick()
            if model.sizes.isEmpty { model.scan() }
        }
        .onDisappear {
            confirmingClean = false
            showingSettings = false
        }
        .onChange(of: model.lastResult) { _, result in
            if let result { AccessibilityNotification.Announcement(result).post() }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.m) {
            Text(SwabInfo.name)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let warning {
                Text(warning.text)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(warning.tint)
                    .lineLimit(1)
            }
            Spacer()
            Button { showingSettings = true } label: {
                Image(systemName: "gearshape")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .keyboardShortcut(",", modifiers: .command)
            .help(L("Settings"))
            .accessibilityLabel(L("Settings"))
        }
    }

    /// Shown next to the name only when something needs attention.
    private var warning: (text: String, tint: Color)? {
        if model.memory.pressure == .critical { return (L("Memory pressure is critical"), .red) }
        if model.disk.free < AppModel.lowDisk { return (L("The disk is almost full"), .red) }
        if model.memory.pressure == .warning { return (L("Memory pressure is high"), .orange) }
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
            MetricTile(title: L("Memory"), value: formatPercent(model.memory.usedFraction),
                       fraction: model.memory.usedFraction,
                       tint: memoryTint, selected: shownMetric == .memory) { metric = .memory }
            MetricTile(title: L("Disk"), value: formatPercent(model.disk.usedFraction),
                       fraction: model.disk.usedFraction,
                       tint: diskTint, selected: shownMetric == .disk) { metric = .disk }
            if let battery = model.battery {
                MetricTile(title: L("Battery"), value: "\(battery.percent)%",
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
                primary: L("User %@, system %@", formatPercent(model.cpu.user), formatPercent(model.cpu.system))
            ) { history(model.cpuHistory, tint: cpuTint) }
        case .memory:
            MetricDetail(
                title: L("Memory"),
                primary: L("%@ of %@", Wording.bytes(model.memory.used), Wording.bytes(model.memory.total)),
                secondary: memoryDetail
            ) { history(model.memoryHistory, tint: memoryTint) }
        case .disk:
            MetricDetail(
                title: L("Disk"),
                primary: L("%@ free of %@", Wording.bytes(model.disk.free), Wording.bytes(model.disk.total))
            ) { EmptyView() }
        case .battery:
            if let battery = model.battery {
                MetricDetail(title: L("Battery"), primary: batteryDetail(battery)) { EmptyView() }
            }
        }
    }

    private var memoryDetail: String {
        var parts = [Wording.pressure(model.memory.pressure), L("%@ file cache", Wording.bytes(model.memory.cached))]
        if model.memory.swapUsed > 0 { parts.append(L("%@ swap", Wording.bytes(model.memory.swapUsed))) }
        return parts.joined(separator: ", ")
    }

    private func history(_ values: [Double], tint: Color) -> some View {
        Sparkline(values: values, tint: tint).frame(height: 30)
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        if confirmingClean {
            cleanConfirmation
        } else {
            let selected = model.selectedTargets
            HStack(spacing: Space.m) {
                Button { confirmingClean = true } label: {
                    HStack(spacing: Space.s) {
                        // The title never truncates. The size gives way.
                        Text(L("Clean up"))
                            .lineLimit(1)
                            .fixedSize()
                            .layoutPriority(2)
                        Spacer(minLength: 0)
                        if !model.scanning && !selected.isEmpty {
                            Text(Wording.bytes(model.selectedSize))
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
                .disabled(selected.isEmpty || model.nothingToClean)
                .help(cleanHelp)

                Button { model.freeMemory() } label: {
                    Text(L("Free memory")).lineLimit(1).fixedSize()
                }
                .buttonStyle(.bordered)
                .fixedSize()
                .help(L("Flushes the file cache from memory. Deletes nothing, and asks for an admin password."))
            }
            .controlSize(.large)
            .disabled(model.busy != nil)
        }
    }

    private var cleanHelp: String {
        if model.selectedTargets.isEmpty { return L("Switch on a category under What to clean first.") }
        if model.nothingToClean { return L("Nothing to delete right now.") }
        return L("Lists what is switched on under What to clean, and asks before it deletes.")
    }

    /// Asks before deleting: the total, then every category with its size.
    private var cleanConfirmation: some View {
        let selected = model.selectedTargets
        let unmeasured = selected.filter { model.sizes.keys.contains($0.id) && (model.sizes[$0.id] ?? nil) == nil }
        let total = Wording.bytes(model.selectedSize)
        return VStack(alignment: .leading, spacing: Space.m) {
            Text(model.scanning
                 ? Wording.categories(selected.count)
                 : L("%@ in %@", total, Wording.categories(selected.count)))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: Space.xs) {
                ForEach(selected) { target in
                    HStack(spacing: Space.m) {
                        Text(L(target.title)).lineLimit(1)
                        Spacer(minLength: Space.s)
                        Text(sizeText(target))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.caption)
            Text(L("Apps and tools rebuild these files when they need them. Deleting cannot be undone."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !unmeasured.isEmpty {
                Text(L("The total leaves out %@.", unmeasured.map { L($0.title) }.joined(separator: ", ")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.m) {
                Spacer()
                Button(L("Cancel")) { confirmingClean = false }
                    .keyboardShortcut(.cancelAction)
                Button(model.scanning ? L("Delete") : L("Delete %@", total)) {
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

    private func sizeText(_ target: CleanTarget) -> String {
        guard model.sizes.keys.contains(target.id) else { return L("measuring") }
        guard let size = model.sizes[target.id] ?? nil else { return L(target.unmeasured) }
        return Wording.bytes(size)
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
                .lineLimit(3)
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
        return max(112, min(180, screen - 600))
    }

    private var processes: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(
                title: L("Processes"), expanded: openSection == .processes, shortcut: "1",
                toggle: { toggle(.processes) }
            ) {
                if openSection == .processes {
                    Picker(L("Sort by"), selection: $model.processSort) {
                        Text(L("Memory")).tag(ProcessSort.memory)
                        Text(verbatim: "CPU").tag(ProcessSort.cpu)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .controlSize(.small)
                } else if let top = model.groups.first {
                    SectionSummary(text: "\(top.name), \(value(of: top))")
                }
            }
            if openSection == .processes {
                SectionNote(text: L("What is using the most memory or CPU. Quit one to free what it holds."))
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

    private func value(of group: ProcessGroup) -> String {
        model.processSort == .cpu ? "\(Int(group.cpu.rounded()))%" : Wording.bytes(group.bytes)
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(
                title: L("What to clean"), expanded: openSection == .targets, shortcut: "2",
                toggle: { toggle(.targets) }
            ) {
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
                    .help(L("Measure again"))
                    .accessibilityLabel(L("Measure again"))
                } else {
                    SectionSummary(text: L("%lld of %lld", model.selectedTargets.count, Catalog.targets.count))
                }
            }
            if openSection == .targets {
                SectionNote(text: L("Files that apps and tools rebuild when they need them. Clean up deletes what is switched on here."))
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

    // MARK: Quit unused apps

    private var quitUnused: some View {
        let settings = model.quitSettings
        let anyOn = settings.idleQuit || settings.lastWindowQuit
        let now = Date()
        return VStack(alignment: .leading, spacing: Space.xs) {
            SectionHeader(
                title: L("Quit unused apps"), expanded: openSection == .autoQuit, shortcut: "3",
                toggle: { toggle(.autoQuit) }
            ) {
                SectionSummary(text: quitSummary(settings, now: now))
            }
            if openSection == .autoQuit {
                SectionNote(text: L("Swab quits apps the way Command-Q does, so an app with unsaved work asks you first."))
                VStack(alignment: .leading, spacing: Space.m) {
                    SwitchRow(
                        title: L("When unused for"), spoken: L("Quit apps left unused"),
                        isOn: Binding(get: { settings.idleQuit }, set: { model.setIdleQuit($0) })
                    ) {
                        Picker(L("Time unused"), selection: Binding(
                            get: { settings.idleMinutes },
                            set: { model.setIdleMinutes($0) })
                        ) {
                            ForEach(AutoQuit.steps, id: \.self) { minutes in
                                Text(Wording.step(minutes)).tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .controlSize(.small)
                        .disabled(!settings.idleQuit)
                    }
                    SwitchRow(
                        title: L("When the last window closes"),
                        spoken: L("Quit apps when their last window closes"),
                        isOn: Binding(get: { settings.lastWindowQuit }, set: { model.setLastWindowQuit($0) }))
                    if settings.lastWindowQuit && !model.accessibilityGranted {
                        HStack(spacing: Space.m) {
                            Text(L("Counting windows needs Accessibility access."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button(L("Open Settings")) { model.openAccessibilitySettings() }
                                .controlSize(.small)
                        }
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .groupedBox()

                if !anyOn {
                    emptyState(L("Switch on a rule to see which apps Swab will quit, and when."))
                } else if model.quitApps.isEmpty {
                    emptyState(L("No other apps are open."))
                } else {
                    VStack(spacing: 0) {
                        Text(L("Keep open"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.leading, Space.m + Space.xs)
                            .padding(.trailing, Space.m + Space.xs + (quitListScrolls ? scrollBarWidth : 0))
                            .padding(.top, Space.s)
                            .accessibilityHidden(true)
                        ScrollView(.vertical) {
                            VStack(spacing: 0) {
                                ForEach(model.quitApps) { app in
                                    QuitRow(
                                        app: app, settings: settings, now: now,
                                        onKeepOpen: { model.setKeptOpen($0, app) },
                                        onExclude: { model.setExcluded($0, app, lastWindow: $1) },
                                        onRestart: { model.restartTimer(app) })
                                }
                            }
                            .padding(Space.xs)
                        }
                        .frame(height: min(listHeight, quitListContentHeight))
                    }
                    .groupedBox()
                    .clipShape(RoundedRectangle(cornerRadius: Space.radius))
                }
            }
        }
    }

    private var quitListContentHeight: CGFloat {
        CGFloat(model.quitApps.count) * QuitRow.height + Space.xs * 2
    }

    private var quitListScrolls: Bool { quitListContentHeight > listHeight }

    /// The room a scroll bar takes from the rows on a Mac set to always show scroll
    /// bars. The "Keep open" label moves in by the same amount, to stay above the switches.
    private var scrollBarWidth: CGFloat {
        NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    /// "Off", or the app that goes first and when: "Slack in 12 min".
    private func quitSummary(_ settings: AutoQuitSettings, now: Date) -> String {
        guard settings.idleQuit || settings.lastWindowQuit else { return L("Off") }
        guard let next = AutoQuit.next(model.quitApps, settings: settings, now: now) else { return L("On") }
        return L("%@ in %@", next.app.name, Wording.timeLeft(seconds: next.secondsLeft))
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.l)
            .groupedBox()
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
            return battery.minutesLeft.map { L("Charging, full in %@", Wording.duration(minutes: $0)) } ?? L("Charging")
        }
        if battery.pluggedIn { return L("Plugged in, not charging") }
        return battery.minutesLeft.map { L("On battery, %@ left", Wording.duration(minutes: $0)) } ?? L("On battery")
    }
}
