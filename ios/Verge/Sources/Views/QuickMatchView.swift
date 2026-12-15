import SwiftUI

/// The short route is local. No invented zeroes are submitted to the 30-item questionnaire.
enum QuickMatch {
    struct Group {
        let title: String
        let codes: [String]
    }
    static let groups = [
        Group(title: "Работа, дела и усталость", codes: ["BURN", "PROCR", "ANX"]),
        Group(title: "Отношения с людьми", codes: ["BOUND", "PARA", "LIFE"]),
        Group(title: "Как я к себе отношусь", codes: ["SELF", "RIGHT", "VOPREKI"]),
        Group(title: "Чего я хочу от жизни", codes: ["REAL", "LIFE", "RIGHT"])
    ]
    static let situations = [
        "BURN": "Даже после выходных у меня нет сил",
        "PROCR": "Знаю, что нужно сделать, но всё откладываю",
        "ANX": "Прокручиваю в голове, что может пойти не так",
        "BOUND": "Соглашаюсь, хотя хочу отказать",
        "PARA": "Мы с партнёром снова спорим об одном и том же",
        "LIFE": "Чужие ожидания заглушают мои желания",
        "SELF": "После ошибки я долго себя ругаю",
        "VOPREKI": "Решаю поступить иначе, но делаю как обычно",
        "RIGHT": "Моя прежняя роль мне больше не подходит",
        "REAL": "Даже любимые дела перестали радовать"
    ]

    static func options(group: Int, preferred: String?) -> [String] {
        let codes = groups[group].codes
        guard let preferred, codes.contains(preferred) else { return codes }
        return [preferred] + codes.filter { $0 != preferred }
    }

    static func suggested(_ refs: [MapReference], words: MapReviewEntry) -> String? {
        for ref in refs where ref.number == words.number {
            guard let quote = ref.quoted(in: words), let code = MapTopic.named(ref.topic)?.goal,
                  code != "RIGHT" || MapLanguage.mentionsRoleChange(quote) else { continue }
            return code
        }
        // The model may quote only the built-in situation. Fall back to the
        // person's own text only when it unambiguously points to one goal.
        let explicit = Set(MapLanguage.fragments(words.parts).flatMap { $0.topics.compactMap(\.goal) })
        return explicit.count == 1 ? explicit.first : nil
    }
}

struct QuickMatchView: View {
    let modules: [ModuleSummary]
    let back: () -> Void
    let catalog: () -> Void
    let select: (ModuleSummary) -> Void
    @Environment(\.theme) private var t
    @State private var group: Int?
    @State private var situation: String?
    @State private var choice: String?
    @State private var showAssistant = false
    private let goals = (try? LifeMapGuide.load().goals) ?? []
    private var step: Int { group == nil ? 1 : situation == nil ? 2 : choice == nil ? 3 : 4 }
    private let green = Color(light: 0x246858, dark: 0x94D2BF)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Button { previous() } label: { Label("Назад", systemImage: "chevron.left") }
                    .frame(minHeight: 44)
                Spacer()
                Text(step == 4 ? "Подбор программы" : "\(step) из 3").font(t.font.stepTitle)
            }.foregroundStyle(green)
            ProgressDashes(total: 3, current: min(step, 3))
            VStack(alignment: .leading, spacing: 14) {
                if let g = group, let s = situation {
                    if let code = choice, let goal = goals.first(where: { $0.code == code }) {
                        let module = modules.first { $0.code == code }
                        Text("Может подойти").font(t.font.caption).foregroundStyle(green)
                        HStack(spacing: 14) {
                            ProgramArtwork(code: code, size: 76)
                            Text(module?.name ?? goal.program).font(t.font.displaySerif(28))
                                .accessibilityIdentifier("quick.result." + code)
                        }
                        PageCard {
                            Text("Что хочется изменить").font(t.font.caption).foregroundStyle(t.action)
                            Text(goal.title).font(t.font.stepTitle)
                            Divider()
                            Text(goal.why).font(t.font.bodyReading)
                        }
                        if let module {
                            AccentButton(title: "О программе", icon: "arrow.right") { select(module) }
                                .accessibilityIdentifier("quick.about")
                        } else {
                            Text("Пока не удалось найти программу в каталоге. Можно выбрать другую.")
                        }
                    } else {
                        Text("Что тебе хочется попробовать в первую очередь?").font(t.font.displaySerif(26))
                        ForEach(QuickMatch.options(group: g, preferred: s), id: \.self) { code in
                            if let goal = goals.first(where: { $0.code == code }) {
                                row(goal.title, id: "goal." + code) { choice = code }
                            }
                        }
                        Button { showAssistant = true } label: {
                            Label("Сложно выбрать? Уточнить с ИИ", systemImage: "sparkles")
                                .font(t.font.bodyEmphasized).foregroundStyle(green).frame(minHeight: 44)
                        }.accessibilityIdentifier("quick.helper")
                    }
                } else if let g = group {
                    Text("Что тебе знакомо в последнее время?").font(t.font.displaySerif(27))
                    ForEach(QuickMatch.groups[g].codes, id: \.self) { code in
                        row(QuickMatch.situations[code] ?? code, id: "case." + code) { situation = code }
                    }
                } else {
                    Text("О чём сейчас больше всего думаешь?").font(t.font.displaySerif(28))
                    ForEach(QuickMatch.groups.indices, id: \.self) { i in
                        row(QuickMatch.groups[i].title, id: "topic.\(i)") { group = i }
                    }
                }
            }.id(step)
            GhostButton(title: "Все программы", icon: "books.vertical", action: catalog)
            Text("Ты решаешь, какую программу начать. Подбор не заменяет консультацию специалиста.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
        }
        .foregroundStyle(t.ink)
        .sheet(isPresented: $showAssistant) {
            if let s = situation, let label = QuickMatch.situations[s] {
                MatchClarification(label: label, goals: goals) { code in
                    choice = code
                    showAssistant = false
                }
            }
        }
    }

    private func previous() {
        if choice != nil { choice = nil }
        else if situation != nil { situation = nil }
        else if group != nil { group = nil }
        else { back() }
    }

    private func row(_ text: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(text).font(t.font.stepTitle).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(green)
            }
            .padding(18).frame(minHeight: 64)
            .background(t.surface, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(t.border))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("quick." + id)
    }
}

