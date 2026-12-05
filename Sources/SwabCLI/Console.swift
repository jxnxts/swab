import Foundation

public enum ExitCode: Int32, Sendable {
    case ok = 0
    case failure = 1
    case usage = 2
    case cancelled = 3
}

/// Everything a command reads from or writes to, so tests can stand in for the terminal.
public struct Console {
    public var write: (String) -> Void
    public var writeError: (String) -> Void
    public var readLine: () -> String?
    public var stdinIsTTY: Bool
    public var stdoutIsTTY: Bool
    public var stderrIsTTY: Bool
    public var environment: [String: String]

    public init(
        write: @escaping (String) -> Void,
        writeError: @escaping (String) -> Void,
        readLine: @escaping () -> String?,
        stdinIsTTY: Bool,
        stdoutIsTTY: Bool,
        stderrIsTTY: Bool,
        environment: [String: String]
    ) {
        self.write = write
        self.writeError = writeError
        self.readLine = readLine
        self.stdinIsTTY = stdinIsTTY
        self.stdoutIsTTY = stdoutIsTTY
        self.stderrIsTTY = stderrIsTTY
        self.environment = environment
    }

    public static func standard() -> Console {
        Console(
            write: { FileHandle.standardOutput.write(Data($0.utf8)) },
            writeError: { FileHandle.standardError.write(Data($0.utf8)) },
            readLine: { Swift.readLine() },
            stdinIsTTY: isatty(STDIN_FILENO) == 1,
            stdoutIsTTY: isatty(STDOUT_FILENO) == 1,
            stderrIsTTY: isatty(STDERR_FILENO) == 1,
            environment: ProcessInfo.processInfo.environment)
    }

    /// Color only for a person at a terminal: off in pipes, with NO_COLOR set, and on dumb terminals.
    func usesColor(noColorFlag: Bool) -> Bool {
        guard !noColorFlag, stdoutIsTTY else { return false }
        if let noColor = environment["NO_COLOR"], !noColor.isEmpty { return false }
        return environment["TERM"] != "dumb"
    }

    /// True when swab can put a question to the person who started it.
    var canAsk: Bool { stdinIsTTY && stderrIsTTY }

    /// A status line on stderr that the next one overwrites. Silent when stderr is not a terminal.
    func progress(_ text: String) {
        guard stderrIsTTY else { return }
        writeError("\r\u{1B}[2K\(text)")
    }

    func clearProgress() {
        guard stderrIsTTY else { return }
        writeError("\r\u{1B}[2K")
    }
}
