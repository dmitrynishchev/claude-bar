import Foundation
import UserNotifications

// Обёртка над UNUserNotificationCenter. Работает только если приложение собрано как .app bundle
// с Info.plist и подписано (даже ad-hoc `codesign -s -`) — это делает build-app.sh.
@MainActor
enum Notifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func send(_ alerts: [UsageAlert]) {
        let center = UNUserNotificationCenter.current()
        for alert in alerts {
            let content = UNMutableNotificationContent()
            switch alert {
            case .threshold(95):
                content.title = "Claude: лимит почти исчерпан"
                content.body = "5-часовая сессия израсходована на 95%."
                content.sound = .default
            case .threshold(let p):
                content.title = "Claude: \(p)% лимита"
                content.body = "5-часовая сессия израсходована на \(p)%."
                content.sound = .default
            case .sessionReset:
                content.title = "Claude: лимит обнулился"
                content.body = "5-часовое окно сброшено — можно работать дальше."
                content.sound = .default
            }
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            center.add(req)
        }
    }
}
