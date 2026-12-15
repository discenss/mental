import SwiftUI

struct MapAnswerView: View {
    let map: LifeMapSession
    let number: Int
    let next: Int?
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var type
    @State private var showComparisonFields = false

    private var history: [LifeMapAnswer] { map.book.history(number) }
    private var responses: [LifeMapAnswer] { history.filter { $0.kind == .words } }

    var body: some View {
        LifeMapPage {
            if let q = map.book.question(number) {
                Text(q.section).font(t.font.labelUppercase).foregroundStyle(t.action)
                Text(q.text).font(t.font.practiceName)
                if let current = history.last {
                    if current.kind == .words {
                        if responses.count >= 2 {
                            compare
                        } else {
                            record(current)
                        }
                        additions(current)
                        Button("Подобрать программу по этому ответу") {
                            map.path.append(.goals(.answer(current.id)))
                        }.frame(minHeight: 44)
                    } else {
                        record(current)
                    }
                    if history.count > (current.kind == .words ? min(2, responses.count) : 1) {
                        DisclosureGroup("Все записи по датам") {
                            ForEach(history.reversed()) { entry in record(entry) }
                        }
                    }
                }
                if let next { continueButton(next) }
                else {
                    AccentButton(title: "К моей карте") { map.home(.questions) }
                        .accessibilityIdentifier("lifeMap.toOverview")
                }
                if !map.book.isRepeating {
                    GhostButton(title: "Ответить ещё раз", icon: "arrow.clockwise", style: .plain) {
                        map.book.beginRepeat([number])
                        map.start(at: number)
                    }
                }
            }
        }.navigationTitle("Вопрос \(String(format: "%02d", number))")
    }

    private func continueButton(_ n: Int) -> some View {
        AccentButton(title: "Следующий вопрос", icon: "arrow.right") { map.start(at: n) }
            .accessibilityIdentifier("lifeMap.next")
    }

    @ViewBuilder private var compare: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout {
            ForEach(responses.suffix(2)) { entry in
                record(entry, compact: true)
            }
        }
        if responses.suffix(2).contains(where: { $0.usedSimple }), let q = map.book.question(number) {
            DisclosureGroup("Как звучал вопрос проще") { Text(q.simple).font(t.font.body) }
        }
        Text("Что ты замечаешь в этих двух ответах?").font(t.font.stepTitle)
            .accessibilityIdentifier("lifeMap.compare")
        Text("Были ли обстоятельства похожи? Если всё осталось как прежде, это тоже можно записать.")
            .font(t.font.caption).foregroundStyle(t.inkMuted)
        if let current = responses.last {
            DisclosureGroup("Записать, что я вижу", isExpanded: $showComparisonFields) {
                VStack(spacing: t.spacing.l) {
                    field("Что осталось прежним", current, \.same)
                    field("Что я теперь понимаю иначе", current, \.interpretation)
                    field("Что я теперь делаю иначе", current, \.action)
                    field("С чем я это связываю", current, \.reason)
                }.padding(.top, t.spacing.s)
            }
        }
    }

    private func record(_ a: LifeMapAnswer, compact: Bool = false) -> some View {
        PageCard(padding: compact ? 10 : 16) {
            if compact {
                Text(a.id == responses.last?.id ? "Сейчас" : "Раньше")
                    .font(t.font.stepTitle).foregroundStyle(t.action)
            }
            Text(mapDate(a.date)).font(t.font.caption).foregroundStyle(t.inkMuted)
            if a.usedSimple && !compact {
                Text("Проще").font(t.font.caption).foregroundStyle(t.inkMuted)
                Text(a.question.simple).font(t.font.caption)
            }
            Text(a.kind == .words ? a.words : a.kind.title)
                .font(compact ? t.font.body : t.font.bodyReading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let area = map.book.area(a.areaID) { Text(area.name).font(t.font.caption) }
            if a.id != history.last?.id || compact {
                ForEach(a.additions, id: \.0) { label, text in
                    Text(label).font(t.font.caption).foregroundStyle(t.inkMuted)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func additions(_ entry: LifeMapAnswer) -> some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            Text("К какой сфере относится ответ?").font(t.font.stepTitle)
            Picker("Сфера жизни", selection: binding(entry, \.areaID)) {
                Text("Без привязки").tag(String?.none)
                ForEach(map.book.areas) { area in Text(area.name).tag(Optional(area.id)) }
            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
            field(entry.followUp ?? entry.question.probe, entry, \.clarification)
            field("Мой пример", entry, \.example)
            field("Что я хочу поправить", entry, \.correction)
            Text("Дополнения сохраняются отдельно. Первый ответ останется дословным.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
        }
    }

    private func binding<T>(_ entry: LifeMapAnswer, _ key: WritableKeyPath<LifeMapAnswer, T>) -> Binding<T> {
        Binding(get: { (history.first { $0.id == entry.id } ?? entry)[keyPath: key] },
                set: { value in
                    guard var updated = history.first(where: { $0.id == entry.id }) else { return }
                    updated[keyPath: key] = value
                    map.book.updateNotes(updated)
                })
    }

    private func field(_ label: String, _ entry: LifeMapAnswer,
                       _ key: WritableKeyPath<LifeMapAnswer, String>) -> some View {
        VStack(alignment: .leading, spacing: t.spacing.s) {
            Text(label).font(t.font.stepTitle)
            TextField("По желанию", text: binding(entry, key), axis: .vertical)
                .lineLimit(2...8).accessibilityLabel(label)
                .padding(t.spacing.m).background(t.surface, in: .rect(cornerRadius: 12))
        }
    }
}
