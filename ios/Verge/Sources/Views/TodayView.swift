import SwiftUI

/// Главный экран: день маршрута.
///
/// «Тёплый обзор» (v3): компактная шапка `BrandBar` вместо навбара и большого градиентного
/// hero, единое вступление (приветствие, неделя/день, название дня, фокус абзацем),
/// практика, затем задание. `ScrollView` с `.refreshable`, основное действие закреплено
/// внизу экрана (как в `DayFlowView`), а не в конце ленты. Содержание — из Mental.
///
/// Состояния по `status`: `active` (утро/вечер), `selfcheck_due`, `program_test_due`
/// (v2: входной/финальный тест программы), `completed`.
struct TodayView: View {
    @StateObject private var vm = TodayViewModel()
    @EnvironmentObject private var auth: AuthViewModel
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .callout) private var leadLineSpacing: CGFloat = 4

    @State private var showAskAI = false
    @State private var showNote = false
    @State private var showEveningFlow = false
    @State private var showSelfcheck = false
    @State private var visit: ProgramVisit?
    @State private var showRoutes = false
    @State private var showMirror = ZerkaloQA.opensGameOnLaunch
    @State private var mapRevision = 0
    @State private var pendingClockRefresh = false

    /// Куда вернулись при последнем скролле (см. `scrollAnchor(_:space:)`) — нужно,
    /// чтобы вернуться к тому же месту после сворачивания/возврата на экран.
    @State private var topAnchorID: String?
    private static let scrollSpace = "todayScroll"

    var body: some View {
        ZStack(alignment: .top) {
            t.paper.ignoresSafeArea()

            VStack(spacing: 0) {
                // шапка закреплена над лентой, поэтому контент не уходит под статус-бар
                BrandBar(routeName: vm.enrollment?.name)

                ScrollViewReader { scrollProxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: t.spacing.section) {
                            LifeMapEntry(onboarding: false) { visit = .map }
                                .id(mapRevision)
                            if vm.hasRoute { MirrorEntry { showMirror = true } }
                            if let error = vm.error {
                                ErrorBanner(error: error) { vm.load() }
                                    .onAppear { if error.requiresSignOut { auth.handleUnauthorized() } }
                            }

                            if let warning = vm.mapProblem {
                                Text(warning).font(t.font.caption).foregroundStyle(t.safety)
                            }
                            content
                        }
                        .padding(.horizontal, t.spacing.section)
                        .padding(.top, t.spacing.xl)
                        .padding(.bottom, t.spacing.xxl)
                    }
                    .coordinateSpace(name: Self.scrollSpace)
                    .onPreferenceChange(ScrollAnchorKey.self) { updateTopAnchor($0) }
                    .onChange(of: scrollRestoreTrigger) { _ in restoreScroll(using: scrollProxy) }
                    .refreshable { await vm.refresh() }
                }

                if let primary = primaryAction {
                    bottomBar(primary)
                }
            }
        }
        .navigationBarHidden(true)             // шапку рисует BrandBar
        .task {
            mapRevision += 1
            vm.load()
            #if DEBUG && targetEnvironment(simulator)
            if QABootstrap.openPrograms { showRoutes = true }
            #endif
        }
        .onChange(of: auth.clockRevision) { _, _ in
            if showEveningFlow || vm.isSubmitting {
                pendingClockRefresh = true
            } else {
                vm.load()
            }
        }
        .onChange(of: showEveningFlow || vm.isSubmitting) { _, busy in
            if !busy && pendingClockRefresh {
                pendingClockRefresh = false
                vm.load()
            }
        }
        .onDisappear { vm.cancelLoading() }
        .sheet(isPresented: $showAskAI) { AskAIView(context: aiContext) }
        .sheet(isPresented: $showNote) {
            NoteSheet { text in Task { await vm.addNote(text) } }
        }
        .sheet(isPresented: $showEveningFlow, onDismiss: { mapRevision += 1 }) {
            DayFlowView(vm: vm) { showEveningFlow = false }
        }
        .sheet(isPresented: $showSelfcheck) {
            if let eid = vm.eid {
                SelfcheckView(eid: eid) {
                    showSelfcheck = false
                    vm.load()
                }
            }
        }
        .sheet(item: $visit, onDismiss: { mapRevision += 1; vm.refreshProgram() }) { item in
            LifeMapView(visit: item) {
                visit = nil
                vm.load()
            }
        }
        .sheet(isPresented: $showRoutes, onDismiss: { mapRevision += 1; vm.load() }) {
            OnboardingView(choosingRoute: true) { showRoutes = false }
        }
        .fullScreenCover(isPresented: $showMirror) { MirrorPlayView() }
        // Вводный экран недели — отдельный шит, а не карточка в ленте (показывается
        // один раз, в день 1; флаг выставляет vm при загрузке дня).
        .sheet(isPresented: $vm.showWeekIntro) {
            if let intro = vm.day?.weekIntro {
                WeekIntroSheet(intro: intro, week: vm.day?.week ?? 1) {
                    vm.showWeekIntro = false
                }
            }
        }
    }

    /// «Неделя N · День M» — только достоверные данные модели; без общего номера дня и
    /// без хардкода длины программы.
    private func weekDayLine(_ day: DayResponse) -> String? {
        guard let w = day.week, let d = day.day else { return nil }
        return L10n("today.weekDay").format(w, d)
    }

    private var aiContext: String? {
        guard let day = vm.day, day.isActive else { return nil }
        return [day.dayTitle, vm.focusStep?.focus].compactMap { $0 }.joined(separator: "\n")
    }

    // MARK: - Кнопка внизу экрана

    /// Единственное действие, которое двигает день вперёд (открыть/закрыть) —
    /// закреплено внизу экрана, видно без скролла (см. design-критику: раньше кнопка
    /// была в конце ленты и требовала скролла до низа).
    private struct PrimaryAction {
        let title: LocalizedStringKey
        var isLoading = false
        var icon: String? = nil
        /// Пояснение результата под кнопкой (для «Открыть день»).
        var hint: LocalizedStringKey? = nil
        let action: () -> Void
    }

    private var primaryAction: PrimaryAction? {
        guard let day = vm.day, vm.hasRoute,
              !day.isCompleted, !day.isSelfcheckDue, !day.isProgramTestDue,
              !vm.isDoneToday else { return nil }
        if vm.session == .morning {
            // чтение практики и заметки день не продвигают — только эта кнопка
            return PrimaryAction(title: "today.openDay", isLoading: vm.isSubmitting,
                                 icon: "arrow.right", hint: "today.openDayHint") {
                Task { await vm.openDay() }
            }
        }
        return PrimaryAction(title: "today.closeDay") { showEveningFlow = true }
    }

    private func bottomBar(_ primary: PrimaryAction) -> some View {
        VStack(spacing: t.spacing.s) {
            AccentButton(title: primary.title, isLoading: primary.isLoading,
                         icon: primary.icon, action: primary.action)
            // на accessibility-размерах пояснение скрыто, чтобы не съедать ленту
            if let hint = primary.hint, !dynamicTypeSize.isAccessibilitySize {
                Text(hint)
                    .font(t.font.caption)
                    .foregroundStyle(t.inkMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, t.spacing.section)
        .padding(.vertical, t.spacing.m)
        .background(t.paper)
        .overlay(alignment: .top) { Divider().foregroundStyle(t.border) }
    }

    // MARK: - Сохранение позиции скролла

    /// Меняется только когда загружается действительно другой день/сессия — это триггер
    /// для однократной попытки восстановить сохранённый скролл (срабатывает и на первой
    /// загрузке, потому что значение меняется с "0-0-morning" на реальные id/день/сессию).
    private var scrollRestoreTrigger: String {
        "\(vm.eid ?? 0)-\(vm.day?.day ?? 0)-\(vm.session.rawValue)"
    }

    private var scrollAnchorStorageKey: String? {
        guard let eid = vm.eid, let day = vm.day?.day else { return nil }
        return "ridge_scroll_anchor_\(eid)_\(day)_\(vm.session.rawValue)"
    }

    /// Считаем якорем «верхним» тот, что ближе всего к верху видимой области (сразу
    /// под hero, поэтому допускаем небольшой отрицательный minY).
    private func updateTopAnchor(_ offsets: [String: CGFloat]) {
        let visible = offsets.filter { $0.value > -40 && $0.value < 300 }
        guard let nearest = visible.min(by: { abs($0.value) < abs($1.value) })?.key,
              nearest != topAnchorID else { return }
        topAnchorID = nearest
        if let key = scrollAnchorStorageKey {
            UserDefaults.standard.set(nearest, forKey: key)
        }
    }

    private func restoreScroll(using scrollProxy: ScrollViewProxy) {
        guard let key = scrollAnchorStorageKey,
              let saved = UserDefaults.standard.string(forKey: key) else { return }
        // Сразу после загрузки якоря ещё не расставлены по экрану — даём лейауту кадр.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            scrollProxy.scrollTo(saved, anchor: .top)
        }
    }

    // MARK: - Содержимое по состоянию

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.day == nil {
            ProgressView().tint(t.terracotta).frame(maxWidth: .infinity, minHeight: 160)
        } else if !vm.hasRoute {
            PageCard {
                Label("Подбор программы", systemImage: "signpost.right")
                    .font(t.font.caption).foregroundStyle(t.action)
                Text("С чего начать?").font(t.font.displaySerif(28))
                Text("Ответь на 7–10 вопросов или выбери программу по своей карте жизни.")
                    .font(t.font.bodyReading).foregroundStyle(t.inkMuted)
                AccentButton(title: "Выбрать маршрут", icon: "arrow.right") { showRoutes = true }
                    .accessibilityIdentifier("today.chooseRoute")
            }
            MirrorEntry { showMirror = true }
        } else if let day = vm.day {
            if day.isCompleted {
                completedState
            } else if day.isProgramTestDue {
                if let eid = vm.eid, let kind = day.testKind {
                    ProgramBoundary(eid: eid, kind: kind, offerStart: vm.canOfferStart,
                                    hasBaseline: vm.program?.before.isEmpty == false,
                                    open: { visit = .start(eid) }, reload: { vm.load() })
                        .id("\(eid)-\(kind.rawValue)")
                } else {
                    Button("Обновить программу") { vm.load() }
                }
            } else if day.isSelfcheckDue {
                selfcheckDueState(week: day.week ?? 0, isV2: day.schema >= 2)
            } else if vm.isDoneToday {
                doneTodayState
            } else {
                if vm.canOfferStart, let eid = vm.eid {
                    ProgramStartOption { visit = .start(eid) }
                }
                activeDay(day)
            }
        }
    }

    private var completedState: some View {
        PageCard {
            Label("Программа завершена", systemImage: "flag.checkered")
                .font(t.font.stepTitle).foregroundStyle(t.action)
            if let log = vm.program, !log.before.isEmpty {
                Text("Что изменилось?").font(t.font.displaySerif(28))
                Text(log.after.isEmpty ? "Вернись к нескольким вопросам из своей карты. Сначала ответь, затем сравни записи." :
                     "Твои ответы в начале и после программы теперь можно посмотреть рядом.")
                    .font(t.font.bodyReading)
                AccentButton(title: "Посмотреть, что изменилось", icon: "arrow.right") {
                    visit = .changes(log.id)
                }.accessibilityIdentifier("program.compare")
            } else {
                Text("На старте не было ответов для сравнения. Можно запомнить этот момент и вернуться к нему позже.")
            }
            GhostButton(title: "Выбрать маршрут", icon: "signpost.right") { showRoutes = true }
                .accessibilityIdentifier("today.chooseRoute")
        }
    }

    /// v1 — самопроверка с зонами; v2 — «пять вопросов недели» без оценок.
    private func selfcheckDueState(week: Int, isV2: Bool) -> some View {
        // Заголовок содержит номер недели, поэтому собираем строку сами:
        // интерполяция внутрь LocalizedStringKey испортила бы сам ключ.
        let title = L10n("today.selfcheckDue").format(week)
        return PageCard {
            VStack(spacing: t.spacing.m) {
                Image(systemName: "checklist")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(t.inkWhisper)
                    .accessibilityHidden(true)
                Text(title)
                    .font(t.font.titleS)
                    .foregroundStyle(t.ink)
                    .multilineTextAlignment(.center)
                Text(isV2 ? "today.weekQuestionsDueBody" : "today.selfcheckDueBody")
                    .font(t.font.body)
                    .foregroundStyle(t.inkMuted)
                    .multilineTextAlignment(.center)
                AccentButton(title: isV2 ? "today.weekQuestionsStart" : "today.selfcheckStart") {
                    showSelfcheck = true
                }
                    .padding(.top, t.spacing.xs)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, t.spacing.s)
        }
    }

    private var doneTodayState: some View {
        EmptyStateCard(icon: "moon.stars",
                       title: "today.dayDone",
                       message: "today.comeBackTomorrow")
    }

    @ViewBuilder
    private func activeDay(_ day: DayResponse) -> some View {
        dayIntro(day)
            // отступ внутри якоря: восстановление скролла прижимает якорь к верху ленты
            .padding(.top, t.spacing.m)
            .scrollAnchor("title", space: Self.scrollSpace)
            .staggerIn(index: 0)

        if vm.session == .morning {
            morningContent
        } else {
            eveningPrompt
        }
    }

    /// Единое вступление: приветствие → «Неделя N · День M» → название дня (грань справа,
    /// заканчивается выше абзаца) → фокус дня обычным абзацем. Отдельной карточки фокуса нет.
    /// На accessibility-размерах грань скрыта, а текст не обрезается.
    /// iPhone SE / mini (ширина ≤ 375 pt): на 49 pt слова вроде «проявляется» не помещаются.
    private var isNarrowScreen: Bool { UIScreen.main.bounds.width <= 375 }

    private func dayIntro(_ day: DayResponse) -> some View {
        let title = day.dayTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let focus = vm.session == .morning ? vm.focusStep?.focus : nil
        let showsFacet = !(title ?? "").isEmpty && !dynamicTypeSize.isAccessibilitySize

        return VStack(alignment: .leading, spacing: 0) {
            Text(TimeOfDay.current().greetingKey)
                .font(t.font.body)
                .foregroundStyle(t.inkMuted)

            if let line = weekDayLine(day) {
                Text(line)
                    .font(t.font.labelUppercase)
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundStyle(t.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, t.spacing.l)
            }

            if let title, !title.isEmpty {
                Text(title)
                    .font(isNarrowScreen ? t.font.dayTitleCompact : t.font.dayTitle)
                    .foregroundStyle(t.ink)
                    .lineSpacing(-6)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .fixedSize(horizontal: false, vertical: true)
                    // справа резервируем место под грань, чтобы она не заходила на текст
                    .padding(.trailing, showsFacet ? (isNarrowScreen ? 84 : 100) : 0)
                    .frame(maxWidth: .infinity, minHeight: showsFacet ? 124 : 0, alignment: .topLeading)
                    .background(alignment: .topTrailing) {
                        if showsFacet {
                            if let code = vm.enrollment?.module {
                                ProgramArtwork(code: code, size: isNarrowScreen ? 74 : 90)
                            } else {
                                FacetArt().offset(x: t.spacing.section)
                            }
                        }
                    }
                    .padding(.top, t.spacing.m)
                    .accessibilityAddTraits(.isHeader)
            }

            if let focus, !focus.isEmpty {
                ContentText(raw: focus, accent: t.action, color: t.inkMuted,
                            font: t.font.lead, lineSpacing: leadLineSpacing)
                    .padding(.top, t.spacing.m)
            }
        }
    }

    /// Порядок утренней ленты считает `MorningFeed` (там же описано, что значат точки
    /// вставки блоков). Индекс каскадной анимации берётся из позиции в этом списке — так
    /// индексы не повторяются.
    private var morningItems: [MorningItem] {
        MorningFeed.items(steps: vm.steps, isV2: vm.isV2, day: vm.day?.day)
    }

    @ViewBuilder
    private var morningContent: some View {
        ForEach(Array(morningItems.enumerated()), id: \.element.id) { index, item in
            morningItemView(item)
                .staggerIn(index: index + 1)        // 0 — заголовок дня
        }
    }

    @ViewBuilder
    private func morningItemView(_ item: MorningItem) -> some View {
        switch item {
        case .block(let step):
            blockCard(step)

        case .intent(let step):
            ContentCard(label: L10n("today.intent").text,
                        title: nil,
                        text: step.question,
                        accent: t.dustyBlue,
                        icon: "sparkle")

        case .task(let task):
            taskCard(task)
                .scrollAnchor("task", space: Self.scrollSpace)

        case .audio(let audio):
            if let code = audio.code, let eid = vm.eid {
                AudioCard(eid: eid, code: code, title: audio.title)
                    .scrollAnchor("audio", space: Self.scrollSpace)
            } else if audio.available == false {
                ContentCard(label: L10n("today.audio").text, title: audio.title,
                            text: L10n("today.audio.pending").text, accent: t.dustyBlue, icon: "headphones")
                    .scrollAnchor("audio", space: Self.scrollSpace)
            }

        case .text(let text):
            if let code = text.code, let eid = vm.eid {
                TextCard(eid: eid, code: code, title: text.title,
                         dayTitle: vm.day?.dayTitle,
                         part: text.part, partsTotal: text.partsTotal,
                         continues: text.continues, previousPart: text.previousPart)
                    .scrollAnchor("text", space: Self.scrollSpace)
            }

        case .note:
            VStack(alignment: .leading, spacing: t.spacing.l) {
                noteRow
                eveningTeaser
            }
            .scrollAnchor("note", space: Self.scrollSpace)
        }
    }

    /// Задание: v2 — два шага, v1 — текст + подзадачи. Список и задание — служебный текст,
    /// не чтение: системный шрифт сканируется быстрее серифа (см. design-критику).
    @ViewBuilder
    private func taskCard(_ task: DayTask) -> some View {
        if !task.steps.isEmpty {
            TaskStepsCard(steps: task.steps)
        } else {
            ContentCard(label: L10n("today.task").text,
                        title: nil,
                        text: task.text,
                        subtasks: task.subtasks,
                        accent: t.sage,
                        icon: "checkmark.square",
                        textStyle: .system)
        }
    }

    /// Авторский блок v2 («Что будет на этой неделе», «После аудио — для себя»…).
    private func blockCard(_ step: DayStep) -> some View {
        ContentCard(label: step.title ?? L10n("today.block").text,
                    title: nil,
                    text: step.body,
                    accent: t.dustyBlue,
                    icon: "text.quote",
                    textStyle: .system)
    }

    /// Вечер: закрыть день — статус задания, квиз, рефлексия (v1 — три вопроса, v2 — два) —
    /// открываются в шите `DayFlowView`,
    /// здесь только входное состояние + напоминание о задании.
    private var eveningPrompt: some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            PageCard {
                HStack(spacing: t.spacing.m) {
                    Image(systemName: "sunset")
                        .font(.system(size: 20))
                        .foregroundStyle(t.terracotta)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("today.dayOpened")
                            .font(t.font.titleS)
                            .foregroundStyle(t.ink)
                        Text("today.dayOpenedBody")
                            .font(t.font.caption)
                            .foregroundStyle(t.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if let focus = vm.focusStep, let task = focus.task, !task.isEmpty {
                taskCard(task)
                    .scrollAnchor("task", space: Self.scrollSpace)
            }

            noteRow
                .scrollAnchor("note", space: Self.scrollSpace)
        }
    }

    /// Запись наблюдения — вторичное действие (светлая поверхность), «Спросить ИИ» —
    /// ещё тише (без контура). Главным остаётся закреплённая кнопка дня внизу.
    /// Оба открывают существующие листы; день они не продвигают.
    private var noteRow: some View {
        VStack(spacing: t.spacing.s) {
            GhostButton(title: "today.addObservation", icon: "pencil.line", style: .quiet) {
                showNote = true
            }
            GhostButton(title: "today.askAI", icon: "sparkles", style: .plain) {
                showAskAI = true
            }
        }
    }

    /// Универсальное пояснение про вечер: число вопросов зависит от программы (v1 — три,
    /// v2 — два), поэтому ничего не обещаем.
    private var eveningTeaser: some View {
        VStack(alignment: .leading, spacing: t.spacing.m) {
            Divider().foregroundStyle(t.border)
            HStack(alignment: .top, spacing: t.spacing.m) {
                Image(systemName: "moon.stars")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(t.inkMuted)
                    .accessibilityHidden(true)
                Text("today.eveningTeaser")
                    .font(t.font.caption)
                    .foregroundStyle(t.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Якоря скролла

private struct ScrollAnchorKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private extension View {
    /// Помечает позицию блока в именованном координатном пространстве скролла (для
    /// восстановления позиции при возврате на экран, см. `TodayView.restoreScroll`) и даёт
    /// ему стабильный `id` для `ScrollViewProxy.scrollTo`.
    func scrollAnchor(_ id: String, space: String) -> some View {
        self.id(id)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ScrollAnchorKey.self,
                                            value: [id: geo.frame(in: .named(space)).minY])
                }
            )
    }
}

// MARK: - Вводный экран недели

/// Отдельный шит (а не карточка в ленте дня) — показывается один раз, в день 1.
/// `meaning` сюда НЕ идёт — это методологическое поле для автора контента,
/// не пользовательский текст (см. bot/texts.py::week_intro).
struct WeekIntroSheet: View {
    let intro: WeekIntro
    let week: Int
    let onClose: () -> Void

    @Environment(\.theme) private var t

    var body: some View {
        NavigationStack {
            ZStack {
                t.paper.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: t.spacing.l) {
                        LabelTag(text: "\(L10n("today.weekIntro").text) \(week)", color: t.terracotta)

                        if let title = intro.title {
                            Text(title)
                                .font(t.font.displaySerif(24))
                                .foregroundStyle(t.ink)
                        }
                        if let screen = intro.introScreen {
                            ContentText(raw: screen)
                        }
                        if let goal = intro.goal {
                            labelled("today.weekGoal", goal)
                        }
                        if let result = intro.result {
                            labelled("today.weekResult", result)
                        }
                        if !intro.keyThemes.isEmpty {
                            VStack(alignment: .leading, spacing: t.spacing.xs) {
                                LabelTag(text: L10n("today.keyThemes").text, color: t.inkMuted)
                                ForEach(Array(intro.keyThemes.enumerated()), id: \.offset) { _, theme in
                                    HStack(alignment: .top, spacing: t.spacing.s) {
                                        Circle()
                                            .fill(t.terracotta.opacity(0.5))
                                            .frame(width: 4, height: 4)
                                            .padding(.top, 7)
                                            .accessibilityHidden(true)
                                        Text(ContentFormatter.plainPreview(theme))
                                            .font(t.font.caption)
                                            .foregroundStyle(t.inkMuted)
                                    }
                                }
                            }
                        }

                        AccentButton(title: "common.continue", action: onClose)
                            .padding(.top, t.spacing.s)
                    }
                    .padding(t.spacing.xl)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("common.close") { onClose() }
                }
            }
        }
    }

    private func labelled(_ key: L10n, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabelTag(text: key.text, color: t.sage)
            ContentText(raw: text)
        }
    }
}

#Preview {
    NavigationStack { TodayView() }
        .environmentObject(AuthViewModel())
        .environmentObject(LanguageStore.shared)
        .environment(\.theme, .warm)
}
