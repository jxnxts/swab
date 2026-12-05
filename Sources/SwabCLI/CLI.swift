import Foundation
import SwabCore

public enum CLI {
    /// Runs one invocation of swab and returns its exit status.
    public static func run(arguments: [String], console: Console, host: System) -> ExitCode {
        let invocation: Invocation
        do {
            invocation = try parse(arguments)
        } catch let error as UsageError {
            return usage(error, console: console)
        } catch {
            console.writeError("swab: \(error)\n")
            return .failure
        }

        let run = Run(
            console: console, host: host, json: invocation.json,
            style: Style(color: console.usesColor(noColorFlag: invocation.noColor)))
        do {
            switch invocation.command {
            case .help(let command):
                console.write(Help.text(for: command))
                return .ok
            case .version:
                console.write(invocation.json
                    ? encodeJSON(["name": SwabInfo.command, "version": SwabInfo.version])
                    : "swab \(SwabInfo.version)\n")
                return .ok
            case .status: return run.status()
            case .top(let sort, let limit): return run.top(sort: sort, limit: limit)
            case .clean(let request): return try run.clean(request)
            case .purge(let dryRun): return run.purge(dryRun: dryRun)
            case .autoQuit(let action): return try run.autoQuit(action)
            }
        } catch let error as UsageError {
            return usage(error, console: console)
        } catch let error as Failure {
            console.writeError("swab: \(error.message)\n")
            return .failure
        } catch {
            console.writeError("swab: \(error.localizedDescription)\n")
            return .failure
        }
    }

    private static func usage(_ error: UsageError, console: Console) -> ExitCode {
        let help = error.command.map { "swab help \($0.rawValue)" } ?? "swab help"
        console.writeError("swab: \(error.message)\nRun '\(help)' to see how it works.\n")
        return .usage
    }
}

/// Something went wrong that is not the caller's mistake.
struct Failure: Error {
    var message: String
}

struct Run {
    var console: Console
    var host: System
    var json: Bool
    var style: Style

    /// How to ask for root: not at all as root, with sudo in a terminal, with the macOS dialog otherwise.
    private var admin: Admin.Method {
        if host.isRoot { return .direct }
        return console.stdinIsTTY ? .sudo : .dialog
    }

    // MARK: status

    func status() -> ExitCode {
        let report = StatusReport(
            version: SwabInfo.version, cpu: CPUReport(host.cpu()), memory: MemoryReport(host.memory()),
            disk: DiskReport(host.disk()), battery: host.battery().map(BatteryReport.init))
        console.write(json ? encodeJSON(report) : Render.status(report, style: style))
        return .ok
    }

    // MARK: top

    func top(sort: ProcessSort, limit: Int) -> ExitCode {
        let processes = host.topProcesses(sort: sort, limit: limit).map(ProcessReport.init)
        let report = TopReport(sort: sort.rawValue, processes: processes)
        console.write(json ? encodeJSON(report) : Render.top(report, style: style))
        return .ok
    }

    // MARK: clean

