import Foundation

enum Shell {
    /// Esegue un comando e restituisce codice d'uscita e output (stdout + stderr, oppure solo stdout).
    @discardableResult
    static func run(_ executable: String, _ args: [String], includeStderr: Bool = true) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/local/go/bin", "\(home)/.local/bin",
                     "\(home)/.cargo/bin", "\(home)/go/bin", "/Applications/Docker.app/Contents/Resources/bin"]
            .joined(separator: ":")
        env["PATH"] = extra + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = includeStderr ? pipe : FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// Esegue un comando come amministratore: macOS chiede la password con il suo dialogo standard.
    static func runAsAdmin(_ executable: String, _ args: [String]) -> (status: Int32, output: String) {
        let command = ([executable] + args).map(shellQuote).joined(separator: " ")
        let script = "do shell script \(appleScriptQuote(command)) with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script])
    }

    private static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptQuote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func plist(_ executable: String, _ args: [String]) -> [String: Any]? {
        let result = run(executable, args)
        guard result.status == 0,
              let obj = try? PropertyListSerialization.propertyList(from: Data(result.output.utf8), format: nil)
        else { return nil }
        return obj as? [String: Any]
    }
}
