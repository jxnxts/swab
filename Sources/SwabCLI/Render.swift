import Foundation
import SwabCore

/// Bold, dim and two warning colors, and only for a person at a terminal.
struct Style {
    var color: Bool

    func bold(_ text: String) -> String { wrap(text, "1") }
    func dim(_ text: String) -> String { wrap(text, "2") }
    func red(_ text: String) -> String { wrap(text, "31") }
    func yellow(_ text: String) -> String { wrap(text, "33") }

    private func wrap(_ text: String, _ code: String) -> String {
        color && !text.isEmpty ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text
    }
}

/// Pads cells so columns line up. `right` holds the columns that hold numbers.
/// Each cell is styled after padding, so escape codes never count as width.
func table(_ rows: [[String]], right: Set<Int> = [], style: (Int, Int, String) -> String = { _, _, text in text }) -> [String] {
    let columns = rows.map(\.count).max() ?? 0
    let widths = (0..<columns).map { column in
        rows.map { $0.count > column ? $0[column].count : 0 }.max() ?? 0
    }
    return rows.enumerated().map { rowIndex, row in
        let cells = row.enumerated().map { column, text -> String in
            let gap = String(repeating: " ", count: widths[column] - text.count)
            let last = column == row.count - 1
            if right.contains(column) { return gap + style(rowIndex, column, text) }
            return style(rowIndex, column, text) + (last ? "" : gap)
        }
        var line = cells.joined(separator: "  ")
        // Empty cells at the end of a row leave spaces behind.
        while line.hasSuffix(" ") { line.removeLast() }
        return line
    }
}

/// "1 category" or "3 categories".
func counted(_ count: Int, _ singular: String, _ plural: String) -> String {
    "\(count) \(count == 1 ? singular : plural)"
}

enum Render {
    // MARK: status

