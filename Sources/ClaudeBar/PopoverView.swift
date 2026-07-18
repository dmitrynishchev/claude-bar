import SwiftUI

// Цвета из Figma-макета (node 62:26).
private let accentBlue = Color(red: 0, green: 136 / 255, blue: 1)          // #0088FF
private let accentRed  = Color(red: 1, green: 56 / 255, blue: 60 / 255)    // #FF383C

struct PopoverView: View {
    @Bindable var model: UsageModel
    @State private var hoveredPID: Int?
    @State private var sessionsRowHovered = false
    @State private var sessionsPopoverHovered = false
    @State private var sessionsPopoverShown = false
    @State private var launchRowHovered = false
    @State private var updatesRowHovered = false
    @State private var quitRowHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                statusBanner
                limitsSection
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                sessionsRow
                launchRow
                updatesRow
                quitRow
            }
            .padding(20)
            WalkingOctopus()
        }
        .frame(width: 300)
        // Непрозрачный фон как в макете: на дефолтном материале попапа
        // 8%-я синяя дорожка выглядит серой.
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear { model.setPopoverOpen(true) }
        .onDisappear {
            model.setPopoverOpen(false)
            sessionsPopoverShown = false   // не оставляем панельку сессий висеть без окна
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text("Claude Usage")
                .font(.system(size: 15, weight: .medium))
                .tracking(-0.3)
            Spacer()
            // Текст «когда обновлялось» — он же кнопка рефреша (как в интерфейсе Claude).
            Button { model.refresh() } label: {
                HStack(spacing: 4) {
                    Text(updatedText)
                    if let reason = reasonText {
                        Text("· \(reason)").foregroundStyle(.tertiary)
                    }
                    Image(systemName: "arrow.clockwise")
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Обновить")
        }
    }

    private var updatedText: String {
        guard let d = model.snapshot?.fetchedAt else { return "no data" }
        return ClaudeDate.ago(from: d)
    }

    // Почему последнее обновление не обновило данные (auth-случаи показывает баннер).
    private var reasonText: String? {
        switch model.status {
        case .rateLimited: return "rate limited"
        case .offline:     return "offline"
        default:           return nil
        }
    }

    // MARK: Status

    @ViewBuilder private var statusBanner: some View {
        // Только actionable-статусы. Временные (rate-limit/оффлайн/загрузка) не показываем —
        // свежесть данных видно по тексту-кнопке в шапке.
        switch model.status {
        case .noCredentials:
            banner("Claude Code не залогинен", "person.crop.circle.badge.xmark")
        case .unauthorized:
            banner("Токен протух — запусти Claude Code, он обновит токен", "key.slash")
        default:
            EmptyView()
        }
    }

    private func banner(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(text).font(.system(size: 12))
        }
        .foregroundStyle(.secondary)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Limits

    @ViewBuilder private var limitsSection: some View {
        if let limits = model.snapshot?.limits, !limits.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(limits) { LimitBar(limit: $0) }
            }
        } else {
            Text("Нет данных о лимитах")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Menu rows

    private var sessionsRow: some View {
        HStack {
            rowLabel("apple.terminal.on.rectangle", "Active sessions")
            Spacer()
            HStack(spacing: 6) {
                Text("\(model.sessions.count)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .background(rowHighlight(sessionsRowHovered))
        .onHover { h in
            sessionsRowHovered = h
            updateSessionsPopover()
        }
        .background(AnchoredPanel(isPresented: $sessionsPopoverShown, gap: 4) {
            sessionsPopoverContent
        })
    }

    // Подсветка пункта по ховеру, как в системном виджете погоды: скруглённая плашка
    // чуть шире контента (минусовые отступы — ряды остаются на своих местах).
    private func rowHighlight(_ on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.primary.opacity(on ? 0.07 : 0))
            .padding(.vertical, -5)
            .padding(.horizontal, -8)
    }

    // Ховер-попап живёт, пока курсор над строкой или над самим попапом;
    // задержка гасит мерцание при перелёте курсора через зазор между ними.
    private func updateSessionsPopover() {
        if sessionsRowHovered || sessionsPopoverHovered {
            if !model.sessions.isEmpty { sessionsPopoverShown = true }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                if !sessionsRowHovered && !sessionsPopoverHovered {
                    sessionsPopoverShown = false
                }
            }
        }
    }

    private var sessionsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(model.sessions) { s in sessionRow(s) }
        }
        .padding(10)
        .frame(width: 260)
        .padding(.leading, 8)   // место под стрелку-указатель
        .background(.regularMaterial, in: SessionsBubble())
        .onHover { h in
            sessionsPopoverHovered = h
            updateSessionsPopover()
        }
    }

    private func sessionRow(_ s: ActiveSession) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(s.project).font(.system(size: 12)).lineLimit(1)
            Spacer(minLength: 8)
            Text(s.runtime)
                .font(.system(size: 12)).monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(hoveredPID == s.pid ? 0.06 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hoveredPID = $0 ? s.pid : (hoveredPID == s.pid ? nil : hoveredPID) }
    }

    private var launchRow: some View {
        HStack {
            rowLabel("play.circle", "Launch at login")
            Spacer()
            // Кастомный свитч: системный NSSwitch игнорирует .tint и красится в акцент системы.
            BlueSwitch(isOn: $model.launchAtLogin)
        }
        .contentShape(Rectangle())
        .background(rowHighlight(launchRowHovered))
        .onHover { launchRowHovered = $0 }
    }

    private var updatesRow: some View {
        Button { Updater.shared.checkForUpdates() } label: {
            rowLabel("arrow.down.circle", "Check for updates")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(rowHighlight(updatesRowHovered))
        .onHover { updatesRowHovered = $0 }
    }

    private var quitRow: some View {
        Button { NSApplication.shared.terminate(nil) } label: {
            rowLabel("power", "Quit app")
                .foregroundStyle(accentRed)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(rowHighlight(quitRowHovered))
        .onHover { quitRowHovered = $0 }
    }

    private func rowLabel(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .frame(width: 18)   // фикс. ширина — иконки разных пропорций, текст ровняем
            Text(text)
        }
        .font(.system(size: 12, weight: .medium))
    }
}

