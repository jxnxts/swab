import Foundation

/// Sizes in decimal units, like Finder: "512 KB", "340 MB", "24.3 GB", "1.02 TB".
/// Written by hand instead of ByteCountFormatter so the output is the same in
/// every locale, which matters for a command whose output gets piped and compared.
public func formatBytes(_ bytes: Int64) -> String {
    let units: [(name: String, decimals: Int)] = [("B", 0), ("KB", 0), ("MB", 0), ("GB", 1), ("TB", 2)]
    var value = Double(max(bytes, 0))
    var index = 0
    while index < units.count - 1 {
        // Step up when the rounded value would print as 1000 of the current unit.
        let scale = pow(10, Double(units[index].decimals))
        if (value * scale).rounded() / scale < 1000 { break }
        value /= 1000
        index += 1
    }
    let unit = units[index]
    var text = String(format: "%.\(unit.decimals)f", value)
    if unit.decimals > 0 {
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
    }
    return "\(text) \(unit.name)"
}

public func formatBytes(_ bytes: UInt64) -> String {
    formatBytes(Int64(clamping: bytes))
}

/// A 0 to 1 fraction as a whole percent: 0.714 becomes "71%".
public func formatPercent(_ fraction: Double) -> String {
    "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
}

/// Minutes as "3h 12m", "3h" or "45m".
public func formatMinutes(_ minutes: Int) -> String {
    let hours = minutes / 60
    let rest = minutes % 60
    if hours > 0 && rest > 0 { return "\(hours)h \(rest)m" }
    if hours > 0 { return "\(hours)h" }
    return "\(rest)m"
}
