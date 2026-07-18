import Sparkle

// Обёртка над Sparkle. Создаётся при запуске (AppDelegate) с startingUpdater: true —
// это и включает фоновые проверки по расписанию (SUScheduledCheckInterval в Info.plist).
// Работает только из подписанного .app с встроенным Sparkle.framework (см. build-app.sh).
@MainActor
final class Updater {
    static let shared = Updater()

    private let controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    private init() {}

    /// Ручная проверка «Check for Updates» из поповера. Сам показывает UI Sparkle.
    func checkForUpdates() { controller.updater.checkForUpdates() }
}
