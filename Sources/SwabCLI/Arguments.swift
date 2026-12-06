import Foundation
import SwabCore

public enum CommandName: String, CaseIterable, Sendable {
    case status, top, clean, purge, unused

    /// The command was called autoquit before it was renamed. The old name still works.
    static let aliases: [String: CommandName] = ["autoquit": .unused]

    init?(typed text: String) {
        guard let name = CommandName(rawValue: text) ?? Self.aliases[text] else { return nil }
        self = name
    }
}

public struct CleanRequest: Equatable, Sendable {
    /// Category ids in catalog order. Empty means "the ones that are on by default".
    public var categories: [String] = []
    public var all = false
    public var dryRun = false
    public var yes = false

    public init(categories: [String] = [], all: Bool = false, dryRun: Bool = false, yes: Bool = false) {
        self.categories = categories
        self.all = all
        self.dryRun = dryRun
        self.yes = yes
    }
}

public enum AutoQuitAction: Equatable, Sendable {
    case status
    case setIdleQuit(Bool)
    case setAfter(minutes: Int)
    case setLastWindowQuit(Bool)
    /// Adds apps to an exclusion list, or with `excluded` false takes them off it.
    case setExcluded(Bool, apps: [String], lastWindow: Bool)
    /// Restarts the idle timer of these apps, or of every app when the list is empty.
    case reset(apps: [String])
}

public enum Command: Equatable, Sendable {
    case help(CommandName?)
    case version
    case status
    case top(sort: ProcessSort, limit: Int)
    case clean(CleanRequest)
    case purge(dryRun: Bool)
    case autoQuit(AutoQuitAction)
}

public struct Invocation: Equatable, Sendable {
    public var command: Command
    public var json = false
    public var noColor = false

    public init(command: Command, json: Bool = false, noColor: Bool = false) {
        self.command = command
        self.json = json
        self.noColor = noColor
    }
}

public struct UsageError: Error, Equatable {
    public var message: String
    /// The command whose help explains the mistake, when one was recognized.
    public var command: CommandName?

    public init(_ message: String, command: CommandName? = nil) {
        self.message = message
        self.command = command
    }
}

private enum Option: String {
    case json, noColor = "no-color", help, version, sort, limit, all, dryRun = "dry-run", yes
    case lastWindow = "last-window"

    static let short: [Character: Option] = ["h": .help, "V": .version, "n": .limit, "a": .all, "y": .yes]

    var takesValue: Bool { self == .sort || self == .limit }

    /// How the option was typed, for error messages.
    var display: String { "--\(rawValue)" }
}

private let global: Set<Option> = [.json, .noColor, .help, .version]

private func allowed(for command: CommandName) -> Set<Option> {
    switch command {
    case .status: global
    case .top: global.union([.sort, .limit])
    case .clean: global.union([.all, .dryRun, .yes])
    case .purge: global.union([.dryRun])
    case .unused: global.union([.lastWindow])
    }
}

public func parse(_ arguments: [String]) throws -> Invocation {
    var flags: Set<Option> = []
    var values: [Option: String] = [:]
    var positional: [String] = []

    var index = 0
    while index < arguments.count {
        let token = arguments[index]
        index += 1

        if token == "--" {
            positional.append(contentsOf: arguments[index...])
            break
        }

        let option: Option
        var inlineValue: String?
        if token.hasPrefix("--") {
            var name = String(token.dropFirst(2))
            if let equals = name.firstIndex(of: "=") {
                inlineValue = String(name[name.index(after: equals)...])
                name = String(name[..<equals])
            }
            guard let known = Option(rawValue: name) else {
                throw UsageError("unknown option --\(name)", command: commandName(in: positional))
            }
            option = known
        } else if token.hasPrefix("-"), token.count == 2, let known = Option.short[token.last!] {
            option = known
        } else if token.hasPrefix("-"), token.count > 1 {
            throw UsageError("unknown option \(token)", command: commandName(in: positional))
        } else {
            positional.append(token)
            continue
        }

        if option.takesValue {
            if let inlineValue {
                values[option] = inlineValue
            } else if index < arguments.count, !arguments[index].hasPrefix("-") {
                values[option] = arguments[index]
                index += 1
            } else {
                throw UsageError("\(token) needs a value", command: commandName(in: positional))
            }
        } else if inlineValue != nil {
            throw UsageError("\(option.display) does not take a value", command: commandName(in: positional))
        }
        flags.insert(option)
    }

    var invocation = Invocation(command: .help(nil))
    invocation.json = flags.contains(.json)
    invocation.noColor = flags.contains(.noColor)

    guard let first = positional.first else {
        invocation.command = flags.contains(.version) && !flags.contains(.help) ? .version : .help(nil)
        return invocation
    }
    let rest = Array(positional.dropFirst())

    if first == "help" {
        guard rest.count <= 1 else { throw UsageError("help takes one command name") }
        invocation.command = .help(try rest.first.map(named))
        return invocation
    }
    if first == "version" {
        invocation.command = .version
        return invocation
    }

    let name = try named(first)
    if flags.contains(.help) {
        invocation.command = .help(name)
        return invocation
    }
    if flags.contains(.version) {
        invocation.command = .version
        return invocation
    }
    if let stray = flags.subtracting(allowed(for: name)).map(\.display).sorted().first {
        throw UsageError("\(stray) is not an option of \(name.rawValue)", command: name)
    }

    switch name {
    case .status:
        try rejectArguments(rest, for: name)
        invocation.command = .status
    case .top:
        try rejectArguments(rest, for: name)
        invocation.command = .top(sort: try sort(values[.sort]), limit: try limit(values[.limit]))
    case .clean:
        var request = CleanRequest()
        request.categories = try categories(rest)
        request.all = flags.contains(.all)
        request.dryRun = flags.contains(.dryRun)
        request.yes = flags.contains(.yes)
        if request.dryRun && request.yes {
            throw UsageError("--dry-run and --yes cannot be used together", command: name)
        }
        invocation.command = .clean(request)
    case .purge:
        try rejectArguments(rest, for: name)
        invocation.command = .purge(dryRun: flags.contains(.dryRun))
    case .unused:
        invocation.command = .autoQuit(try autoQuitAction(rest, lastWindow: flags.contains(.lastWindow)))
    }
    return invocation
}

