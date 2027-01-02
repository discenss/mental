import SwiftUI

/// Текстовая практика дня — самостоятельная сущность, параллельная аудио (см. `AudioCard`):
/// своя запись в БД (`text_assets`/`text_variants`), свой `day_range`, может быть
/// вместе с аудио дня, вместо него или не быть вовсе.
///
/// Тело приходит целиком с `/text/{code}/resolve` — в отличие от аудио, файла нет.
///
/// Оформление «Тёплого обзора» (v3): одна светлая поверхность — метка «Чтение · Часть N из M»,
/// заголовок «Практика дня», собственное название практики (если оно содержательное),
/// превью сегодняшней части и явная кнопка «Читать практику». Раскрытие — только локальное
/// состояние показа: оно не вызывает `openDay`/`closeDay`. После раскрытия показывается весь
/// исходный текст части, а не фрагмент.
///
/// Программы v2: практика растянута на пару дней (`day_range` «1-2»). Карточка показывает
/// только сегодняшнюю часть и подписывает её — «Часть 2 из 2» или, если делить нечего,
/// «Продолжаем вчерашнюю практику». Вчерашнюю часть можно развернуть отдельно; по умолчанию
/// она свёрнута.
struct TextCard: View {
    let eid: Int
    let code: String
    let title: String?
    /// Название дня — нужно только чтобы не показывать его второй раз как название практики.
    var dayTitle: String? = nil
    /// Сегодняшняя часть (с 1); `nil` — практика без деления (v1), показываем целиком.
    var part: Int? = nil
    var partsTotal: Int? = nil
    var continues: Bool = false
    var previousPart: Int? = nil

    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t
    @ScaledMetric(relativeTo: .body) private var readingLineSpacing: CGFloat = 6
    @ScaledMetric(relativeTo: .body) private var paragraphSpacing: CGFloat = 14
    @State private var resolved: TextResolve?
    @State private var isLoading = false
    @State private var errorMessage: String?
    /// Сегодняшний текст раскрыт. Состояние живёт в самой карточке: при смене практики
    /// карточка создаётся заново (см. `MorningItem.id`) и снова свёрнута.
    @State private var isExpanded = false
    @State private var showPrevious = false

    /// Подпись части: «Часть 2 из 2» / «Продолжаем вчерашнюю практику» / ничего.
    static func partLabel(part: Int?, partsTotal: Int?, continues: Bool) -> String? {
        if continues { return L10n("today.textContinues").text }
        if let part, let total = partsTotal, total > 1 {
            return L10n("today.textPartOf").format(part, total)
        }
        return nil
    }

    /// Метка над заголовком: «Чтение · Часть 2 из 2» (или просто «Чтение»).
    static func kicker(part: Int?, partsTotal: Int?, continues: Bool) -> String {
        let kind = L10n("today.practiceReading").text
        guard let label = partLabel(part: part, partsTotal: partsTotal, continues: continues) else {
            return kind
        }
        return "\(kind) · \(label)"
    }

    /// Собственное название практики для показа. Содержательное название сохраняем;
    /// не показываем только служебное (код, «Текстовая практика N») и повтор названия дня.
    /// Данные при этом не меняются.
    static func displayTitle(title: String?, code: String, dayTitle: String?) -> String? {
        guard let raw = title?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw == code { return nil }
        if raw.lowercased().hasPrefix("текстовая практика") { return nil }
        if let dayTitle,
           dayTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == raw.lowercased() {
            return nil
        }
        return raw
    }