private struct MatchClarification: View {
    let label: String
    let goals: [LifeMapGuide.Goal]
    let choose: (String) -> Void
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @State private var provider: MapAssistant?
    @State private var checked = false
    @State private var words = ""
    @State private var followUp: String?
    @State private var detail = ""
    @State private var error: String?
    @State private var suggestion: LifeMapGuide.Goal?
    @State private var running: Task<Void, Never>?
    private let question = "Что хочется изменить в этой ситуации?"

    var body: some View {
        NavigationStack {
            LifeMapPage {
                Text(label).font(t.font.stepTitle).foregroundStyle(t.action)
                if let suggestion {
                    Text("Тебе подходит эта цель?").font(t.font.displaySerif(27))
                    Text(suggestion.title).font(t.font.bodyReading)
                    AccentButton(title: "Посмотреть программу") { choose(suggestion.code) }
                } else if let name = provider?.name {
                    Text(followUp ?? question).font(t.font.displaySerif(26))
                    TextField("Твой ответ", text: followUp == nil ? $words : $detail, axis: .vertical)
                        .lineLimit(3...8).padding().background(t.surface, in: .rect(cornerRadius: 16))
                        .disabled(running != nil).accessibilityIdentifier("quick.words")
                    Text("По кнопке ниже \(name) получит выбранную ситуацию и текст этой беседы. В карту они не попадут.")
                        .font(t.font.caption).foregroundStyle(t.inkMuted)
                    if let error { Text(error).font(t.font.caption) }
                    AccentButton(title: "Отправить с ИИ", isLoading: running != nil,
                                 isDisabled: (followUp == nil ? words : detail).isBlank) {
                        guard running == nil, let key = provider?.provider else { return }
                        running = Task { await ask(key) }
                    }.accessibilityIdentifier("quick.send")
                } else if checked { Text("Помощник сейчас недоступен. Можно выбрать цель самостоятельно.") }
                else { ProgressView() }
                Button("Вернуться к выбору") { dismiss() }.frame(minHeight: 44)
            }
            .navigationTitle("Уточнить цель").navigationBarTitleDisplayMode(.inline)
        }
        .task { provider = try? await RidgeAPI.shared.mapAssistant(); checked = true }
        .onDisappear { running?.cancel() }
    }

    private func ask(_ key: String) async {
        error = nil
        defer { running = nil }
        guard words.count <= 3000, detail.count <= 3000 else { error = "Попробуй ответить короче."; return }
        do {
            let result = try await RidgeAPI.shared.reflect(.init(consent: true, provider: key,
                question: label + ". " + question, answer: words, followUp: followUp, detail: followUp == nil ? nil : detail))
            try Task.checkCancellation()
            if result.action == .support {
                error = "Можно сделать паузу. Если сейчас тебе грозит опасность, обратись за срочной помощью."
                return
            }
            if result.action == .clarify, followUp == nil, let prompt = result.followUp, prompt.last == "?" {
                followUp = prompt
                return
            }
            let entry = MapReviewEntry(number: 2, parts: [words, detail].filter { !$0.isBlank })
            let response = try await RidgeAPI.shared.reviewMap(.init(consent: true, provider: key,
                entries: [.init(number: 1, parts: [label]), entry]))
            try Task.checkCancellation()
            let code = QuickMatch.suggested(response.references, words: entry)
            suggestion = goals.first { $0.code == code }
            if suggestion == nil { error = "В твоих словах пока нет однозначной подсказки. Можно выбрать цель самостоятельно." }
        } catch { self.error = "Сейчас помощник не ответил. Можно продолжить самостоятельно." }
    }
}