    func clean(_ request: CleanRequest) throws -> ExitCode {
        let named = !request.categories.isEmpty
        let selected = Catalog.targets.filter { target in
            named ? request.categories.contains(target.id) : (request.all || target.defaultOn)
        }

        // Checked before measuring, which can take a while: is there a way to get a yes?
        if !request.dryRun && !request.yes && (json || !console.canAsk) {
            throw UsageError(
                "clean deletes files and cannot ask here. Pass --yes to delete, or --dry-run to only look",
                command: .clean)
        }

        // With categories named, only those are measured. Otherwise all of them, to show what --all adds.
        let measured = named ? selected : Catalog.targets
        var categories: [CleanCategoryReport] = []
        for target in measured {
            console.progress("Measuring \(target.title)…")
            let bytes = host.measure(target)
            categories.append(CleanCategoryReport(
                id: target.id, title: target.title, detail: target.detail, defaultOn: target.defaultOn,
                selected: selected.contains { $0.id == target.id },
                bytes: bytes, note: bytes == nil ? target.unmeasured : nil))
        }
        console.clearProgress()

        var report = CleanReport(
            mode: request.dryRun ? "dry-run" : "deleted", categories: categories,
            selectedBytes: categories.filter(\.selected).compactMap(\.bytes).reduce(0, +))

        if request.dryRun {
            if json {
                console.write(encodeJSON(report))
            } else {
                console.write(Render.cleanTable(report, showsOthers: !named && !request.all, style: style))
                console.write("\nNothing was deleted. This was a dry run.\n")
            }
            return .ok
        }

        let deletable = selected.filter { target in
            let bytes = categories.first { $0.id == target.id }?.bytes
            return (bytes ?? 0) > 0 || (bytes == nil && target.cleansUnmeasured)
        }
        if !json {
            console.write(Render.cleanTable(report, showsOthers: false, style: style))
        }
        guard !deletable.isEmpty else {
            report.freedBytes = 0
            console.write(json ? encodeJSON(report) : "\nThere is nothing to delete.\n")
            return .ok
        }

        if !request.yes {
            console.writeError("\n" + Render.cleanQuestion(report))
            let answer = console.readLine()?.trimmingCharacters(in: .whitespaces).lowercased()
            guard answer == "y" || answer == "yes" else {
                if answer == nil { console.writeError("\n") }
                console.write("Nothing was deleted.\n")
                return .cancelled
            }
        }

        let before = host.disk().free
        var freed: Int64 = 0
        for target in deletable {
            console.progress("Deleting \(target.title)…")
            let bytes = host.clean(target, admin: admin)
            freed += bytes
            if let index = report.categories.firstIndex(where: { $0.id == target.id }) {
                report.categories[index].freedBytes = bytes
            }
        }
        console.clearProgress()
        report.freedBytes = freed
        report.diskFreeBeforeBytes = before
        report.diskFreeAfterBytes = host.disk().free
        console.write(json ? encodeJSON(report) : "\n" + Render.cleanResult(report))
        return .ok
    }

    // MARK: purge

    func purge(dryRun: Bool) -> ExitCode {
        let before = host.memory()
        if dryRun {
            let report = PurgeReport(
                mode: "dry-run", cachedBeforeBytes: before.cached, cachedAfterBytes: nil, freedBytes: nil,
                memory: MemoryReport(before))
            console.write(json ? encodeJSON(report) : """
                The file cache holds \(formatBytes(before.cached)) of memory. A purge would flush most of it.
                Nothing was changed. This was a dry run.

                """)
            return .ok
        }

        switch host.purge(admin: admin) {
        case .done:
            break
        case .cancelled:
            console.writeError("swab: cancelled, nothing was changed\n")
            return .cancelled
        case .failed:
            console.writeError("swab: purge did not run. It needs an admin password.\n")
            return .failure
        }
        host.settle()
        let after = host.memory()
        let freed = before.cached > after.cached ? before.cached - after.cached : 0
        let report = PurgeReport(
            mode: "purged", cachedBeforeBytes: before.cached, cachedAfterBytes: after.cached, freedBytes: freed,
            memory: MemoryReport(after))
        console.write(json ? encodeJSON(report) : """
            Flushed \(formatBytes(freed)) of file cache from memory.
            \(Render.memoryLine(report.memory))

            """)
        return .ok
    }

    // MARK: unused

