import SwiftUI

struct MapOverview: View {
    @Bindable var map: LifeMapSession
    @Environment(\.theme) private var t
    @State private var newArea = ""
    @State private var showAdd = false
    @State private var confirmEnd = false

    var body: some View {
        if map.book.round == nil && !map.book.isRepeating {
            MapProgramArchive(map: map)
        }
        let showDrawing = (map.book.hasDrawing || map.book.canShowInsights) && map.tab == .portrait
        if showDrawing {
            tabs
            MapPortraitView(map: map)
        }
        if map.tab == .insights && map.book.canShowInsights {
            tabs
            MapInsightsView(map: map)
        } else {
            actions
            if !showDrawing {
                tabs
                if map.tab == .questions { questions } else { areas }
            }
        }
    }

    private var tabs: some View {
        Picker("Что посмотреть", selection: $map.tab) {
            if map.book.canShowInsights { Text("Итоги").tag(LifeMapSession.Tab.insights) }
            if map.book.hasDrawing || map.book.canShowInsights { Text("Рисунок").tag(LifeMapSession.Tab.portrait) }
            Text(map.book.canShowInsights ? "Сферы" : "Сферы жизни").tag(LifeMapSession.Tab.areas)
            Text("Вопросы").tag(LifeMapSession.Tab.questions)
        }.pickerStyle(.segmented)
    }

