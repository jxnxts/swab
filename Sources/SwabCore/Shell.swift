import Foundation

public enum Shell {
    public static let path = [
        "/opt/homebrew/bin", "/usr/local/bin", "/Applications/Docker.app/Contents/Resources/bin",
        "/usr/bin", "/bin", "/usr/sbin", "/sbin",
    ]

    public static func which(_ name: String) -> String? {
        if name.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
        return path.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    @discardableResult
    public static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 180) -> (status: Int32, output: String) {
        guard let exe = which(executable) else { return (-1, "\(executable) not found") }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: exe)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path.joined(separator: ":")
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return (-1, error.localizedDescription) }

        // Read while the process runs, or a chatty one fills the pipe and never exits.
        let output = Output()
        let reader = DispatchQueue(label: "swab.shell.reader")
        reader.async { output.data = pipe.fileHandleForReading.readDataToEndOfFile() }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            finished.wait()
        }
        reader.sync {}
        return (process.terminationStatus, String(decoding: output.data, as: UTF8.self))
    }

    /// Written on the reader queue and read only after `reader.sync` has drained it.
    private final class Output: @unchecked Sendable {
        var data = Data()
    }

    public static func appleScript(_ source: String) -> Bool {
        run("/usr/bin/osascript", ["-e", source]).status == 0
    }
}

/// Runs one shell command as root.
public enum Admin {
    public enum Method: Sendable {
        /// Already root: run the command as is.
        case direct
        /// Ask through sudo in the terminal the command was started from.
        case sudo
        /// Ask with the macOS password dialog. Works without a terminal.
        case dialog
    }

    public enum Outcome: Sendable {
        case done, cancelled, failed
    }

    public static func run(_ command: String, via method: Method) -> Outcome {
        switch method {
        case .direct:
            return Shell.run("/bin/sh", ["-c", command]).status == 0 ? .done : .failed
        case .sudo:
            return sudo(command)
        case .dialog:
            let escaped = command
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let result = Shell.run(
                "/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with administrator privileges"])
            if result.status == 0 { return .done }
            // -128 is AppleScript's "User canceled".
            return result.output.contains("-128") ? .cancelled : .failed
        }
    }

    /// sudo talks to the terminal by itself, so it inherits this process's input.
    /// Anything the command prints goes to stderr, which keeps stdout clean for --json.
    private static func sudo(_ command: String) -> Outcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["/bin/sh", "-c", command]
        process.standardOutput = FileHandle.standardError
        do { try process.run() } catch { return .failed }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? .done : .failed
    }
}
