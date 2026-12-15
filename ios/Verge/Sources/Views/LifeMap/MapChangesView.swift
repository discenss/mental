import SwiftUI

struct MapChangesView: View {
    let map: LifeMapSession
    let id: Int
    let close: () -> Void
    @State private var provider: MapAssistant?
    @State private var confirmAI = false
    @State private var confirmEnd = false
    @State private var confirmFull = false
    @State private var task: Task<Void, Never>?
    @State private var notice: String?
    @Environment(\.theme) private var t

    var body: some View {
        LifeMapPage {
            if let log = map.book.programs?[id] {
                Text(log.title).font(t.font.stepTitle).foregroundStyle(t.action)
                if !log.completed {
                    Text("Начало сохранено").font(t.font.displaySerif(29))
                    Text(log.before.isEmpty ? "Ты сможешь вернуться к карте позже." :
                         "Ответы уже в твоей карте. Когда закончишь программу, сможешь сравнить, что изменилось.")
                    finish
                } else if map.book.isRepeating || map.book.round != nil {
                    Text("Есть незаконченный повтор").font(t.font.displaySerif(27))
                    Text("Прежние ответы пока скрыты. Можно продолжить с того же вопроса или закончить сейчас.")
                    if let n = map.book.next {
                        AccentButton(title: "Продолжить") { map.start(at: n) }
                    }
                    Button("Закончить сейчас") { confirmEnd = true }
                        .confirmationDialog("Закончить и открыть прежние записи? Пропуски не войдут в сравнение.",
                                            isPresented: $confirmEnd, titleVisibility: .visible) {
                            Button("Закончить") { map.book.endRepeat(); map.flush() }
                        }
                    finish
                } else if log.after.isEmpty {
                    invitation(log)
                } else {
                    MapComparison(map: map, log: log)
                    finish
                    fullRepeat
                }
            } else {
                Text("Для этой программы нет начальных ответов на устройстве.")
                finish
            }
        }
        .navigationTitle("Программа").navigationBarTitleDisplayMode(.inline)
        .task { provider = await map.availableAssistant() }
        .onDisappear { task?.cancel(); map.cancelReflection() }
    }

    private var finish: some View {
        GhostButton(title: "Готово", icon: "checkmark", action: close)
            .accessibilityIdentifier("program.finish")
    }

    @ViewBuilder private var fullRepeat: some View {
        if map.book.drafts.isEmpty {
            Button("Пройти все 20 вопросов заново") { confirmFull = true }
                .frame(minHeight: 44).accessibilityIdentifier("program.fullRepeat")
                .confirmationDialog("Повторить всю карту? Обычно это занимает 40–60 минут. Можно продолжить позже.",
                                    isPresented: $confirmFull, titleVisibility: .visible) {
                    Button("Начать полный повтор") {
                        map.book.beginRepeat(Set(map.book.numbers))
                        if let n = map.book.next { map.start(at: n) }
                    }
                }
        } else {
            Text("В карте остался черновик. Его можно закончить перед полным повтором.").font(t.font.caption)
        }
    }

    @ViewBuilder private func invitation(_ log: MapProgramLog) -> some View {
        let numbers = map.book.comparisonNumbers(log)
        Text("Что изменилось?").font(t.font.displaySerif(31))
        PageCard {
            Label("Короткий повтор", systemImage: "arrow.triangle.2.circlepath")
                .font(t.font.stepTitle).foregroundStyle(t.action)
            Text("Вопросов по теме программы — \(numbers.count). Сначала ответь так, как чувствуешь сейчас. В конце увидишь обе записи рядом.")
            Text("Можно пропустить вопрос или вернуться позже.").font(t.font.caption).foregroundStyle(t.inkMuted)
        }
        if map.analyzing {
            ProgressView("Выбираю вопросы…")
            Button("Отменить") { task?.cancel(); map.cancelReflection() }
        } else {
            if let notice { Text(notice).font(t.font.caption).foregroundStyle(t.inkMuted) }
            AccentButton(title: "Начать сравнение", icon: "arrow.right") { start(numbers) }
                .accessibilityIdentifier("program.begin")
            if let provider, let name = provider.name, provider.provider != "demo", log.before.count > 3 {
                GhostButton(title: "Подобрать вопросы с ИИ", icon: "sparkles") { confirmAI = true }
                    .accessibilityIdentifier("program.ai")
                    .confirmationDialog("Подобрать вопросы с помощью \(name)?", isPresented: $confirmAI,
                                        titleVisibility: .visible) {
                        Button("Подобрать и начать") {
                            task = Task {
                                let selection = await map.selectForRepeat(log, provider: provider, consent: true)
                                guard !Task.isCancelled else { return }
                                if let selection { start(selection) }
                                else { notice = "Подбор с ИИ недоступен. Можно начать сравнение по теме программы." }
                            }
                        }
                    } message: {
                        Text("Для одного разбора \(name) получит тексты начальных ответов с номерами. Записи упражнений, оценки сфер и свежие ответы не передаются.")
                    }
            }
            fullRepeat
            Button("Вернуться позже", action: close).frame(minHeight: 44)
        }
    }

