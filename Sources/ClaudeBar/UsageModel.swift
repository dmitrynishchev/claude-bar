import Foundation
import Observation
import ServiceManagement

enum UsageStatus: Equatable {
    case loading
    case ok
    case offline          // сеть/таймаут/битая схема → показываем кэш
    case rateLimited      // 429, API попросил притормозить
    case unauthorized     // 401, токен протух
    case noCredentials    // нет записи в Keychain
}

@MainActor
@Observable
final class UsageModel {
    static let shared = UsageModel()

    // Данные
    private(set) var snapshot: UsageSnapshot?      // последние валидные данные (из кэша или сети)
    private(set) var sessions: [ActiveSession] = []
    private(set) var status: UsageStatus = .loading

    // Пороговое состояние (персистентно)
    private var thresholdState = ThresholdState()

    private let client = UsageClient()
    private var timer: Timer?
    private var fast = false

    private let defaults = UserDefaults.standard
    private let snapshotKey = "cachedSnapshot"
    private let thresholdKey = "thresholdState"

    init() {
        loadCache()
    }

    // MARK: - Строка меню

    /// Процент 5-часовой сессии для строки меню (nil если данных нет).
    var menuPercent: Int? {
        guard let p = snapshot?.session?.percent else { return nil }
        return Int(p.rounded())
    }

    enum Level { case normal, warn, critical, stale }
    var level: Level {
        if status == .noCredentials { return .stale }
        guard status == .ok, let p = menuPercent else { return .stale }
        if p >= 95 { return .critical }
        if p >= 80 { return .warn }
        return .normal
    }

    var menuText: String {
        // Показываем кэшированный процент при всех «мягких» статусах; жёсткое «—» только когда данных нет.
        guard let p = menuPercent, status != .noCredentials else { return "—" }
        return "\(p)%"
    }

    // MARK: - Поллинг

    func start() {
        Notifier.requestAuthorization()
        refresh()
        scheduleTimer()
    }

    func setPopoverOpen(_ open: Bool) {
        fast = open
        scheduleTimer()
        if open { refresh() }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let interval: TimeInterval = fast ? 10 : 60
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        Task { await refreshAsync() }
    }

    private func refreshAsync() async {
        // 1. Лимиты
        do {
            let snap = try await client.fetch()
            apply(snap)
        } catch let e as UsageError {
            applyError(e)
        } catch {
            applyError(.network("\(error)"))
        }
        // 2. Активные сессии (best-effort, вне main-потока)
        sessions = await Task.detached { SessionScanner.scan() }.value
    }

    private func apply(_ snap: UsageSnapshot) {
        snapshot = snap
        status = .ok
        persistSnapshot(snap)

        let (newState, alerts) = ThresholdEngine.evaluate(state: thresholdState, snapshot: snap)
        thresholdState = newState
        persistThreshold()
        if !alerts.isEmpty { Notifier.send(alerts) }
    }

    private func applyError(_ e: UsageError) {
        switch e {
        case .noCredentials: status = .noCredentials
        case .unauthorized:  status = .unauthorized
        case .rateLimited:   status = .rateLimited
        default:             status = .offline
        }
        // snapshot оставляем как есть — показываем кэш.
    }

    // MARK: - Автозапуск

    // Хранимое, а не computed: @Observable отслеживает только stored-свойства,
    // computed-геттер поверх SMAppService не дёргал перерисовку свитча.
    var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch { /* ponytail: тумблер best-effort, ошибку глотаем */ }
        }
    }

    // MARK: - Кэш

    private func loadCache() {
        if let d = defaults.data(forKey: snapshotKey),
           let snap = try? JSONDecoder().decode(UsageSnapshot.self, from: d) {
            snapshot = snap
        }
        if let d = defaults.data(forKey: thresholdKey),
           let st = try? JSONDecoder().decode(ThresholdState.self, from: d) {
            thresholdState = st
        }
    }

    private func persistSnapshot(_ snap: UsageSnapshot) {
        if let d = try? JSONEncoder().encode(snap) { defaults.set(d, forKey: snapshotKey) }
    }
    private func persistThreshold() {
        if let d = try? JSONEncoder().encode(thresholdState) { defaults.set(d, forKey: thresholdKey) }
    }
}
