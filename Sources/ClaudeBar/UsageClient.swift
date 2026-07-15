import Foundation

// MARK: - Реальная схема ответа GET /api/oauth/usage (зафиксирована 2026-07-14)
//
// Заголовки запроса:
//   Authorization: Bearer <accessToken из Keychain "Claude Code-credentials">
//   anthropic-beta: oauth-2025-04-20
//
// Ответ (усечённо, лишние поля игнорируем):
// {
//   "five_hour":  { "utilization": 0.0,  "resets_at": null },          // legacy-блоки, не используем
//   "seven_day":  { "utilization": 10.0, "resets_at": "2026-07-19T23:00:00.043354+00:00" },
//   "seven_day_opus": null,
//   "limits": [                                                          // <-- источник истины (как в /usage)
//     { "kind": "session",       "group": "session", "percent": 0,  "severity": "normal",
//       "resets_at": null,                    "scope": null,                 "is_active": false },
//     { "kind": "weekly_all",    "group": "weekly",  "percent": 10, "severity": "normal",
//       "resets_at": "2026-07-19T23:00:00...", "scope": null,                 "is_active": true  },
//     { "kind": "weekly_scoped", "group": "weekly",  "percent": 2,  "severity": "normal",
//       "resets_at": "2026-07-19T23:00:00...",
//       "scope": { "model": { "id": null, "display_name": "Fable" }, "surface": null },
//       "is_active": false }
//   ]
// }
//
// Парсер терпимый: percent может отсутствовать, resets_at быть null, весь limits — пустым.
// Всё лишнее игнорируется, отсутствие блока — не краш.

// MARK: - Нормализованные модели (их же кэшируем в UserDefaults)

struct UsageLimit: Codable, Identifiable, Sendable, Equatable {
    let kind: String
    let group: String
    let percent: Double
    let severity: String
    let resetsAtRaw: String?
    let scopeName: String?
    let isActive: Bool

    var id: String { kind + "|" + (scopeName ?? "") }
    var resetsAt: Date? { ClaudeDate.parse(resetsAtRaw) }

    /// Подпись бара из двух частей: основная («Week») и приглушённое уточнение («all models»).
    var titleMain: String {
        switch kind {
        case "session":                     return "Session"
        case "weekly_all", "weekly_scoped": return "Week"
        default: return kind.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
    var titleSuffix: String? {
        switch kind {
        case "session":       return "5h"
        case "weekly_all":    return "all models"
        case "weekly_scoped": return scopeName ?? "scoped"
        default:              return scopeName
        }
    }

    /// Однострочная подпись (нотификации, тесты).
    var title: String { titleSuffix.map { "\(titleMain) (\($0))" } ?? titleMain }
}

struct UsageSnapshot: Codable, Sendable, Equatable {
    let limits: [UsageLimit]
    let fetchedAt: Date

    /// Лимит 5-часовой сессии — то, что показываем в самой строке меню.
    var session: UsageLimit? { limits.first { $0.kind == "session" } }
}

// MARK: - Ошибки

enum UsageError: Error, Equatable {
    case noCredentials       // нет записи в Keychain / нет токена
    case unauthorized        // 401, токен протух
    case rateLimited         // 429, слишком часто дёргаем API
    case network(String)     // нет сети / таймаут / прочее
    case badResponse         // не 200 и не 401
    case decode(String)      // схема не распарсилась
}

// MARK: - Клиент

struct UsageClient: Sendable {
    var urlString = "https://api.anthropic.com/api/oauth/usage"

    /// Читаем токен из Keychain через `security` (только чтение, refresh делает сам Claude Code).
    static func readAccessToken() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return nil }
        return token
    }

    func fetch() async throws -> UsageSnapshot {
        guard let token = Self.readAccessToken() else { throw UsageError.noCredentials }
        guard let url = URL(string: urlString) else { throw UsageError.network("bad url") }

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")

        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw UsageError.network(error.localizedDescription)
        }

        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw UsageError.unauthorized }
        if code == 429 { throw UsageError.rateLimited }
        guard code == 200 else { throw UsageError.badResponse }

        return try Self.parse(data)
    }

    /// Отдельная чистая функция парсинга — её же гоняют unit-тесты на фикстуре.
    static func parse(_ data: Data) throws -> UsageSnapshot {
        do {
            let raw = try JSONDecoder().decode(RawUsage.self, from: data)
            let limits: [UsageLimit] = (raw.limits ?? []).map { l in
                UsageLimit(
                    kind: l.kind ?? "unknown",
                    group: l.group ?? "unknown",
                    percent: l.percent ?? 0,
                    severity: l.severity ?? "normal",
                    resetsAtRaw: l.resets_at,
                    scopeName: l.scope?.model?.display_name,
                    isActive: l.is_active ?? false
                )
            }
            return UsageSnapshot(limits: limits, fetchedAt: Date())
        } catch {
            throw UsageError.decode(String(describing: error))
        }
    }

    // Сырые Decodable-структуры под snake_case ответа.
    private struct RawUsage: Decodable {
        let limits: [RawLimit]?
    }
    private struct RawLimit: Decodable {
        let kind: String?
        let group: String?
        let percent: Double?
        let severity: String?
        let resets_at: String?
        let is_active: Bool?
        let scope: RawScope?
    }
    private struct RawScope: Decodable {
        struct RawModel: Decodable { let display_name: String? }
        let model: RawModel?
    }
}

// MARK: - Разбор дат

enum ClaudeDate {
    // "2026-07-19T23:00:00.043354+00:00" — ISO8601 с дробными секундами и смещением.
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return withFraction.date(from: s) ?? plain.date(from: s)
    }

    /// "just now", "4m ago", "2h ago", "3d ago" — как «Last updated» у Claude.
    static func ago(from date: Date, now: Date = Date()) -> String {
        let s = Int(now.timeIntervalSince(date))
        if s < 5 { return "just now" }
        if s < 60 { return "\(s)s ago" }
        let m = s / 60
        if m < 60 { return "\(m)m ago" }
        let h = m / 60
        if h < 24 { return "\(h)h ago" }
        return "\(h / 24)d ago"
    }

    /// "4d 8h", "2h 13m", "12m", "now" — компактное «сбросится через».
    /// Больше суток — дни и часы, меньше — часы и минуты.
    static func relative(to date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let secs = Int(date.timeIntervalSince(now))
        if secs <= 0 { return "now" }
        let h = secs / 3600, m = (secs % 3600) / 60
        if h >= 24 { return "\(h / 24)d \(h % 24)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }
}