    @ViewBuilder private var actions: some View {
        if let n = map.book.next, let q = map.book.question(n) {
            AccentButton(title: "Продолжить с вопроса \(q.label)", icon: "arrow.right") { map.start(at: n) }
                .accessibilityIdentifier("lifeMap.resume")
        }
        if map.book.round?.entry == true {
            Button("Закончить сейчас") { map.book.round = nil; map.flush() }
        }
        if map.book.isRepeating {
            Text("Прежние ответы и выгрузка записей скрыты до свежего ответа. К пропущенным номерам можно вернуться.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
            Button("Завершить повтор") { confirmEnd = true }
                .confirmationDialog("Открыть прежние ответы и закончить повтор?", isPresented: $confirmEnd,
                                    titleVisibility: .visible) {
                    Button("Завершить повтор") { map.book.endRepeat() }
                }
        }
        if !map.book.highlights.isEmpty || !map.book.marks.isEmpty {
            GhostButton(title: "Подобрать программу по карте", icon: "signpost.right", style: .quiet) {
                map.path.append(.pickFocus)
            }.accessibilityIdentifier("lifeMap.match")
        }
    }

    @ViewBuilder private var areas: some View {
        if Set(map.book.marks.map(\.areaID)).count >= 2 && !map.book.summary.isEmpty {
            Text("Мои отметки").font(t.font.sectionTitle)
            PageCard {
                ForEach(map.book.summary, id: \.0) { state, names in
                    VStack(alignment: .leading, spacing: t.spacing.xs) {
                        Text(state).font(t.font.caption).foregroundStyle(t.action)
                        Text(names).font(t.font.bodyEmphasized)
                    }
                }
            }
            Text("Все сферы").font(t.font.practiceName)
        } else {
            Text("Как сейчас идут дела?").font(t.font.sectionTitle)
            Text("Выбери важные для тебя сферы. Можно быть довольным и при этом тревожиться. Остальное оставь на потом.")
                .font(t.font.body).foregroundStyle(t.inkMuted)
        }
        PageCard {
            ForEach(map.book.areas) { area in
                if area.id != map.book.areas.first?.id { Divider() }
                Button { map.path.append(.area(area.id)) } label: {
                    HStack(spacing: t.spacing.m) {
                        MapAreaIcon(id: area.id, fallback: area.symbol).foregroundStyle(t.action)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(area.name).font(t.font.stepTitle)
                            if let mark = map.book.latestMark(area.id) {
                                if !mark.summary.isEmpty { MapSignals(mark: mark) }
                                if !mark.note.isBlank {
                                    Text(mark.note).font(t.font.caption).foregroundStyle(t.inkMuted).lineLimit(2)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: map.book.latestMark(area.id) == nil ? "plus" : "chevron.right")
                            .font(.footnote).foregroundStyle(t.inkMuted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("lifeMap.area.\(area.id)")
                .buttonStyle(.plain)
            }
        }
        GhostButton(title: "Добавить свою сферу", icon: "plus", style: .plain) {
            newArea = ""
            showAdd = true
        }.alert("Своя сфера", isPresented: $showAdd) {
            TextField("Название", text: $newArea)
            Button("Добавить") {
                let area = LifeMapGuide.Area(id: UUID().uuidString,
                                            name: newArea.trimmingCharacters(in: .whitespacesAndNewlines),
                                            symbol: "circle.dashed", goals: [])
                map.book.extraAreas.append(area)
                map.path.append(.area(area.id))
            }.disabled(newArea.isBlank)
            Button("Отмена", role: .cancel) {}
        }
    }

    @ViewBuilder private var questions: some View {
        HStack {
            Text("Ответы").font(t.font.sectionTitle)
            Spacer()
            Text("\(map.book.answeredCount) из \(map.book.numbers.count)").font(t.font.caption)
        }
        if !map.book.answers.isEmpty && !map.book.isRepeating && map.book.round == nil {
            GhostButton(title: "Ответить заново", icon: "arrow.clockwise") {
                map.path.append(.repeatQuestions)
            }.accessibilityIdentifier("lifeMap.repeat")
        }
        ForEach(0..<5, id: \.self) { section in
            let group = Array(map.book.guide.questions.dropFirst(section * 4).prefix(4))
            Text(group.first?.section ?? "").font(t.font.practiceName)
            PageCard {
                ForEach(group) { q in
                    if q.number != group.first?.number { Divider() }
                    let records = map.book.history(q.number)
                    Button {
                        if records.isEmpty { map.start(at: q.number) }
                        else { map.path.append(.history(q.number, then: nil)) }
                    } label: {
                        HStack(spacing: t.spacing.m) {
                            Text(q.label).font(t.font.stepNumber).foregroundStyle(t.action)
                            VStack(alignment: .leading, spacing: 3) {
                                if let a = records.last {
                                    Text(a.quote).font(t.font.body)
                                    Text(mapDate(a.date)).font(t.font.caption).foregroundStyle(t.inkMuted)
                                } else {
                                    Text(q.text).font(t.font.body)
                                    if map.book.drafts[q.number] != nil {
                                        Text("Черновик").font(t.font.caption).foregroundStyle(t.action)
                                    } else if map.book.hidden.contains(q.number) {
                                        Text("Повтор").font(t.font.caption).foregroundStyle(t.action)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(t.inkMuted)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lifeMap.row.\(q.number)")
                }
            }
        }
    }
}

func mapDate(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute().locale(Locale(identifier: "ru_RU")))
}

struct MapSignals: View {
    let mark: LifeMapMark
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            if let value = mark.satisfaction {
                Label(value.rawValue, systemImage: value == .content ? "checkmark.circle" :
                        value == .mixed ? "circle.lefthalf.filled" : "minus.circle")
                    .foregroundStyle(value == .content ? t.inkMuted : t.action)
            }
            if let value = mark.concern {
                Label(value.rawValue, systemImage: value == .calm ? "water.waves" : "waveform.path")
                    .foregroundStyle(value == .calm ? t.inkMuted : t.action)
            }
        }.font(t.font.caption).accessibilityElement(children: .combine)
    }
}

struct MapAreaView: View {
    let map: LifeMapSession
    let area: LifeMapGuide.Area
    @Environment(\.theme) private var t
    @State private var satisfaction: LifeMapMark.Satisfaction?
    @State private var concern: LifeMapMark.Concern?
    @State private var note = ""
    @State private var confirmExit = false
    @Environment(\.dynamicTypeSize) private var type

    private var changed: Bool { satisfaction != nil || concern != nil || !note.isBlank }
    private var marks: [LifeMapMark] { map.book.marks.filter { $0.areaID == area.id }.reversed() }
    private var linked: [LifeMapAnswer] { map.book.highlights.filter { $0.areaID == area.id } }

    var body: some View {
        LifeMapPage {
            Text(area.name).font(t.font.displaySerif(29))
            if let previous = marks.first {
                PageCard {
                    Text(mapDate(previous.date)).font(t.font.caption).foregroundStyle(t.inkMuted)
                    MapSignals(mark: previous)
                    if !previous.note.isBlank { Text(previous.note) }
                }
                Button("Подобрать программу для этой сферы") { map.path.append(.goals(.area(area.id))) }
                    .disabled(changed)
                Text("Новая отметка").font(t.font.sectionTitle)
            }
            picker("Насколько тебя всё устраивает?", LifeMapMark.Satisfaction.allCases, $satisfaction)
            picker("Что ты чувствуешь по этому поводу?", LifeMapMark.Concern.allCases, $concern)
            TextField("Что хочется сохранить или изменить?", text: $note, axis: .vertical)
                .lineLimit(3...8).padding(t.spacing.m).background(t.surface, in: .rect(cornerRadius: 14))
                .accessibilityIdentifier("lifeMap.areaNote")
            AccentButton(title: "Сохранить отметку", isDisabled: !changed) {
                var mark = LifeMapMark(area.id)
                mark.satisfaction = satisfaction
                mark.concern = concern
                mark.note = note
                map.book.marks.append(mark)
                map.home(.areas)
            }.accessibilityIdentifier("lifeMap.saveMark")
            if !linked.isEmpty {
                Text("Связанные ответы").font(t.font.sectionTitle)
                ForEach(linked) { a in
                    Button("\(a.question.label) · \(a.quote)") { map.path.append(.history(a.question.number, then: nil)) }
                        .disabled(changed)
                }
            }
            if marks.count > 1 {
                Text("Раньше").font(t.font.sectionTitle)
                ForEach(marks.dropFirst()) { m in
                    PageCard {
                        Text(mapDate(m.date)).font(t.font.caption)
                        MapSignals(mark: m)
                        if !m.note.isBlank { Text(m.note) }
                    }
                }
            }
        }
        .navigationTitle("Сферы жизни")
        .navigationBarBackButtonHidden(changed)
        .toolbar {
            if changed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { confirmExit = true }
                }
            }
        }
        .confirmationDialog("Убрать несохранённую отметку?", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("Убрать", role: .destructive) { map.home(.areas) }
        }
        .interactiveDismissDisabled(changed)
    }

    private func picker<T>(_ title: String, _ values: [T], _ selection: Binding<T?>) -> some View
    where T: RawRepresentable & Hashable, T.RawValue == String {
        VStack(alignment: .leading, spacing: t.spacing.s) {
            Text(title).font(t.font.stepTitle)
            let layout = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                ForEach(values, id: \.self) { value in
                    let selected = selection.wrappedValue == value
                    Button {
                        selection.wrappedValue = selected ? nil : value
                    } label: {
                        Text(value.rawValue)
                            .font(t.font.caption).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(selected ? t.actionSubtle : t.surface, in: .rect(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? t.action : t.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}
