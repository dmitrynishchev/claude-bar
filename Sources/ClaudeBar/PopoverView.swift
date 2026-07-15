import SwiftUI

struct PopoverView: View {
    @Bindable var model: UsageModel
    @State private var sessionsExpanded = false
    @State private var hoveredPID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            statusBanner
            limitsSection
            Divider().opacity(0.6)
            sessionsSection
            Divider().opacity(0.6)
            footer
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { model.setPopoverOpen(true) }
        .onDisappear { model.setPopoverOpen(false) }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Claude Usage")
                .font(.headline)
            Spacer()
            // Текст «когда обновлялось» — он же кнопка рефреша (как в интерфейсе Claude).
            Button { model.refresh() } label: {
                HStack(spacing: 4) {
                    Text(updatedText)
                    if let reason = reasonText {
                        Text("· \(reason)").foregroundStyle(.tertiary)
                    }
                    Image(systemName: "arrow.clockwise").font(.caption2)
                }
                .font(.caption)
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
            Text(text).font(.caption)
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
            VStack(alignment: .leading, spacing: 12) {
                ForEach(limits) { LimitBar(limit: $0) }
            }
        } else {
            Text("Нет данных о лимитах")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Sessions

    @ViewBuilder private var sessionsSection: some View {
        // Ручной аккордеон: клик по всей строке; без анимации, чтобы окно росло вниз, а не прыгало.
        let expandable = !model.sessions.isEmpty
        Button {
            if expandable { sessionsExpanded.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(sessionsExpanded && expandable ? 90 : 0))
                    .opacity(expandable ? 1 : 0)
                Text("Active sessions")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(model.sessions.count)")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!expandable)

        if sessionsExpanded && expandable {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(model.sessions) { s in sessionRow(s) }
            }
            .padding(.top, 4)
        }
    }

    private func sessionRow(_ s: ActiveSession) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(s.project).lineLimit(1)
            Spacer(minLength: 8)
            Text(s.runtime)
                .font(.caption).monospacedDigit()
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

    // MARK: Footer

    private var footer: some View {
        HStack {
            Toggle("Launch at login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.launchAtLogin = $0 }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.caption)

            Spacer()

            Button { NSApplication.shared.terminate(nil) } label: {
                Text("Quit").font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }
}

// Кастомный бар: скруглённая дорожка + заливка цветом уровня, процент акцентирован цветом.
private struct LimitBar: View {
    let limit: UsageLimit

    private var color: Color {
        if limit.percent >= 95 { return .red }
        if limit.percent >= 80 { return .yellow }
        return .secondary
    }
    private var percentColor: Color {
        if limit.percent >= 95 { return .red }
        if limit.percent >= 80 { return .yellow }
        return .primary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(limit.title)
                    .font(.caption.weight(.medium))
                Spacer()
                Text("\(Int(limit.percent.rounded()))%")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(percentColor)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(color)
                        .frame(width: max(0, geo.size.width * min(limit.percent, 100) / 100))
                }
            }
            .frame(height: 6)
            if let rel = ClaudeDate.relative(to: limit.resetsAt) {
                Text("resets in \(rel)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
