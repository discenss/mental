import SwiftUI

struct MapInsightsView: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var all = false
    private var green: Color { Color(light: 0x256A58, dark: 0x97D7BC) }

    var body: some View {
        let report = map.book.insights
        let visible = report.visible
        let lead = report.suggestion ?? visible.first(where: { $0.decision == true || $0.inferred })
            ?? visible.first(where: { $0.repeated && $0.topic != nil }) ?? visible.first
        let strength = visible.first { $0.tone == .resource && $0.id != lead?.id }
        let other = visible.filter { $0.id != lead?.id && $0.id != strength?.id }
        VStack(alignment: .leading, spacing: t.spacing.l) {
            header(report)
            Button { map.path.append(.catalog) } label: {
                HStack {
                    Label("Все программы", systemImage: "books.vertical")
                    Spacer()
                    if let modules = map.modules {
                        Text(String(modules.count)).font(t.font.bodyEmphasized)
                    }
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(t.font.body).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("lifeMap.catalog")
            .task { await map.loadModules() }
            MapReviewControls(map: map)
            if let lead {
                finding(lead)
                if let goal = report.suggestion?.goal { program(goal) }
            } else {
                PageCard {
                    Text("Пока нет явных связей").font(t.font.practiceName)
                    Text("Открой ответ и укажи, какой сферы он касается. Тогда рядом появится твоя отметка.")
                    Button("К моим ответам") { map.tab = .questions }
                }
            }
            if let strength { finding(strength) }
            if !other.isEmpty {
                DisclosureGroup(isExpanded: $all) {
                    ForEach(other) { item in finding(item).padding(.top, 12) }
                } label: {
                    Text("Другие наблюдения · \(other.count)").font(t.font.stepTitle)
                        .frame(minHeight: 44)
                }
            }
            let hidden = report.findings.filter { $0.decision == false }
            if !hidden.isEmpty {
                DisclosureGroup("Не подошло · \(hidden.count)") {
                    ForEach(hidden) { item in
                        HStack {
                            Text(item.title).font(t.font.body)
                            Spacer()
                            Button("Вернуть") { decide(item, nil) }.frame(minHeight: 44)
                        }
                    }
                }
            }
            MapChangeHistory(map: map)
            Text("Для разбора на устройстве используются фразы из ответов и твои отметки. «Не про меня» убирает связь из подбора.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
            GhostButton(title: "Подобрать программу самостоятельно", icon: "signpost.right", style: .quiet) {
                map.path.append(.pickFocus)
            }.accessibilityIdentifier("lifeMap.match")
            if let n = map.book.next, let q = map.book.question(n) {
                AccentButton(title: "Продолжить с вопроса \(q.label)") { map.start(at: n) }
                    .accessibilityIdentifier("lifeMap.resume")
            }
        }
    }

    private func header(_ report: MapInsights) -> some View {
        let count = map.book.reviewAnswers.count
        let marks = Set(map.book.marks.map(\.areaID)).count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Что связывает ответы").font(t.font.sectionTitle)
                    .accessibilityIdentifier("lifeMap.result")
                Text("Ответов \(count) из \(map.book.numbers.count)  ·  Отмечено сфер \(marks)")
                    .font(t.font.caption).foregroundStyle(t.inkMuted)
            }
            Spacer(minLength: 0)
            Button { map.tab = .portrait } label: {
                MapBloom(items: map.book.personalItems(report), compact: true)
                    .frame(width: 70, height: 70)
            }.accessibilityLabel("Открыть рисунок карты")
        }
    }

    private func finding(_ item: MapFinding) -> some View {
        let color = item.tone == .resource ? green : t.action
        let tag: String = {
            if item.decision == true { return "Тебе это знакомо" }
            if item.tone == .resource { return "Что помогает" }
            if item.isComparison { return "Сравни два ответа" }
            if item.isLink { return "Возможная связь" }
            if item.area != nil { return item.marks.isEmpty ? "Одна сфера в разных ответах" : "Ответы и твоя отметка" }
            return item.repeated ? "Встречается несколько раз" : "Из твоих слов"
        }()
        return PageCard {
            HStack {
                Image(systemName: item.tone == .resource ? "leaf" : "link")
                Text(tag).font(t.font.caption)
                Spacer(minLength: 0)
                if item.inferred { Text("С ИИ").font(t.font.caption) }
            }.foregroundStyle(color)
            Text(item.title).font(t.font.practiceName)
            Text(item.question).font(t.font.bodyReading).fixedSize(horizontal: false, vertical: true)
            if item.goal != nil && item.decision == nil && (item.isComparison || !item.repeated) {
                Text("Если это про тебя, нажми «Похоже», чтобы увидеть программу по этой теме.")
                    .font(t.font.caption).foregroundStyle(t.inkMuted)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(item.sources.prefix(2)) { evidence in source(evidence, color) }
                if item.sources.count > 2 {
                    DisclosureGroup("Ещё · \(item.sources.count - 2)") {
                        ForEach(item.sources.dropFirst(2)) { evidence in source(evidence, color) }
                    }.font(t.font.caption)
                }
            }
            ForEach(item.marks) { mark in
                if let area = map.book.area(mark.areaID), !mark.summary.isEmpty {
                    Button { map.path.append(.area(area.id)) } label: {
                        HStack {
                            MapAreaIcon(id: area.id, fallback: area.symbol)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(area.name).font(t.font.caption)
                                MapSignals(mark: mark)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .padding(10).background(t.surfaceSecondary, in: .rect(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
            }
            if ["approval", "help", "compareCloseness"].contains(item.topic?.code ?? "") {
                Button("Выбрать, что хочется изменить") {
                    map.path.append(.goals(.observation(item.id)))
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("lifeMap.clarifyGoal")
            }
            Divider()
            if item.decision == true {
                Button("Отменить отметку") { decide(item, nil) }
                    .font(t.font.caption).frame(minHeight: 44)
            } else {
                HStack(spacing: 14) {
                    Button { decide(item, true) } label: {
                        Label("Похоже", systemImage: "checkmark").padding(.horizontal, 16)
                            .frame(minHeight: 44).background(green.opacity(0.1), in: .capsule)
                    }.foregroundStyle(green).accessibilityIdentifier("lifeMap.accept." + key(item))
                    Button("Не про меня") { decide(item, false) }
                        .foregroundStyle(t.inkMuted).frame(minHeight: 44)
                        .accessibilityIdentifier("lifeMap.dismiss." + key(item))
                }.font(t.font.bodyEmphasized)
            }
        }
    }

    private func key(_ item: MapFinding) -> String { item.topic?.code ?? item.area?.id ?? "" }

    private func source(_ evidence: MapEvidence, _ color: Color) -> some View {
        Button { map.path.append(.history(evidence.id, then: nil)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(evidence.record.question.label).font(t.font.stepNumber).foregroundStyle(color)
                Text("«\(evidence.excerpt)»").lineLimit(3).font(t.font.body)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(t.inkMuted)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("lifeMap.source.\(evidence.id)")
    }

    private func program(_ goal: LifeMapGuide.Goal) -> some View {
        Button { map.path.append(.suggestion(.insight, goal.code)) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Почему эта программа").font(t.font.caption).foregroundStyle(green)
                    Text(map.programTitle(goal)).font(t.font.practiceName)
                    Text(goal.title).font(t.font.body)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(green)
            }
            .multilineTextAlignment(.leading).padding(t.spacing.l)
            .background(green.opacity(0.09), in: .rect(cornerRadius: t.corners.card))
        }.buttonStyle(.plain).accessibilityIdentifier("lifeMap.recommended")
    }

    private func decide(_ item: MapFinding, _ value: Bool?) {
        withAnimation(reduced ? nil : .easeInOut(duration: 0.23)) { map.book.decide(item, value) }
        map.flush()
    }
}

private struct MapChangeHistory: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t

    var body: some View {
        let repeated = map.book.reviewAnswers.filter { entry in
            map.book.history(entry.question.number).filter { $0.kind == .words }.count > 1
        }
        let areas = map.book.areas.filter { area in map.book.marks.filter { $0.areaID == area.id }.count > 1 }
        if !areas.isEmpty || !repeated.isEmpty {
            DisclosureGroup("Сравнить по датам") {
                ForEach(areas) { area in
                    let marks = map.book.marks.filter { $0.areaID == area.id }
                    if let first = marks.first, let last = marks.last {
                        Button { map.path.append(.area(area.id)) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(area.name).font(t.font.stepTitle)
                                ForEach([first, last]) { mark in
                                    Text(mapDate(mark.date)).font(t.font.caption).foregroundStyle(t.inkMuted)
                                    Text(mark.summary.isEmpty ? "Есть запись" : mark.summary)
                                }
                            }.padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                }
                ForEach(repeated) { item in
                    Button("№\(item.question.label) · \(item.question.section)") {
                        map.path.append(.history(item.question.number, then: nil))
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
        } else if let date = map.book.reviewAnswers.map(\.date).min() {
            Text("Первая запись · \(mapDate(date)). Чтобы увидеть, что изменилось, открой «Вопросы» и выбери «Ответить заново».")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
        }
    }
}

private struct MapReviewControls: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @State private var provider: MapAssistant?
    @State private var notice: String?
    @State private var sending: Task<Void, Never>?
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let review = map.book.currentReview {
                HStack {
                    Label(MapAssistant(provider: review.provider).name ?? "С ИИ", systemImage: "checkmark.circle")
                    Spacer()
                    Button("Убрать разбор с ИИ") {
                        map.book.review = nil
                        map.flush()
                    }.frame(minHeight: 44)
                }
            } else if let provider, let name = provider.name, provider.provider != "demo" {
                let local = provider.provider == "local"
                if sending != nil {
                    HStack {
                        ProgressView()
                        Text("Сопоставляем ответы…")
                        Button("Отменить") { sending?.cancel(); map.cancelReflection() }
                    }
                } else {
                    Button { confirm = true } label: {
                        HStack {
                            Image(systemName: "sparkles")
                            Text(local ? "Разобрать с Qwen на Mac" : "Разобрать ответы с ИИ")
                                .font(t.font.bodyEmphasized)
                            Spacer()
                            Image(systemName: local ? "lock" : "chevron.right")
                        }
                        .foregroundStyle(t.action).padding(.horizontal, 16)
                        .frame(minHeight: 48).background(t.actionSubtle, in: .rect(cornerRadius: 14))
                    }
                        .accessibilityIdentifier("lifeMap.review")
                        .confirmationDialog(local ? "Разобрать ответы на этом Mac?" : "Разобрать ответы с помощью \(name)?", isPresented: $confirm,
                                            titleVisibility: .visible) {
                            Button(local ? "Разобрать на Mac" : "Отправить в \(name)") {
                                notice = nil
                                sending = Task {
                                    notice = await map.reviewSavedAnswers(with: provider, consent: true)
                                    sending = nil
                                }
                            }
                            Button("Отмена", role: .cancel) {}
                        } message: {
                            let intro = local ? "Qwen получит данные на этом Mac. В интернет ничего не отправляется." : "Verge передаст данные через свой сервер в \(name)."
                            Text("\(intro) В разбор войдут номера вопросов и последние ответы (\(map.book.reviewAnswers.count)), включая уточнения и примеры. Поправки заменят исходные слова. Формулировки вопросов, черновики, прежние версии и оценки сфер не передаются. Разрешение действует один раз.")
                        }
                }
            }
            if let notice { Text(notice).foregroundStyle(t.action) }
        }
        .font(t.font.caption).foregroundStyle(t.inkMuted)
        .task { provider = await map.availableAssistant() }
        .onDisappear { sending?.cancel() }
    }
}