    func autoQuit(_ action: AutoQuitAction) throws -> ExitCode {
        let store = host.autoQuitStore
        var message: String?

        func change(_ edit: (inout AutoQuitSettings) -> Void) throws -> AutoQuitSettings {
            do {
                return try store.update(now: host.now, edit)
            } catch {
                throw Failure(message: "could not save the settings in \(store.settingsURL.path)")
            }
        }
        func resolve(_ queries: [String]) throws -> [AppIdentity] {
            try queries.map { query in
                if let app = host.findApp(query) { return app }
                // An id of an app that is not installed here can still go on a list.
                if query.contains("."), !query.contains(" ") { return AppIdentity(bundleID: query, name: query) }
                throw Failure(message: "no app named \"\(query)\". Use its name as Finder shows it, or its bundle id")
            }
        }
        func names(_ apps: [AppIdentity]) -> String {
            apps.map(\.name).joined(separator: ", ")
        }

        switch action {
        case .status:
            break

        case .setIdleQuit(let on):
            let settings = try change { $0.idleQuit = on }
            message = on
                ? "Quitting unused apps is on. An app left unused for \(AutoQuit.formatStep(settings.idleMinutes)) will be asked to quit."
                : "Quitting unused apps is off."

        case .setAfter(let minutes):
            let settings = try change { $0.idleMinutes = minutes }
            message = "An app left unused for \(AutoQuit.formatStep(minutes)) will be asked to quit."
            if !settings.idleQuit { message! += "\nQuitting unused apps is off. Turn it on with 'swab unused on'." }

        case .setLastWindowQuit(let on):
            _ = try change { $0.lastWindowQuit = on }
            message = on ? "An app will be asked to quit when its last window closes."
                : "Apps now stay open when their last window closes."

        case .setExcluded(let excluded, let queries, let lastWindow):
            let apps = try resolve(queries)
            for app in apps where excluded && !lastWindow && AutoQuit.isProtected(app.bundleID) {
                throw Failure(message: "\(app.name) is never quit, so it needs no exclusion")
            }
            _ = try change { settings in
                for app in apps { settings.setExcluded(excluded, app.bundleID, lastWindow: lastWindow) }
            }
            let stays = apps.count == 1 ? "stays" : "stay"
            switch (excluded, lastWindow) {
            case (true, false): message = "\(names(apps)) will stay open when unused."
            case (true, true): message = "\(names(apps)) will stay open without windows."
            case (false, false): message = "\(names(apps)) no longer \(stays) open when unused."
            case (false, true): message = "\(names(apps)) no longer \(stays) open without windows."
            }

        case .reset(let queries):
            guard let state = liveState(store) else {
                throw Failure(message: "Swab.app is not running, so there are no timers to restart")
            }
            let apps = queries.isEmpty
                ? state.apps.map { AppIdentity(bundleID: $0.bundleID, name: $0.name) }
                : try resolve(queries)
            for app in apps where !state.apps.contains(where: { $0.bundleID.caseInsensitiveCompare(app.bundleID) == .orderedSame }) {
                throw Failure(message: "\(app.name) is not running, so it has no timer")
            }
            let now = host.now
            _ = try change { settings in
                for app in apps { settings.timerResets[app.bundleID] = now }
            }
            message = queries.isEmpty ? "Restarted the timer of every app." : "Restarted the timer of \(names(apps))."
        }

        let report = autoQuitReport(store)
        if json {
            console.write(encodeJSON(report))
        } else if let message {
            console.write(message + "\n")
            if !report.agentRunning, report.idleQuit || report.lastWindowQuit {
                console.write("Swab.app is not running, so no app will be quit. Open it to start the timers.\n")
            } else if case .setLastWindowQuit(true) = action, report.accessibilityGranted == false {
                console.write(Render.accessibilityHint + "\n")
            }
        } else {
            var names: [String: String] = [:]
            for app in report.apps { names[app.bundleID] = app.name }
            for bundleID in report.idleExclusions + report.lastWindowExclusions where names[bundleID] == nil {
                names[bundleID] = host.appName(for: bundleID)
            }
            console.write(Render.autoQuit(report, names: names, style: style))
        }
        return .ok
    }

    /// The agent's state, or nil when Swab.app is not running.
    private func liveState(_ store: AutoQuitStore) -> AutoQuitState? {
        guard let state = store.loadState(), host.isRunning(pid: state.agentPID) else { return nil }
        return state
    }

    private func autoQuitReport(_ store: AutoQuitStore) -> AutoQuitReport {
        let settings = store.loadSettings()
        let state = liveState(store)
        let now = host.now
        let apps = (state?.apps ?? []).map { app -> AutoQuitAppReport in
            var label = "off"
            var left: Int?
            switch AutoQuit.standing(of: app, settings: settings, now: now) {
            case .off: break
            case .excluded: label = "excluded"
            case .inUse: label = "in-use"
            case .counting(let seconds):
                label = "counting"
                left = seconds
            }
            return AutoQuitAppReport(
                name: app.name, bundleID: app.bundleID, state: label,
                idleSeconds: Int(AutoQuit.idleTime(of: app, settings: settings, now: now)), secondsLeft: left,
                excludedFromIdleQuit: settings.excludesFromIdleQuit(app.bundleID),
                excludedFromLastWindowQuit: settings.excludesFromLastWindowQuit(app.bundleID))
        }
        return AutoQuitReport(
            agentRunning: state != nil, idleQuit: settings.idleQuit, idleMinutes: settings.idleMinutes,
            idleExclusions: settings.idleExclusions, lastWindowQuit: settings.lastWindowQuit,
            lastWindowExclusions: settings.lastWindowExclusions,
            accessibilityGranted: state?.accessibilityGranted, apps: apps)
    }
}
