import SwiftUI

/// The short route is local. No invented zeroes are submitted to the 30-item questionnaire.
enum QuickMatch {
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
    let scrollToStart: () -> Void
    @State private var match = ProgramMatch()
    @State private var hasMap = false
    @State private var useMap = false
    @State private var showAssistant = false
    @State private var custom = false
    @State private var words = ""
    @StateObject private var speech = SpeechRecorder()
    @Environment(\.scenePhase) private var phase
    @FocusState private var editing: Bool
    private let green = Color(light: 0x246858, dark: 0x94D2BF)
    private let goals = (try? LifeMapGuide.load().goals) ?? []
    private var step: Int { match.answers.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Button(action: previous) { Label("Назад", systemImage: "chevron.left") }
                    .disabled(speech.busy).frame(minHeight: 44).accessibilityIdentifier("quick.back")
                Spacer()
                if match.next != nil {
                    Text(step < 5 ? "Основные · \(step + 1) из 5" : "Уточнение \(step - 4)")
                        .font(t.font.bodyEmphasized)
                } else {
                    Text("Подбор программы").font(t.font.bodyEmphasized)
                }
            }.foregroundStyle(green).id("match.start")
            if let question = match.next {
                if step < 5 { ProgressDashes(total: 5, current: step + 1) }
                if step == 0 && hasMap {
                    Toggle("Учесть мою карту жизни", isOn: $useMap)
                        .font(t.font.bodyEmphasized).tint(green).accessibilityIdentifier("quick.useMap")
                        .onChange(of: useMap) { _, enabled in
                            if enabled, let book = try? LifeMapFile.current?.read() {
                                match.mapHints = ProgramMatch.hints(from: book)
                            } else { match.mapHints = [:] }
                        }
                }
                Text(question.text).font(t.font.displaySerif(25))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if custom {
                    writtenAnswer
                } else {
                    VStack(spacing: 9) {
                        ForEach(question.options.indices, id: \.self) { index in
                            let answer = question.options[index]
                            Button { submit(answer) } label: {
                                HStack(spacing: 12) {
                                    Text(answer.words).font(t.font.bodyEmphasized).multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(green)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 13).frame(minHeight: 52)
                                .background(t.surface, in: .rect(cornerRadius: 17))
                                .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(t.border))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("quick.option.\(step + 1).\(index)")
                        }
                    }.id(step)
                }
                HStack {
                    Button { editing = false; custom.toggle() } label: {
                        Label(custom ? "К вариантам" : "Своими словами", systemImage: custom ? "list.bullet" : "mic")
                    }.accessibilityIdentifier("quick.own")
                    Spacer()
                    Button("Пока не знаю") { submit(.skipped) }.accessibilityIdentifier("quick.skip")
                }.font(t.font.bodyEmphasized).frame(minHeight: 44).foregroundStyle(green).disabled(speech.busy)
            } else {
                results
            }
            GhostButton(title: "Все программы", icon: "books.vertical", action: catalog)
                .disabled(speech.busy).accessibilityIdentifier("quick.catalog")
        }
        .foregroundStyle(t.ink)
        .onAppear {
            if let book = try? LifeMapFile.current?.read() {
                hasMap = !book.isRepeating && (book.hasDrawing || !book.answers.isEmpty)
            }
            scrollToStart()
        }
        .onChange(of: step) { _, _ in scrollToStart() }
        .onChange(of: speech.transcript) { _, text in if custom { words = text } }
        .onChange(of: phase) { _, value in if value == .background { speech.stop() } }
        .onDisappear { speech.stop() }
        .interactiveDismissDisabled(speech.busy)
        .sheet(isPresented: $showAssistant) {
            if let question = match.next {
                MatchClarification(label: question.text, goals: goals, choose: { code, reply in
                    showAssistant = false
                    submit(.init(words: reply, codes: [code], ownWords: true))
                }, words: words)
            }
        }
    }

    private var writtenAnswer: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Твой ответ", text: $words, axis: .vertical)
                    .lineLimit(4...10).font(t.font.bodyReading).focused($editing)
                    .disabled(speech.busy).accessibilityIdentifier("quick.text")
                Divider()
                DictationControls(speech: speech, text: words, identifier: "quick.dictate") { editing = false }
                if let error = speech.errorMessage {
                    Text(error).font(t.font.caption).foregroundStyle(t.safety)
                } else if speech.quiet && !speech.isFinishing {
                    Text(SpeechRecorder.noInput).font(t.font.caption).foregroundStyle(t.action)
                }
            }.padding(16).background(t.surface, in: .rect(cornerRadius: 18))
            Text(SpeechRecorder.simulatorDecoder ? "Голос распознаётся на этом Mac. Текст можно исправить." :
                "Речь распознаёт Apple. Текст можно исправить.").font(t.font.caption).foregroundStyle(t.inkMuted)
            if !words.isBlank && !speech.busy && ProgramMatch.Answer.free(words).codes.isEmpty {
                Text("Пока не могу связать ответ с конкретной темой. Можно уточнить его или идти дальше.")
                    .font(t.font.caption).foregroundStyle(t.inkMuted)
            }
            AccentButton(title: "Дальше", isDisabled: speech.busy || words.isBlank, icon: "arrow.right") {
                submit(.free(words))
            }.accessibilityIdentifier("quick.next")
            Button { editing = false; showAssistant = true } label: {
                Label("Уточнить с ИИ", systemImage: "sparkles").frame(minHeight: 44)
            }.disabled(words.isBlank || speech.busy).foregroundStyle(green).accessibilityIdentifier("quick.helper")
        }
    }

    @ViewBuilder private var results: some View {
        let picks = match.recommendations
        if let first = picks.first {
            let tied = picks.count == 2 && first.weight == picks[1].weight
            Text(tied ? "Тебе близки две темы" : "С этого можно начать")
                .font(t.font.displaySerif(28))
            ForEach(picks, id: \.code) { option in
                let primary = option.code == first.code
                if !primary {
                    Text(tied ? "Вторая тема" : "Ещё один вариант").font(t.font.stepTitle).foregroundStyle(green)
                }
                recommendation(option, primary: primary)
            }
        } else {
            Text("Пока сложно выбрать одну тему").font(t.font.displaySerif(26))
            Text("Можно посмотреть все программы или вернуться к вопросам.").font(t.font.bodyReading)
            Button("Пройти ещё раз") { match = ProgramMatch(); useMap = false }
                .foregroundStyle(green).frame(minHeight: 44)
        }
    }

    @ViewBuilder private func recommendation(_ pick: ProgramMatch.Candidate, primary: Bool) -> some View {
        let code = pick.code
        if let goal = goals.first(where: { $0.code == code }) {
            let module = modules.first { $0.code == code }
            PageCard {
                HStack(spacing: 14) {
                    ProgramArtwork(code: code, size: primary ? 72 : 56)
                    Text(module?.name ?? goal.program).font(t.font.displaySerif(primary ? 26 : 23))
                        .accessibilityIdentifier((primary ? "quick.result." : "quick.alternative.") + code)
                }
                Text("Из твоих ответов").font(t.font.caption).foregroundStyle(green)
                let quotes = pick.quotes(includeExample: primary)
                ForEach(Array(quotes.enumerated()), id: \.offset) { _, reply in
                    Text(reply.words.hasPrefix("«") ? reply.words : "«\(reply.words)»")
                        .font(t.font.bodyEmphasized).lineLimit(4)
                }
                if let source = pick.mapSource {
                    Text(source).font(t.font.caption).foregroundStyle(green)
                }
                Divider()
                Text(goal.why).font(t.font.bodyReading)
                if let module {
                    if primary {
                        AccentButton(title: "О программе", icon: "arrow.right") { select(module) }
                            .accessibilityIdentifier("quick.about")
                    } else {
                        GhostButton(title: "Об этой программе", icon: "arrow.right") { select(module) }
                            .accessibilityIdentifier("quick.other")
                    }
                } else {
                    Text("Этой программы пока нет в каталоге.").font(t.font.caption)
                }
            }
        }
    }

    private func submit(_ answer: ProgramMatch.Answer) {
        guard !speech.busy else { return }
        editing = false
        custom = false
        words = ""
        match.record(answer)
    }

    private func previous() {
        editing = false
        guard let last = match.previous() else { back(); return }
        custom = last.ownWords
        words = custom ? last.words : ""
    }
}