// Пиксельный осьминог с ayotomcs.me/claude-mascot — полный цикл его GSAP-таймлайна:
// вбегает из-за левого края, оглядывается (влево → вправо → вверх), подпрыгивает,
// пробегает 55% ширины (ноги парами 1+3 / 2+4 сжимаются до 0.45 от бедра), снова
// оглядывается, приседает и выпрыгивает за правый край (ручки вверх) — и с начала.
// Тайминги, изинги (GSAP power1/2/3 = quad/cubic/quart) и геометрия сняты с кода сайта.
private struct WalkingOctopus: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let octo = Color(red: 0xDD / 255.0, green: 0x77 / 255.0, blue: 0x5B / 255.0)
    private static let runIn = 0.8                               // вбегание из-за левого края
    private static let period = runIn + 10.36 + 0.4              // + пауза за кадром перед новым кругом
    private static let scale: CGFloat = 0.32                     // viewBox 107×86 → ~34×28 pt
    private static let headroom: CGFloat = 90 * scale            // высота прыжка (y: -90 в viewBox)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { tl in
            Canvas { context, size in
                let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: Self.period)
                Self.draw(context, size: size, t: t, still: reduceMotion)
            }
        }
        // В layout полоска занимает 30pt; запас сверху — чтобы прыжок рисовался поверх контента.
        .frame(height: 30 + Self.headroom)
        .padding(.top, -Self.headroom)
        .allowsHitTesting(false)
    }

    // MARK: Изинги (соответствие GSAP)

    private static let linear:    (Double) -> Double = { $0 }
    private static let cubicOut:  (Double) -> Double = { 1 - (1 - $0) * (1 - $0) * (1 - $0) }  // power2.out
    private static let cubicIn:   (Double) -> Double = { $0 * $0 * $0 }                        // power2.in
    private static let quartIn:   (Double) -> Double = { $0 * $0 * $0 * $0 }                   // power3.in
    private static let sineOut:   (Double) -> Double = { sin($0 * .pi / 2) }
    private static let quadInOut: (Double) -> Double = { $0 < 0.5 ? 2 * $0 * $0 : 1 - 2 * (1 - $0) * (1 - $0) }  // power1.inOut

    // MARK: Кейфреймы

    private struct Key {
        let t0, t1: Double
        let from, to: CGFloat
        let ease: (Double) -> Double
        init(_ t0: Double, _ t1: Double, _ from: CGFloat, _ to: CGFloat,
             _ ease: @escaping (Double) -> Double = WalkingOctopus.cubicOut) {
            self.t0 = t0; self.t1 = t1; self.from = from; self.to = to; self.ease = ease
        }
    }

    /// Значение трека в момент t: до первого ключа — from, между ключами — to предыдущего.
    private static func track(_ t: Double, _ keys: [Key]) -> CGFloat {
        var v = keys[0].from
        for k in keys {
            if t >= k.t1 { v = k.to }
            else if t > k.t0 { return k.from + (k.to - k.from) * CGFloat(k.ease((t - k.t0) / (k.t1 - k.t0))) }
            else { break }
        }
        return v
    }

    /// Шаги: сжатие до 0.45 за 0.1 c и обратно, пары в противофазе. Работает в двух окнах —
    /// вбегание (0..runIn по t) и пробежка (4.03–6.21 по τ), в конце каждого ноги плавно
    /// выравниваются за 0.08 c (как walk+=2.1 на сайте).
    private static func walkSquash(_ t: Double, offset: Double) -> CGFloat {
        if t < runIn { return squashWindow(t, end: runIn, offset: offset) }
        let tau = t - runIn
        guard tau > 4.03 + offset, tau < 6.21 else { return 1 }
        return squashWindow(tau - 4.03, end: 2.18, offset: offset)
    }

    private static func squashWindow(_ t: Double, end: Double, offset: Double) -> CGFloat {
        guard t > offset, t < end else { return 1 }
        if t >= end - 0.08 {
            let from = squashCurve(end - 0.08 - offset)
            return from + (1 - from) * CGFloat(cubicIn((t - (end - 0.08)) / 0.08))
        }
        return squashCurve(t - offset)
    }

    private static func squashCurve(_ tau: Double) -> CGFloat {
        let ph = tau.truncatingRemainder(dividingBy: 0.2) / 0.2
        return ph < 0.5 ? 1 - 0.55 * CGFloat(cubicOut(ph * 2))
                        : 0.45 + 0.55 * CGFloat(cubicIn((ph - 0.5) * 2))
    }

    // MARK: Отрисовка кадра

    private static func draw(_ context: GraphicsContext, size: CGSize, t: Double, still: Bool) {
        let vbWidth = size.width / scale        // ширина канвы в координатах viewBox
        let walkDist = 0.55 * (vbWidth - 107)   // пешком; остаток — прыжком за правый край
        let tau = t - runIn                     // таймлайн сайта начинается после вбегания

        let groupX: CGFloat
        if still {
            groupX = (vbWidth - 107) / 2
        } else if tau < 0 {
            groupX = -107 + 107 * CGFloat(t / runIn)   // вбегает из-за левого края
        } else {
            groupX = track(tau, [
                Key(4.03, 6.23, 0, walkDist, linear),
                Key(9.51, 10.36, walkDist, vbWidth, quadInOut),   // выпрыгивает за правый край
            ])
        }
        let groupY = track(tau, [
            Key(3.70, 3.88, 0, -18),
            Key(3.88, 4.03, -18, 0, quartIn),
            Key(9.51, 9.93, 0, -90, sineOut),
            Key(10.11, 10.31, -90, 0, quartIn),
        ])
        let bodyTilt = track(tau, [
            Key(0, 0.4, 0, -3), Key(1.9, 2.3, -3, 3), Key(3.5, 3.7, 3, 0),
            Key(6.51, 6.91, 0, 3), Key(8.81, 9.21, 3, 0),
        ])
        let bodyX = bodyTilt   // тело смещается на ±3 синхронно с наклоном ±3°
        let bodyY = track(tau, [
            Key(0, 0.4, 0, -5), Key(3.5, 3.7, -5, 0), Key(6.51, 6.91, 0, -5), Key(8.81, 9.21, -5, 0),
            Key(9.41, 9.51, 0, 8, quartIn),           // присед перед прыжком
            Key(9.51, 9.93, 8, 0, sineOut),
        ])
        // Вбегает глядя по курсу (x=4), остановившись — оглядывается; вверх — глаза до -8.
        let eyesX = still ? 0 : track(tau, [
            Key(0, 0.4, 4, -3), Key(1.9, 2.3, -3, 4), Key(3.5, 3.7, 4, 0), Key(4.03, 4.23, 0, 4),
        ])
        let eyesY = still ? 0 : track(tau, [
            Key(1.9, 2.3, 0, -4), Key(3.5, 3.7, -4, -8), Key(4.03, 4.23, -8, 0),
            Key(6.51, 6.91, 0, -4), Key(7.51, 7.81, -4, -8), Key(8.81, 9.21, -8, 0),
        ])
        let handsY = track(tau, [
            Key(9.41, 9.51, 0, 10, quartIn),          // замах
            Key(9.51, 9.93, 10, -12, sineOut),        // «крылышки» в полёте
            Key(10.11, 10.31, -12, 0, quartIn),
            Key(10.31, 10.36, 0, 6, cubicIn),         // отскок при приземлении
            Key(10.36, 10.44, 6, 0),
        ])

        var base = context
        base.translateBy(x: 0, y: size.height - 86 * scale)
        base.scaleBy(x: scale, y: scale)
        base.translateBy(x: groupX, y: groupY)

        // Ноги. Вне пробежки якорь у ступни (y=86): наклоны/растяжка, как при оглядывании.
        // В пробежке якорь у бедра (y=60): сжатие поднимает ступню.
        let rotA: [CGFloat] = [-7, -8, -8, -9], rotB: [CGFloat] = [9, 8, 8, 7]
        let strA: [CGFloat] = [1.35, 1.3, 1.2, 1.15], strB: [CGFloat] = [1.15, 1.2, 1.3, 1.35]
        let walking = !still && (t < runIn || (tau >= 4.03 && tau < 6.21))
        for (i, legX) in [11.0, 32.0, 64.0, 85.0].enumerated() {
            let rot = track(tau, [
                Key(0, 0.4, 0, rotA[i]), Key(1.9, 2.3, rotA[i], rotB[i]), Key(3.5, 3.7, rotB[i], 0),
                Key(6.51, 6.91, 0, rotB[i]), Key(8.81, 9.21, rotB[i], 0),
            ])
            let stretch = track(tau, [
                Key(0, 0.4, 1, strA[i]), Key(1.9, 2.3, strA[i], strB[i]), Key(3.5, 3.7, strB[i], 1),
                Key(6.51, 6.91, 1, strB[i]), Key(8.81, 9.21, strB[i], 1),
            ])
            let squash = still ? 1 : walkSquash(t, offset: i % 2 == 0 ? 0 : 0.1)
            let cx = legX + 5.5
            let originY: CGFloat = walking ? 60 : 86
            var lc = base
            lc.translateBy(x: cx, y: originY)
            lc.rotate(by: .degrees(Double(rot)))
            lc.scaleBy(x: 1, y: stretch * squash)
            lc.translateBy(x: -cx, y: -originY)
            lc.fill(Path(CGRect(x: legX, y: 60, width: 11, height: 26)), with: .color(octo))
        }

        // Тело (наклон вокруг нижнего центра 53×65), внутри — ручки и глаза.
        var bc = base
        bc.translateBy(x: 53 + bodyX, y: 65 + bodyY)
        bc.rotate(by: .degrees(Double(bodyTilt)))
        bc.translateBy(x: -53, y: -65)
        bc.fill(Path(CGRect(x: 11, y: 0, width: 85, height: 65)), with: .color(octo))
        bc.fill(Path(CGRect(x: 0, y: 21 + handsY, width: 22, height: 23)), with: .color(octo))
        bc.fill(Path(CGRect(x: 85, y: 21 + handsY, width: 22, height: 23)), with: .color(octo))
        bc.fill(Path(CGRect(x: 21 + eyesX, y: 11 + eyesY, width: 11, height: 11)), with: .color(.black))
        bc.fill(Path(CGRect(x: 75 + eyesX, y: 11 + eyesY, width: 11, height: 11)), with: .color(.black))
    }
}

