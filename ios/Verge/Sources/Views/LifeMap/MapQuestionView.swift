import SwiftUI

struct MapQuestionView: View {
    let map: LifeMapSession
    let question: LifeMapGuide.Question
    @StateObject private var speech = SpeechRecorder()
    @FocusState private var editing: Bool
    @Environment(\.theme) private var t
    @Environment(\.scenePhase) private var phase

    private var n: Int { question.number }
    private var draft: LifeMapBook.Draft { map.book.drafts[n] ?? .init() }
    private var words: Binding<String> {
        let followUp = draft.followUp
        return Binding(get: { followUp == nil ? draft.words : draft.detail ?? "" }, set: { value in
            map.editWords(value, at: n, followUp: followUp)
        })
    }

    private var available: Bool { !speech.busy && !map.analyzing }
    private let green = Color(light: 0x246958, dark: 0x9DD3BD)
    @ScaledMetric(relativeTo: .body) private var minAnswerHeight: CGFloat = 94

    var body: some View {
        LifeMapPage {
            if let run = map.book.round, run.remaining.contains(n) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(run.entry ? "Перед программой" : "После программы") · \(run.position) из \(run.total)")
                        .font(t.font.stepTitle).foregroundStyle(green)
                    ProgressDashes(total: run.total, current: run.position)
                    Text("\(question.section) · №\(question.label)").font(t.font.caption).foregroundStyle(t.inkMuted)
                }
            } else { progress }
            prompt
            answer
            actions
            if !map.analyzing && !map.support && !speech.busy {
                MapAssistantButton(map: map)
                    .frame(maxWidth: .infinity)
            }
        }
        .id(draft.followUp ?? question.text)
        .navigationTitle("Карта жизни")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("К карте", systemImage: "map") {
                    speech.stop()
                    editing = false
                    map.home(map.book.hasDrawing ? .portrait : .areas)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Пауза") { pause() }.accessibilityIdentifier("lifeMap.pause")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово") { editing = false }
            }
        }
        .onChange(of: speech.transcript) { _, text in
            guard map.path.last == .question(n) else { return }
            words.wrappedValue = text
        }
        .onChange(of: phase) { _, state in if state == .background { speech.stop() } }
        .onDisappear { speech.stop(); map.cancelReflection() }
        .interactiveDismissDisabled(speech.busy)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 11) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(question.section).fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    counter
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(question.section)
                    counter
                }
            }
            .font(t.font.stepTitle)
            .foregroundStyle(green)
            HStack(spacing: 5) {
                ForEach(0..<5, id: \.self) { i in
                    GeometryReader { g in
                        Capsule().fill(t.border)
                        Capsule().fill(i < (n-1)/4 ? green : t.action)
                            .frame(width: g.size.width * CGFloat(min(4,max(0,n-4*i))) / 4)
                    }.frame(height: 4)
                }
            }.accessibilityHidden(true)
        }
    }

    private var counter: some View {
        Text("Вопрос \(question.label) из \(map.book.numbers.count)")
            .font(t.font.caption).foregroundStyle(t.inkMuted).fixedSize(horizontal: true, vertical: false)
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let followUp = draft.followUp {
                HStack(spacing: 10) {
                    Capsule().fill(green.opacity(0.4)).frame(width: 3)
                    Text(draft.words).font(t.font.body).foregroundStyle(t.inkMuted).lineLimit(4)
                }.fixedSize(horizontal: false, vertical: true)
                Text("Уточнение").font(t.font.labelUppercase).foregroundStyle(t.action).padding(.top, 5)
                Text(followUp).font(questionFont).accessibilityIdentifier("lifeMap.followUp")
            } else {
                let pair = question.presentation
                if let lead = pair.lead {
                    Text(lead).font(t.font.bodyReading).foregroundStyle(t.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true)
                }
                Text(pair.focus)
                    .font(questionFont)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(question.text)
                    .accessibilityIdentifier("lifeMap.question")
                if draft.simple {
                    Text(question.simple).font(t.font.body).foregroundStyle(green)
                        .padding(.horizontal, 13).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(green.opacity(0.08), in: .rect(cornerRadius: 12))
                } else {
                    Button {
                        map.book.drafts[n, default: .init()].simple = true
                    } label: {
                        Label("Сказать проще", systemImage: "text.bubble")
                            .font(t.font.bodyEmphasized).foregroundStyle(t.action)
                            .frame(minHeight: 44)
                    }
                    .disabled(!available)
                }
            }
        }.padding(.top, 6)
    }

    private var questionFont: Font {
        .custom("Manrope-SemiBold", size: 20, relativeTo: .headline)
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Твой ответ", text: words, prompt: Text("Напиши ответ…").foregroundColor(t.inkMuted), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(4...12).font(t.font.bodyReading)
                    .frame(minHeight: minAnswerHeight, alignment: .topLeading)
                    .focused($editing).disabled(!available)
                    .contentShape(Rectangle())
                    .onTapGesture { if available { editing = true } }
                    .accessibilityIdentifier("lifeMap.words")
                Divider()
                DictationControls(speech: speech, text: words.wrappedValue, identifier: "lifeMap.dictate") {
                    editing = false
                }.disabled(map.analyzing)
                if let error = speech.errorMessage {
                    Text(error).font(t.font.caption).foregroundStyle(t.safety)
                } else if speech.quiet && !speech.isFinishing {
                    Text(SpeechRecorder.noInput).font(t.font.caption).foregroundStyle(t.action)
                }
            }
            .padding(16)
            .background(t.surface, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(
                speech.busy || editing ? green : t.border, lineWidth: speech.busy || editing ? 1.5 : 1))
            .shadow(color: t.ink.opacity(0.035), radius: 8, y: 4)
            Label(SpeechRecorder.simulatorDecoder
                  ? "Голос распознаётся на этом Mac. Текст можно исправить."
                  : "Речь распознаёт Apple. Текст можно исправить.",
                  systemImage: "info.circle")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var actions: some View {
        if map.analyzing {
            HStack {
                ProgressView()
                Text("Читаю ответ…")
                Spacer()
                Button("Отменить") { map.cancelReflection() }
            }
        } else if map.support {
            PageCard {
                Text("Можно сделать паузу").font(t.font.stepTitle)
                Text("Если прямо сейчас тебе грозит опасность, обратись в местную экстренную службу или к человеку рядом.")
                Button("Вернуться к карте") { pause() }
            }
        } else if draft.words.isBlank {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    unknown.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    skip.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading) { unknown; skip }
            }.disabled(!available)
        } else if map.assistant != nil || draft.followUp != nil {
            if let issue = map.issue { Text(issue).font(t.font.caption).foregroundStyle(t.inkMuted) }
            if let active = map.assistant, !words.wrappedValue.isBlank {
                AccentButton(title: active.provider == "demo" ? "Ответить в демо" : "Отправить с ИИ",
                             isDisabled: !available) {
                    editing = false
                    speech.stop()
                    map.send(n)
                }.accessibilityIdentifier("lifeMap.send")
            }
            GhostButton(title: draft.followUp != nil && words.wrappedValue.isBlank
                        ? "Пропустить уточнение" : "Сохранить без ИИ") {
                submit(.words)
            }.disabled(!available).accessibilityIdentifier("lifeMap.bypass")
        } else {
            AccentButton(title: "Сохранить и дальше", isDisabled: !available) { submit(.words) }
                .accessibilityIdentifier("lifeMap.submit")
            if map.book.round == nil {
                GhostButton(title: "Уточнить ответ или добавить пример", icon: "text.bubble") {
                    submit(.words, detail: true)
                }.disabled(!available).accessibilityIdentifier("lifeMap.clarify")
            }
        }
    }

    private var unknown: some View {
        Button("Пока не знаю") { submit(.unknown) }
            .font(t.font.bodyEmphasized).foregroundStyle(t.ink)
            .padding(.horizontal, 17).frame(minHeight: 44)
            .background(t.surfaceSecondary, in: Capsule())
            .accessibilityIdentifier("lifeMap.unknown")
    }

    private var skip: some View {
        Button { submit(.skipped) } label: {
            HStack(spacing: 6) {
                Text("Пропустить")
                Image(systemName: "arrow.right").font(.footnote)
            }.font(t.font.bodyEmphasized).frame(minHeight: 44).foregroundStyle(t.inkMuted)
        }.accessibilityIdentifier("lifeMap.skip")
    }

    private func submit(_ kind: LifeMapAnswer.Kind, detail: Bool = false) {
        speech.stop()
        editing = false
        map.submit(n, kind: kind, openDetail: detail)
    }

    private func pause() {
        speech.stop()
        editing = false
        map.home(.questions)
    }
}

