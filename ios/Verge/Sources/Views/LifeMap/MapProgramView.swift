import SwiftUI

struct MapProgramView: View {
    let map: LifeMapSession
    let screen: LifeMapSession.Screen
    let onEnrolled: () -> Void
    @Environment(\.theme) private var t

    var body: some View {
        Group {
            switch screen {
            case .pickFocus:
                LifeMapPage { focusPicker }.task { await map.loadModules() }
            case .goals(let focus):
                LifeMapPage { goalPicker(focus) }
            case .suggestion(let focus, let code):
                LifeMapPage { suggestion(focus, code) }.task { await map.loadModules() }
            case .catalog:
                LifeMapPage { catalog }.task { await map.loadModules(refresh: true) }
            case .module(let code):
                if let module = map.modules?.first(where: { $0.code == code }) {
                    ModuleDetailView(module: module) {
                        map.flush()
                        guard !map.saveFailed else { return }
                        Task {
                            if await map.enroll(code) { onEnrolled() }
                        }
                    }
                    .disabled(map.busy)
                    .navigationBarBackButtonHidden(map.busy)
                    .safeAreaInset(edge: .bottom) {
                        if map.busy { ProgressView().padding() }
                        else if let message = map.networkMessage {
                            Text(message).padding().background(t.surface)
                        }
                    }
                }
            default: EmptyView()
            }
        }
        .navigationTitle(screen == .catalog ? "Все программы" : "Подбор программы")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var focusPicker: some View {
        Text("С чего хочется начать?").font(t.font.displaySerif(27))
        if let finding = map.book.insights.suggestion, let goal = finding.goal {
            row("По ответам · " + map.programTitle(goal), finding.title + " · №" + finding.numbers) {
                map.path.append(.suggestion(.insight, goal.code))
            }.accessibilityIdentifier("lifeMap.insightGoal")
        }
        catalogButton
        Text("Можно выбрать одну отметку или свои слова и указать цель самостоятельно.")
            .foregroundStyle(t.inkMuted)
        ForEach(map.book.areas) { area in
            if let mark = map.book.latestMark(area.id) {
                row(area.name, [mark.summary, mark.note].filter { !$0.isBlank }.joined(separator: "\n")) {
                    map.path.append(.goals(.area(area.id)))
                }.accessibilityIdentifier("lifeMap.focus.\(area.id)")
            }
        }
        ForEach(map.book.highlights) { a in
            row("Вопрос \(a.question.label)", a.quote) {
                map.path.append(.goals(.answer(a.id)))
            }.accessibilityIdentifier("lifeMap.focus.\(a.question.number)")
        }
    }

    @ViewBuilder private func goalPicker(_ focus: LifeMapBook.Focus) -> some View {
        if let context = map.book.context(focus) {
            let short = map.book.suggestedGoals(for: focus)
            PageCard {
                Text(context.label).font(t.font.caption).foregroundStyle(t.action)
                Text(context.words)
            }
            Text("Что ты хочешь изменить?").font(t.font.displaySerif(25))
            Text("Темы связаны с выбранной частью карты. Реши, что подходит именно тебе.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
            if !short.isEmpty {
                goalRows(short, focus)
                DisclosureGroup("Другая цель") {
                    goalRows(map.book.programGoals.filter { !short.contains($0) }, focus)
                }
            } else { goalRows(map.book.programGoals, focus) }
            catalogButton
            Button("Пока ничего") { map.home(map.tab) }.frame(minHeight: 44)
        }
    }

    private func goalRows(_ goals: [LifeMapGuide.Goal], _ focus: LifeMapBook.Focus) -> some View {
        ForEach(goals) { g in
            row(g.title) { map.path.append(.suggestion(focus, g.code)) }
                .accessibilityIdentifier("lifeMap.goal.\(g.code)")
        }
    }

    @ViewBuilder private func suggestion(_ focus: LifeMapBook.Focus, _ code: String) -> some View {
        if let goal = map.book.programGoals.first(where: { $0.code == code }),
           let context = map.book.context(focus) {
            Text("Может подойти").font(t.font.labelUppercase).foregroundStyle(t.action)
            HStack(spacing: 14) {
                ProgramArtwork(code: code, size: 76)
                Text(map.programTitle(goal)).font(t.font.displaySerif(28))
            }
            PageCard {
                Text(context.label).font(t.font.caption).foregroundStyle(t.inkMuted)
                Text(context.words)
                Divider()
                Text(focus == .insight ? "Что можно попробовать" : "Моя цель").font(t.font.caption).foregroundStyle(t.inkMuted)
                Text(goal.title).font(t.font.stepTitle)
            }
            Text(goal.why).font(t.font.bodyReading)
            PageCard {
                Text("Вопрос на пробу").font(t.font.caption).foregroundStyle(t.action)
                Text(goal.trial).font(t.font.practiceName)
            }
            if let modules = map.modules {
                if modules.contains(where: { $0.code == code }) {
                    AccentButton(title: "О программе", icon: "arrow.right") {
                        map.path.append(.module(code))
                    }.accessibilityIdentifier("lifeMap.about")
                } else {
                    Text("Сейчас этой программы нет в каталоге. К карте можно вернуться позже.")
                }
            } else { loading }
            catalogButton
            GhostButton(title: "Вернуться к карте", style: .plain) { map.home(map.tab) }
        }
    }

    private var catalogButton: some View {
        GhostButton(title: "Все программы", icon: "list.bullet") { map.path.append(.catalog) }
    }

    @ViewBuilder private var catalog: some View {
        if let modules = map.modules {
            if modules.isEmpty { Text("В каталоге пока нет доступных программ.") }
            ForEach(modules) { module in
                Button { map.path.append(.module(module.code)) } label: {
                    ProgramCatalogRow(module: module)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("program." + module.code)
            }
        } else { loading }
    }

    @ViewBuilder private var loading: some View {
        if let message = map.networkMessage {
            Text(message)
            Button("Повторить") { Task { await map.loadModules() } }
        } else { ProgressView() }
    }

    private func row(_ title: String, _ subtitle: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PageCard {
                HStack {
                    Text(title).font(t.font.stepTitle)
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(t.action)
                }
                if let subtitle { Text(subtitle) }
            }
        }.buttonStyle(.plain)
    }
}
