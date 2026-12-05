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
        guard let exe = which(executable) else { return (-1, "\(executable) não encontrado") }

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

        var data = Data()
        let reader = DispatchQueue(label: "faxina.shell.reader")
        reader.async { data = pipe.fileHandleForReading.readDataToEndOfFile() }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            finished.wait()
        }
        reader.sync {}
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    public static func appleScript(_ source: String) -> Bool {
        run("/usr/bin/osascript", ["-e", source]).status == 0
    }
}
