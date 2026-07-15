import Foundation

struct ActiveSession: Identifiable, Sendable, Equatable {
    let pid: Int
    let project: String
    let runtimeSeconds: Int
    var id: Int { pid }

    /// Короткий формат: ≥ суток → "3d", иначе "2h 5m" (или "5m", если < часа).
    var runtime: String {
        let d = runtimeSeconds / 86400
        if d >= 1 { return "\(d)d" }
        let h = runtimeSeconds / 3600
        let m = (runtimeSeconds % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

// Best-effort скан активных сессий Claude Code через ps + lsof.
// Любая ошибка → пустой список, никогда не кидаем.
enum SessionScanner {

    static func scan() -> [ActiveSession] {
        guard let table = run("/bin/ps", ["-axo", "pid=,etime=,command="]) else { return [] }
        var sessions: [ActiveSession] = []
        for line in table.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = Int(parts[0]) else { continue }
            let etime = String(parts[1])
            let command = String(parts[2])
            guard isClaudeCLI(command) else { continue }
            let project = cwdProject(pid: pid) ?? "—"
            sessions.append(ActiveSession(pid: pid, project: project, runtimeSeconds: parseEtime(etime)))
        }
        return sessions
    }

    // ponytail: эвристика. Claude Code запускается как node с cli.js в пути ".claude".
    // Отсекаем сам ClaudeBar и всякие grep/обёртки. Ложняки — цена простоты, апгрейд при жалобах.
    static func isClaudeCLI(_ command: String) -> Bool {
        let c = command.lowercased()
        guard c.contains("claude") else { return false }
        if c.contains("claudebar") { return false }
        // node-процесс с cli.js в .claude, либо прямой бинарь claude
        if c.contains("cli.js") && c.contains(".claude") { return true }
        if c.contains("node") && c.contains("/claude") { return true }
        // прямой запуск бинаря `claude ...`
        let bin = (command.split(separator: " ").first.map(String.init) ?? "")
        if (bin as NSString).lastPathComponent == "claude" { return true }
        return false
    }

    /// Парсит etime из ps в секунды. Форматы: "SS", "MM:SS", "HH:MM:SS", "DD-HH:MM:SS".
    static func parseEtime(_ s: String) -> Int {
        var days = 0
        var rest = s
        if let dash = s.firstIndex(of: "-") {
            days = Int(s[..<dash]) ?? 0
            rest = String(s[s.index(after: dash)...])
        }
        let p = rest.split(separator: ":").map { Int($0) ?? 0 }
        var h = 0, m = 0, sec = 0
        switch p.count {
        case 3: h = p[0]; m = p[1]; sec = p[2]
        case 2: m = p[0]; sec = p[1]
        case 1: sec = p[0]
        default: break
        }
        return ((days * 24 + h) * 60 + m) * 60 + sec
    }

    private static func cwdProject(pid: Int) -> String? {
        guard let out = run("/usr/sbin/lsof", ["-p", "\(pid)", "-a", "-d", "cwd", "-Fn"]) else { return nil }
        for line in out.split(separator: "\n") where line.hasPrefix("n") {
            let path = String(line.dropFirst())
            let name = (path as NSString).lastPathComponent
            if !name.isEmpty { return name }
        }
        return nil
    }

    private static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