// Окошко сессий — собственная дочерняя NSPanel справа от окна. NSPopover из панели
// MenuBarExtra молча отказывается показываться (show() выполняется, isShown остаётся false),
// поэтому позицию, показ и вид (материал + стрелка) контролируем сами.
private struct AnchoredPanel<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let gap: CGFloat
    @ViewBuilder let content: () -> Content

    // Прозрачен для мыши, иначе перехватывает ховер у SwiftUI-строки под ним.
    final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class Coordinator {
        var panel: NSPanel?
        deinit { panel?.close() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { PassthroughView(frame: .zero) }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        let presented = isPresented
        let gap = gap
        let content = content
        DispatchQueue.main.async {   // окна двигаем вне цикла обновления SwiftUI
            guard let window = view.window else {
                coordinator.panel?.orderOut(nil)
                return
            }
            guard presented else {
                if let panel = coordinator.panel {
                    panel.parent?.removeChildWindow(panel)
                    panel.orderOut(nil)
                }
                return
            }
            let panel = coordinator.panel ?? {
                let panel = NSPanel(contentRect: .zero,
                                    styleMask: [.borderless, .nonactivatingPanel],
                                    backing: .buffered, defer: true)
                panel.backgroundColor = .clear
                panel.isOpaque = false
                panel.hasShadow = true
                panel.isReleasedWhenClosed = false
                panel.contentViewController = NSHostingController(rootView: content())
                coordinator.panel = panel
                return panel
            }()
            (panel.contentViewController as? NSHostingController<Content>)?.rootView = content()
            guard let host = panel.contentView else { return }
            let size = host.fittingSize
            // Правее окна на gap, вертикально — по центру якорной строки.
            let rowOnScreen = window.convertToScreen(view.convert(view.bounds, to: nil))
            panel.setFrame(NSRect(x: window.frame.maxX + gap,
                                  y: rowOnScreen.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true)
            if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
            panel.orderFront(nil)
        }
    }
}

// Пузырь окошка сессий: скруглённый прямоугольник + стрелка-указатель слева.
private struct SessionsBubble: Shape {
    func path(in rect: CGRect) -> Path {
        let arrow: CGFloat = 8
        var p = Path()
        p.addRoundedRect(in: CGRect(x: rect.minX + arrow, y: rect.minY,
                                    width: rect.width - arrow, height: rect.height),
                         cornerSize: CGSize(width: 12, height: 12))
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + arrow, y: rect.midY - 8))
        p.addLine(to: CGPoint(x: rect.minX + arrow, y: rect.midY + 8))
        p.closeSubpath()
        return p
    }
}

