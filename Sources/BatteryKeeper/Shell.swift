import Foundation

enum Shell {
    static let batt = "/opt/homebrew/bin/batt"
    static let brew = "/opt/homebrew/bin/brew"

    /// Runs a program and returns its exit code and combined stdout/stderr.
    @discardableResult
    static func run(_ path: String, _ args: [String] = []) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// Single-quotes a string for /bin/sh.
    static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Runs a shell command as root, showing the standard macOS password dialog. Must be called on the main thread.
    static func admin(_ command: String) -> (ok: Bool, out: String) {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with administrator privileges"
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            return (false, (error[NSAppleScript.errorMessage] as? String) ?? "\(error)")
        }
        return (true, result?.stringValue ?? "")
    }
}
