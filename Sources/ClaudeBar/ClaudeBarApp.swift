import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UsageModel.shared.start()   // фоновый поллинг с момента запуска, до первого клика
        _ = Updater.shared          // старт Sparkle: фоновые проверки обновлений по расписанию
    }
}

@main
struct ClaudeBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var model = UsageModel.shared

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model)
        } label: {
            // HStack показывает и кастомную иконку, и текст. (Text-интерполяция рендерит только
            // SF Symbol, а произвольный Image(nsImage:) — нет; Label схлопывается до одной иконки.)
            HStack(spacing: 3) {
                Self.iconImage
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: Self.iconHeight)   // ← крути это число под вес соседних иконок
                Text(model.menuText)
            }
            .foregroundStyle(tint)
        }
        .menuBarExtraStyle(.window)
    }

    /// Высота иконки в строке меню. Меню-бар — ~22pt, значок обычно ~18pt. Подгони под соседей.
    private static let iconHeight: CGFloat = 18

    /// Кастомная иконка Resources/MenuBarIcon.{pdf|png}. Template → тинтуется по порогам.
    /// Нет файла → SF Symbol bolt.fill как запас. Итоговый размер задаёт .frame выше.
    private static let iconImage: Image = {
        for ext in ["pdf", "png"] {
            if let url = Bundle.module.url(forResource: "MenuBarIcon", withExtension: ext),
               let ns = NSImage(contentsOf: url) {
                ns.isTemplate = true
                return Image(nsImage: ns)
            }
        }
        return Image(systemName: "bolt.fill")
    }()

    private var tint: Color {
        switch model.level {
        case .normal:   return .primary
        case .warn:     return .yellow
        case .critical: return .red
        case .stale:    return .secondary
        }
    }
}