    private func start(_ selected: [Int]) {
        map.book.startRound(id, entry: false, selection: selected)
        guard let next = map.book.round?.remaining.first else {
            notice = "Сначала закончи начатый ответ в карте, чтобы сохранить черновик."
            return
        }
        map.start(at: next)
    }
}

private struct MapComparison: View {
    let map: LifeMapSession
    let log: MapProgramLog
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visible = false
    private let green = Color(light: 0x236555, dark: 0xA1D8CA)

    var body: some View {
        let pairs = map.book.pairs(log)
        let old = map.book.snapshot(Set(pairs.map { $0.old.id }))
        let new = map.book.snapshot(Set(pairs.map { $0.new.id }))
        Text("Тогда и сейчас").font(t.font.displaySerif(31)).accessibilityIdentifier("program.results")
        Text("Что ты замечаешь, когда читаешь свои слова рядом?").font(t.font.bodyReading)
        HStack(spacing: 14) {
            drawing(old, title: "До программы", color: t.action)
            drawing(new, title: "Сейчас", color: green)
                .opacity(visible || reduce ? 1 : 0)
                .scaleEffect(visible || reduce ? 1 : 0.92)
        }
        .onAppear { withAnimation(reduce ? nil : .easeOut(duration: 0.6)) { visible = true } }
        Text("Сравниваем только парные ответы. Зелёный означает поддержку, оранжевый — трудность. Пунктир означает, что данных мало.")
            .font(t.font.caption).foregroundStyle(t.inkMuted)
        ForEach(pairs.indices, id: \.self) { i in
            let pair = pairs[i]
            PageCard {
                Text("№\(pair.old.question.label) · \(pair.old.question.section)")
                    .font(t.font.caption).foregroundStyle(t.action)
                Text(pair.old.question.text).font(t.font.stepTitle)
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) :
                    AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                layout {
                    quote(pair.old, "Тогда", t.action)
                    quote(pair.new, "Сейчас", green)
                }
                Button("Подробности и мои выводы") {
                    map.path.append(.history(pair.new.question.number, then: nil))
                }.font(t.font.bodyEmphasized).frame(minHeight: 44)
            }
        }
    }

    private func drawing(_ source: LifeMapBook, title: String, color: Color) -> some View {
        let items = source.personalItems(source.insights)
        return VStack {
            Text(title).font(t.font.stepTitle).foregroundStyle(color)
            MapBloom(items: items, compact: true).aspectRatio(1, contentMode: .fit)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(items.map { "\($0.name) — \($0.state.rawValue)" }.joined(separator: ". "))
        }.frame(maxWidth: .infinity)
    }

    private func quote(_ answer: LifeMapAnswer, _ title: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(t.font.stepTitle).foregroundStyle(color)
            Text(answer.date.formatted(date: .numeric, time: .omitted)).font(t.font.caption).foregroundStyle(t.inkMuted)
            Text(answer.words).font(t.font.body).fixedSize(horizontal: false, vertical: true)
            if !answer.correction.isBlank { Text("Поправка · " + answer.correction).font(t.font.caption) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MapProgramArchive: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @State private var removing: String?

    var body: some View {
        let logs = (map.book.programs ?? [:]).values.filter { $0.completed && !$0.before.isEmpty }
        let notes = map.book.practices ?? []
        if !logs.isEmpty {
            DisclosureGroup("После программы") {
                ForEach(logs.sorted { $0.id > $1.id }) { log in
                    Button { map.path.append(.changes(log.id)) } label: {
                        Label(log.title, systemImage: "arrow.left.arrow.right").frame(minHeight: 44)
                    }.accessibilityIdentifier("program.saved.\(log.id)")
                }
            }.font(t.font.stepTitle)
        }
        if !notes.isEmpty {
            DisclosureGroup("Из практик · \(notes.count)") {
                ForEach(notes.reversed()) { note in
                    PageCard {
                        Text(note.title).font(t.font.stepTitle)
                        Text(note.date.formatted(date: .abbreviated, time: .omitted)).font(t.font.caption)
                        if !note.topics.isEmpty {
                            Text("Возможные темы · " + note.topics.joined(separator: ", "))
                                .foregroundStyle(t.action).font(t.font.caption)
                        }
                        ForEach(note.lines.indices, id: \.self) { i in
                            Text(note.lines[i].question).font(t.font.caption).foregroundStyle(t.inkMuted)
                            Text(note.lines[i].words).font(t.font.body)
                        }
                        Button("Удалить из карты", role: .destructive) { removing = note.id }
                    }
                }
            }.font(t.font.stepTitle).accessibilityIdentifier("program.notes")
            .confirmationDialog("Удалить эту запись из карты?",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing) { key in
                    Button("Удалить", role: .destructive) {
                        map.book.practices?.removeAll { $0.id == key }
                        map.flush()
                    }
                }
        }
    }
}