private func autoQuitAction(_ words: [String], lastWindow: Bool) throws -> AutoQuitAction {
    func usage(_ message: String) -> UsageError { UsageError(message, command: .unused) }
    func switchValue(_ word: String?, for name: String) throws -> Bool {
        switch word {
        case "on": return true
        case "off": return false
        default: throw usage("\(name) takes on or off")
        }
    }

    let verb = words.first ?? "status"
    let rest = Array(words.dropFirst())
    let takesLastWindow = verb == "exclude" || verb == "include"
    if lastWindow && !takesLastWindow {
        throw usage("--last-window goes with exclude or include")
    }

    switch verb {
    case "status", "on", "off":
        if let extra = rest.first { throw usage("unused \(verb) takes no arguments, got \"\(extra)\"") }
        return verb == "status" ? .status : .setIdleQuit(verb == "on")
    case "after":
        guard rest.count == 1, let minutes = AutoQuit.parseStep(rest[0]) else {
            throw usage("unused after takes one of \(AutoQuit.stepList)")
        }
        return .setAfter(minutes: minutes)
    case "last-window":
        guard rest.count <= 1 else { throw usage("unused last-window takes on or off") }
        return .setLastWindowQuit(try switchValue(rest.first, for: "unused last-window"))
    case "exclude", "include":
        guard !rest.isEmpty else { throw usage("unused \(verb) needs an app name or bundle id") }
        return .setExcluded(verb == "exclude", apps: rest, lastWindow: lastWindow)
    case "reset":
        return .reset(apps: rest)
    default:
        throw usage("unused has no command \"\(verb)\"")
    }
}

private func commandName(in positional: [String]) -> CommandName? {
    positional.first.flatMap(CommandName.init(typed:))
}

private func named(_ text: String) throws -> CommandName {
    guard let name = CommandName(typed: text) else {
        throw UsageError("unknown command \"\(text)\"")
    }
    return name
}

private func rejectArguments(_ rest: [String], for name: CommandName) throws {
    if let extra = rest.first {
        throw UsageError("\(name.rawValue) takes no arguments, got \"\(extra)\"", command: name)
    }
}

private func sort(_ value: String?) throws -> ProcessSort {
    switch value?.lowercased() {
    case nil, "memory", "mem": return .memory
    case "cpu": return .cpu
    default: throw UsageError("--sort takes memory or cpu", command: .top)
    }
}

private func limit(_ value: String?) throws -> Int {
    guard let value else { return 10 }
    guard let number = Int(value), (1...100).contains(number) else {
        throw UsageError("--limit takes a number from 1 to 100", command: .top)
    }
    return number
}

/// Checks the names against the catalog and returns them in catalog order, without repeats.
private func categories(_ names: [String]) throws -> [String] {
    let known = Catalog.targets.map(\.id)
    for name in names where !known.contains(name) {
        throw UsageError(
            "unknown category \"\(name)\". Categories: \(known.joined(separator: ", "))", command: .clean)
    }
    return known.filter(names.contains)
}