    static func status(_ report: StatusReport, style: Style) -> String {
        let memory = report.memory
        let disk = report.disk
        var rows: [[String]] = [
            ["CPU", wholePercent(report.cpu.usedPercent),
             "user \(wholePercent(report.cpu.userPercent)), system \(wholePercent(report.cpu.systemPercent))"],
            ["Memory", wholePercent(memory.usedPercent),
             "\(formatBytes(memory.usedBytes)) of \(formatBytes(memory.totalBytes)), pressure \(pressureLabel(memory.pressure))"],
        ]
        if memory.swapUsedBytes > 0 {
            rows.append(["Swap", "", "\(formatBytes(memory.swapUsedBytes)) of \(formatBytes(memory.swapTotalBytes))"])
        }
        rows.append(["Disk", wholePercent(disk.usedPercent),
                     "\(formatBytes(disk.freeBytes)) free of \(formatBytes(disk.totalBytes))"])
        if let battery = report.battery {
            rows.append(["Battery", "\(battery.percent)%", batteryDetail(battery)])
        }

        let lowDisk = disk.freeBytes < Thresholds.lowDiskBytes
        var lines = table(rows, right: [1]) { row, column, text in
            guard column == 1 else { return column == 0 ? style.bold(text) : text }
            switch rows[row][0] {
            case "Memory" where memory.pressure == "critical": return style.red(text)
            case "Memory" where memory.pressure == "warning": return style.yellow(text)
            case "Disk" where lowDisk: return style.red(text)
            default: return text
            }
        }
        if memory.pressure == "critical" {
            lines.append("")
            lines.append("Memory pressure is critical. Run 'swab top' to see what is using it.")
        }
        if lowDisk {
            lines.append("")
            lines.append("The disk is almost full. Run 'swab clean --dry-run' to see what can go.")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func memoryLine(_ memory: MemoryReport) -> String {
        "Memory is at \(wholePercent(memory.usedPercent)), \(formatBytes(memory.usedBytes)) of \(formatBytes(memory.totalBytes)), pressure \(pressureLabel(memory.pressure))."
    }

    private static func wholePercent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    private static func pressureLabel(_ pressure: String) -> String {
        MemoryPressure(rawValue: pressure)?.label ?? pressure
    }

    private static func batteryDetail(_ battery: BatteryReport) -> String {
        if battery.charging {
            return battery.minutesLeft.map { "charging, full in \(formatMinutes($0))" } ?? "charging"
        }
        if battery.pluggedIn { return "plugged in, not charging" }
        return battery.minutesLeft.map { "on battery, \(formatMinutes($0)) left" } ?? "on battery"
    }

    // MARK: top

    static func top(_ report: TopReport, style: Style) -> String {
        guard !report.processes.isEmpty else { return "No processes found.\n" }
        var rows = [["NAME", "MEMORY", "CPU", "PROCESSES"]]
        for process in report.processes {
            rows.append([
                clipped(process.name, to: 40), formatBytes(process.memoryBytes),
                String(format: "%.1f%%", process.cpuPercent), String(process.processCount),
            ])
        }
        let lines = table(rows, right: [1, 2, 3]) { row, _, text in row == 0 ? style.bold(text) : text }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Long names lose their middle, which keeps both the start and a telling end.
    static func clipped(_ text: String, to width: Int) -> String {
        guard text.count > width, width > 3 else { return text }
        let head = (width - 1) / 2 + (width - 1) % 2
        let tail = (width - 1) / 2
        return text.prefix(head) + "…" + text.suffix(tail)
    }

    // MARK: clean

    /// The table of what was found. `showsOthers` adds the categories that were measured but not selected.
    static func cleanTable(_ report: CleanReport, showsOthers: Bool, style: Style) -> String {
        let selected = report.categories.filter(\.selected)
        let others = report.categories.filter { !$0.selected }

        func row(_ category: CleanCategoryReport) -> [String] {
            [category.id, category.bytes.map { formatBytes($0) } ?? (category.note ?? "unknown"), category.detail]
        }
        var rows = [["CATEGORY", "SIZE", "CONTENTS"]] + selected.map(row)
        let totalRow = rows.count
        rows.append(["Total", formatBytes(report.selectedBytes), ""])
        let othersStart = rows.count
        if showsOthers { rows += others.map(row) }

        var lines = table(rows, right: [1]) { index, column, text in
            if index == 0 || index == totalRow { return style.bold(text) }
            if index >= othersStart || column == 2 { return style.dim(text) }
            return text
        }
        if showsOthers && !others.isEmpty {
            lines.insert(contentsOf: ["", "Off by default, add them with --all or by name"], at: othersStart)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func cleanQuestion(_ report: CleanReport) -> String {
        let selected = report.categories.filter(\.selected)
        let unmeasured = selected.filter { $0.bytes == nil }
        let from = counted(selected.count, "category", "categories")
        if report.selectedBytes == 0, !unmeasured.isEmpty {
            return "Delete \(unmeasured.map(\.id).joined(separator: ", "))? This cannot be undone. [y/N] "
        }
        return "Delete \(formatBytes(report.selectedBytes)) from \(from)? This cannot be undone. [y/N] "
    }

    static func cleanResult(_ report: CleanReport) -> String {
        var text = "Deleted \(formatBytes(report.freedBytes ?? 0))."
        if let before = report.diskFreeBeforeBytes, let after = report.diskFreeAfterBytes, after != before {
            text += " Free disk space went from \(formatBytes(before)) to \(formatBytes(after))."
        }
        return text + "\n"
    }

    // MARK: unused

    static func autoQuit(_ report: AutoQuitReport, names: [String: String], style: Style) -> String {
        func listed(_ bundleIDs: [String]) -> String {
            bundleIDs.map { names[$0] ?? AutoQuit.mediaPlayerNames[$0] ?? $0 }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
                .joined(separator: ", ")
        }
        var rows: [[String]] = [
            ["Quit when unused", report.idleQuit ? "on, after \(AutoQuit.formatStep(report.idleMinutes))" : "off"],
            ["Quit on last window", report.lastWindowQuit ? "on" : "off"],
        ]
        if !report.idleExclusions.isEmpty {
            rows.append(["Stay open when unused", listed(report.idleExclusions)])
        }
        if !report.lastWindowExclusions.isEmpty {
            rows.append(["Stay open without windows", listed(report.lastWindowExclusions)])
        }
        var lines = table(rows) { _, column, text in column == 0 ? style.bold(text) : text }

        let anyOn = report.idleQuit || report.lastWindowQuit
        if !report.agentRunning {
            if anyOn {
                lines += ["", "Swab.app is not running, so no app will be quit. Open it to start the timers."]
            }
            return lines.joined(separator: "\n") + "\n"
        }
        if report.lastWindowQuit, report.accessibilityGranted == false {
            lines += ["", accessibilityHint]
        }
        if report.idleQuit, !report.apps.isEmpty {
            var apps = [["APP", "QUITS IN"]]
            for app in report.apps {
                let left: String
                switch app.state {
                case "in-use": left = "in use"
                case "excluded": left = "never"
                default: left = app.secondsLeft.map(AutoQuit.formatTimeLeft) ?? "never"
                }
                apps.append([clipped(app.name, to: 40), left])
            }
            lines.append("")
            lines += table(apps) { row, _, text in row == 0 ? style.bold(text) : text }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static let accessibilityHint =
        "Swab.app needs Accessibility access to count windows. Allow it in System Settings, under Privacy & Security."
}

enum Thresholds {
    static let lowDiskBytes: Int64 = 10_000_000_000
}