struct MapRepeatView: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @State private var selection = Set<Int>()

    var body: some View {
        LifeMapPage {
            Text("К чему хочешь вернуться?").font(t.font.displaySerif(26))
            Text("Выбери номера. Сначала запишем твой свежий ответ и только потом откроем предыдущий.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 54))]) {
                ForEach(map.book.guide.questions) { q in
                    let selected = selection.contains(q.number)
                    Button {
                        if selected { selection.remove(q.number) } else { selection.insert(q.number) }
                    } label: {
                        Text(q.label).font(t.font.stepTitle)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(selected ? t.onAction : t.ink)
                            .background(selected ? t.action : t.surface, in: .rect(cornerRadius: 12))
                    }
                    .accessibilityLabel("Вопрос \(q.label). \(q.text)")
                    .accessibilityIdentifier("lifeMap.repeat.\(q.number)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if selection.count == map.book.numbers.count {
                Button("Снять выделение") { selection = [] }.frame(minHeight: 44)
            } else {
                Button("Выбрать все 20") { selection = Set(map.book.numbers) }.frame(minHeight: 44)
            }
            ForEach(map.book.guide.questions.filter { selection.contains($0.number) }) { q in
                Text("\(q.label) · \(q.text)").font(t.font.caption).foregroundStyle(t.inkMuted)
            }
        }
        .safeAreaInset(edge: .bottom) {
            AccentButton(title: "Начать повтор", isDisabled: selection.isEmpty) {
                map.book.beginRepeat(selection)
                if let n = map.book.pending.first { map.start(at: n) }
            }.accessibilityIdentifier("lifeMap.beginRepeat").padding().background(t.paper)
        }
        .navigationTitle("Повтор")
    }
}