// Свитч 32×18 по макету: во включённом состоянии #0088FF.
private struct BlueSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? accentBlue : Color.primary.opacity(0.15))
            .frame(width: 32, height: 18)
            .overlay(
                Circle()
                    .fill(.white)
                    .frame(width: 14, height: 14)
                    .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
                    .offset(x: isOn ? 7 : -7)
            )
            .animation(.easeInOut(duration: 0.15), value: isOn)
            .onTapGesture { isOn.toggle() }
    }
}

// Бар из двух сегментов (макет): заполненный #0088FF с внутренней белой тенью и лёгким свечением,
// остаток — #0088FF 8%. Высота 24, радиус 6, зазор 2.
private struct LimitBar: View {
    let limit: UsageLimit

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(limit.titleMain)
                    .font(.system(size: 12, weight: .medium))
                if let suffix = limit.titleSuffix {
                    Text(suffix)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.6))
                }
                Spacer()
                Text("\(Int(limit.percent.rounded()))%")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 4) {
                bar
                if let rel = ClaudeDate.relative(to: limit.resetsAt) {
                    Text("resets in \(rel)")
                        .font(.system(size: 12))
                        .foregroundStyle(.primary.opacity(0.4))
                }
            }
        }
    }

    // На 90%+ бар краснеет (заливка, дорожка и внешнее свечение) — состояние «почти исчерпан».
    private var barColor: Color { limit.percent.rounded() >= 90 ? accentRed : accentBlue }

    private var bar: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                if let fill = fillWidth(total: geo.size.width) {
                    RoundedRectangle(cornerRadius: 6)
                        // Радиусы теней = blur из Figma / 2 (у SwiftUI radius ≈ σ, у Figma ≈ 2σ).
                        // У узкого сегмента тень блёклее (blur 4 вместо 12) — как в макете у Week Fable.
                        // Цвет тени = фон окна (белый в светлой теме, тёмный в тёмной), иначе
                        // белый блик слишком ярко светится на тёмном фоне.
                        .fill(barColor.shadow(.inner(color: Color(nsColor: .textBackgroundColor),
                                                     radius: fill < 16 ? 2 : 6)))
                        .frame(width: fill)
                        .shadow(color: barColor.opacity(0.3), radius: 2)
                }
                RoundedRectangle(cornerRadius: 6)
                    .fill(barColor.opacity(0.08))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 24)
    }

    /// Ширина заполненного сегмента: пропорция от дорожки, минимум 8pt, справа всегда виден остаток.
    /// nil, когда в подписи 0% — сегмент не рисуем вовсе, дорожка занимает всю ширину.
    private func fillWidth(total: CGFloat) -> CGFloat? {
        guard limit.percent.rounded() >= 1 else { return nil }
        let raw = (total - 2) * min(limit.percent, 100) / 100
        return min(max(raw, 8), total - 3)
    }
}
