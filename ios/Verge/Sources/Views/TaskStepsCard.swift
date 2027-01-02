import SwiftUI

/// Задание дня программы v2 (стандарт VERGE 2.0): два шага — первый обычно помогает
/// выбрать материал из опыта, второй — сделать с ним конкретное действие.
///
/// «Тёплый обзор» (v3): спокойная секция прямо на фоне страницы, без карточки и цветной
/// полосы. Заголовок «Задание на сегодня», у каждого шага — выразительный номер 01/02
/// без круга слева и заголовок с пояснением справа. Номер — декоративная метка, а не
/// кнопка: VoiceOver получает «Шаг N», заголовок и текст одним элементом.
///
/// Для программ v1 используется `ContentCard` с `text` + `subtasks`; эта секция
/// показывается, только когда бэкенд прислал `task.steps`.
struct TaskStepsCard: View {
    let steps: [TaskStepItem]

    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) private var numberColumn: CGFloat = 46

    /// Заголовок шага без пустых/пробельных значений: пустой заголовок не рисуем.
    static func cleanTitle(_ title: String?) -> String? {
        guard let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// Что произносит VoiceOver: «Шаг N. Заголовок. Текст».
    static func spokenLabel(index: Int, step: TaskStepItem) -> String {
        let prefix = L10n("today.taskStep").format(index + 1)
        let parts: [String?] = [prefix, cleanTitle(step.title), ContentFormatter.plainPreview(step.text)]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            Text("today.taskHeading")
                .font(t.font.sectionTitle)
                .foregroundStyle(t.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: t.spacing.xl) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    stepView(index: index, step: step)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stepView(index: Int, step: TaskStepItem) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // на accessibility-размерах номер уходит над текстом
                VStack(alignment: .leading, spacing: t.spacing.xs) {
                    numberLabel(index)
                    stepText(step)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: t.spacing.m) {
                    numberLabel(index)
                        .frame(width: numberColumn, alignment: .leading)
                    stepText(step)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.spokenLabel(index: index, step: step)))
    }

    private func numberLabel(_ index: Int) -> some View {
        Text(String(format: "%02d", index + 1))
            .font(t.font.stepNumber)
            .foregroundStyle(t.action)
            .accessibilityHidden(true)
    }

    private func stepText(_ step: TaskStepItem) -> some View {
        let title = Self.cleanTitle(step.title)
        return VStack(alignment: .leading, spacing: t.spacing.s) {
            if let title {
                Text(title)
                    .font(t.font.stepTitle)
                    .foregroundStyle(t.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // без заголовка номер стоит рядом с самим текстом — набираем его основным цветом
            ContentText(raw: step.text, accent: t.action,
                        color: title == nil ? t.ink : t.inkMuted,
                        font: t.font.body, lineSpacing: 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    TaskStepsCard(steps: [
        TaskStepItem(title: "Вспомните два случая тревоги", text: "Для каждого коротко напишите, как вы её чувствовали."),
        TaskStepItem(title: nil, text: "Назовите одно сходство или различие."),
    ])
    .padding()
    .environment(\.theme, .warm)
    .background(Theme.warm.paper)
}