private struct MatchClarification: View {
    let label: String
    let goals: [LifeMapGuide.Goal]
    let choose: (String, String) -> Void
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @State private var provider: MapAssistant?
    @State private var checked = false
    @State var words: String
    @State private var followUp: String?
    @State private var detail = ""
    @State private var error: String?
    @State private var suggestion: LifeMapGuide.Goal?
    @State private var running: Task<Void, Never>?


    var body: some View {
        NavigationStack {
            LifeMapPage {
                Text(label).font(t.font.stepTitle).foregroundStyle(t.action)
                if let suggestion {
                    Text("Тебе подходит эта цель?").font(t.font.displaySerif(27))
                    Text(suggestion.title).font(t.font.bodyReading)
                    AccentButton(title: "Учесть в ответе") {
                        choose(suggestion.code, [words, detail].filter { !$0.isBlank }.joined(separator: " "))
                    }
                } else if let name = provider?.name {
                    if let followUp { Text(followUp).font(t.font.displaySerif(25)) }
                    TextField("Твой ответ", text: followUp == nil ? $words : $detail, axis: .vertical)
                        .lineLimit(3...8).padding().background(t.surface, in: .rect(cornerRadius: 16))
                        .disabled(running != nil).accessibilityIdentifier("quick.words")
                    Text("По кнопке ниже \(name) получит этот вопрос и текст твоего ответа. В карту они не попадут.")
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
                question: label, answer: words, followUp: followUp, detail: followUp == nil ? nil : detail))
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