    var body: some View {
        VStack(alignment: .leading, spacing: t.spacing.m) {
            header

            if let resolved {
                let today = resolved.part(part)
                if isExpanded {
                    // кнопка остаётся наверху: свернуть можно, не прокручивая весь текст
                    toggleButton
                    ContentText(raw: today, accent: t.action, color: t.ink,
                                font: t.font.longRead,
                                spacing: paragraphSpacing, lineSpacing: readingLineSpacing)
                } else {
                    // превью — только визуальное сокращение; полный текст доступен по кнопке
                    Text(ContentFormatter.plainPreview(today))
                        .font(t.font.lead)
                        .foregroundStyle(t.inkMuted)
                        .lineSpacing(readingLineSpacing - 2)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    toggleButton
                }

                if let previousPart {
                    previousPartView(resolved.part(previousPart))
                }
            } else if let errorMessage {
                errorView(errorMessage)
            }
        }
        .padding(t.spacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.surface)
        .clipShape(RoundedRectangle(cornerRadius: t.corners.practice, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: t.corners.practice, style: .continuous)
                .strokeBorder(t.border, lineWidth: 0.5)
        )
        .shadow(color: t.ink.opacity(0.05), radius: 10, x: 0, y: 4)
        .task(id: code) {
            await load()
        }
    }

    // MARK: - Заголовок

    private var header: some View {
        VStack(alignment: .leading, spacing: t.spacing.xs) {
            HStack(alignment: .top, spacing: t.spacing.s) {
                Text(Self.kicker(part: part, partsTotal: partsTotal, continues: continues))
                    .font(t.font.labelUppercase)
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(t.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: t.spacing.s)
                if isLoading {
                    ProgressView().tint(t.action)
                } else {
                    Image(systemName: "book")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(t.inkMuted)
                        .accessibilityHidden(true)
                }
            }

            Text("today.practiceHeading")
                .font(t.font.sectionTitle)
                .foregroundStyle(t.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            if let name = Self.displayTitle(title: title, code: code, dayTitle: dayTitle) {
                Text(name)
                    .font(t.font.titleS)
                    .foregroundStyle(t.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
    }

    // MARK: - Раскрытие сегодняшней части

    private var toggleButton: some View {
        Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: t.spacing.s) {
                Text(isExpanded ? L10n("today.practiceCollapse") : L10n("today.practiceRead"))
                    .font(t.font.buttonLabel)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: t.spacing.s)
                Image(systemName: isExpanded ? "chevron.up" : "arrow.up.right")
                    .font(.system(size: 15, weight: .medium))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(t.action)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(isExpanded ? L10n("a11y.expanded") : L10n("a11y.collapsed")))
        .padding(.top, t.spacing.xs)
        .overlay(alignment: .top) {
            Rectangle().fill(t.border).frame(height: 0.5)
        }
    }

    // MARK: - Вчерашняя часть

    /// Вчерашняя часть — отдельное вторичное раскрытие, свёрнуто по умолчанию.
    private func previousPartView(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: t.spacing.s) {
            Button {
                Haptics.selection()
                withAnimation(.easeInOut(duration: 0.2)) { showPrevious.toggle() }
            } label: {
                HStack(spacing: t.spacing.xs) {
                    Image(systemName: showPrevious ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .medium))
                        .accessibilityHidden(true)
                    Text("today.textPrevious")
                        .font(t.font.caption)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(t.inkMuted)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(showPrevious ? L10n("a11y.expanded") : L10n("a11y.collapsed")))

            if showPrevious {
                ContentText(raw: text, accent: t.action, color: t.inkMuted,
                            font: t.font.body,
                            spacing: paragraphSpacing, lineSpacing: readingLineSpacing - 2)
            }
        }
    }

    // MARK: - Ошибка и загрузка

    /// Ошибку не подменяем пустой карточкой: показываем причину и даём повторить.
    private func errorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: t.spacing.s) {
            Text(message)
                .font(t.font.caption)
                .foregroundStyle(t.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await load() }
            } label: {
                Text("common.retry")
                    .font(t.font.bodyEmphasized)
                    .foregroundStyle(t.action)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            resolved = try await RidgeAPI.shared.resolveText(code: code, lang: language.current.rawValue)
        } catch {
            // отмена при смене практики — не ошибка
            if !Task.isCancelled {
                errorMessage = L10n("error.notFound").text
            }
        }
    }
}

#Preview {
    TextCard(eid: 1, code: "TEXT_ANX_W1_T1", title: "Как проявляется моя тревога",
             part: 2, partsTotal: 2, previousPart: 1)
        .padding()
        .environmentObject(LanguageStore.shared)
        .environment(\.theme, .warm)
        .background(Theme.warm.paper)
}
