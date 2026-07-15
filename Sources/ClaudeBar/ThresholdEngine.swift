import Foundation

// Чистая логика уведомлений: (старое состояние + новый снапшот) → (новое состояние, что отправить).
// Никаких сайд-эффектов — легко тестировать. UNUserNotificationCenter дёргает уже Notifier.
//
// Пороги считаем по лимиту 5-часовой сессии, «в рамках окна». Окно идентифицируем по resets_at
// сессии: сменился resets_at → новое окно → пороги сбрасываются, и если в прошлом окне что-то было
// использовано (percent > 0) — шлём «сессия обнулилась».

enum UsageAlert: Equatable {
    case threshold(Int)     // пересечён порог 80 или 95
    case sessionReset       // 5-часовое окно обнулилось
}

struct ThresholdState: Codable, Equatable {
    var windowId: String? = nil        // resets_at текущего окна сессии (nil = сессия неактивна)
    var fired: [Int] = []              // отстрелянные пороги в этом окне
    var lastPercent: Double = 0        // последний percent сессии
}

enum ThresholdEngine {
    static let thresholds = [80, 95]

    /// Стабильный идентификатор окна. resets_at сервер отдаёт с джиттером в доли секунды
    /// (19:30:00.124 → 19:29:59.538 между запросами), поэтому сырую строку использовать нельзя —
    /// иначе каждое окно «меняется» на каждом поллинге. Округляем границу до минуты.
    /// Не-дату (тесты/легаси) пропускаем как есть.
    static func windowKey(_ raw: String?) -> String {
        guard let raw else { return "idle" }
        if let d = ClaudeDate.parse(raw) {
            return String(Int((d.timeIntervalSince1970 / 60).rounded()))
        }
        return raw
    }

    static func evaluate(state: ThresholdState, snapshot: UsageSnapshot) -> (ThresholdState, [UsageAlert]) {
        guard let session = snapshot.session else {
            return (state, [])   // нет данных о сессии — молчим
        }
        let newWindow = windowKey(session.resetsAtRaw)
        let percent = session.percent
        var alerts: [UsageAlert] = []
        var new = state

        if state.windowId != newWindow {
            // Смена окна. Если в прошлом что-то жгли — это сброс лимита.
            if state.windowId != nil && state.lastPercent > 0 {
                alerts.append(.sessionReset)
            }
            new.windowId = newWindow
            new.fired = []
        }

        // Пороги, которые пересекли сейчас и ещё не отстреляли в этом окне.
        for t in thresholds where percent >= Double(t) && !new.fired.contains(t) {
            new.fired.append(t)
            alerts.append(.threshold(t))
        }

        new.lastPercent = percent
        return (new, alerts)
    }
}
