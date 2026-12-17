import SwiftUI

/// Карта, адаптивный подбор или самостоятельный выбор из каталога.
struct OnboardingView: View {
    var entry: EntryChoice = .signIn
    var choosingRoute = false
    @Environment(\.dismiss) private var dismiss
    let onFinish: () -> Void

    @StateObject private var vm = OnboardingViewModel()
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t

    @State private var opened = false
    @State private var selectedProgram: ModuleSummary?
    @State private var mirror = false
    @State private var showsLifeMap = false
    @State private var showModulePicker = false

    var body: some View {
        ZStack {
            t.paper.ignoresSafeArea()

            VStack(spacing: 0) {
                if choosingRoute {
                    HStack {
                        Text("Выбрать маршрут").font(t.font.stepTitle)
                        Spacer()
                        Button("Закрыть") { dismiss() }.frame(minHeight: 44)
                            .accessibilityIdentifier("route.dismiss")
                    }.padding(.horizontal, t.spacing.xl).padding(.top, 12)
                } else if vm.step != .intake { header }

                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: t.spacing.xl) {
                            if let error = vm.error {
                                ErrorBanner(error: error) { vm.loadCatalog() }
                            }

                            if choosingRoute && vm.step != .intake {
                                routeOptions
                            } else {
                                switch vm.step {
                                case .language:  languageStep
                                case .intro:     introStep
                                case .intake:
                                    QuickMatchView(modules: vm.modules, back: { vm.step = .intro },
                                                   catalog: { showModulePicker = true },
                                                   select: { selectedProgram = $0 },
                                                   scrollToStart: { reader.scrollTo("match.start", anchor: .top) })
                                case .reminders: remindersStep
                                }
                            }
                        }
                        .padding(t.spacing.xl)
                    }
                }

                if !choosingRoute && vm.step != .intake { bottomBar }
            }
        }
        .task {
            guard !opened else { return }
            opened = true
            vm.loadCatalog()
            // Russian is currently the only enabled language. A direct choice skips
            // the redundant language step and never sends answers or enrolls anyone.
            if choosingRoute { vm.step = .intro }
            else if entry != .signIn {
                vm.step = entry == .questions ? .intake : .intro
                if entry == .map { showsLifeMap = true }
            }
        }
        .onChange(of: vm.modules.map(\.code)) { _, _ in
            #if DEBUG && targetEnvironment(simulator)
            if choosingRoute && QABootstrap.openPrograms && !vm.modules.isEmpty {
                QABootstrap.openPrograms = false
                showModulePicker = true
            }
            #endif
            if case .program(let code) = entry, vm.step == .intro,
               let module = vm.modules.first(where: { $0.code == code }) {
                selectedProgram = module
            }
        }
        .onChange(of: vm.step) { _, step in
            if choosingRoute && step == .reminders { onFinish() }
        }
        .sheet(item: $selectedProgram) { program in
            NavigationStack {
                ModuleDetailView(module: program) {
                    selectedProgram = nil
                    Task { _ = await vm.enroll(in: program.code) }
                }
                .toolbar { Button("Закрыть") { selectedProgram = nil } }
            }
        }
        .fullScreenCover(isPresented: $mirror) { MirrorPlayView() }
        .sheet(isPresented: $showsLifeMap) {
            LifeMapView(onFinish: choosingRoute ? nil : onFinish) {
                showsLifeMap = false
                vm.step = .reminders
            }
        }
        .sheet(isPresented: $showModulePicker) {
            ModulePickerSheet(modules: vm.modules) { code in
                Task {
                    showModulePicker = false
                    _ = await vm.enroll(in: code)
                }
            }
        }
        .alert(Text("me.changeRoute"), isPresented: Binding(
            get: { vm.conflictModuleCode != nil },
            set: { if !$0 { vm.cancelSwitchProgram() } }
        )) {
            Button("common.cancel", role: .cancel) { vm.cancelSwitchProgram() }
            Button("me.changeRoute", role: .destructive) { Task { await vm.confirmSwitchProgram() } }
        } message: {
            Text("me.changeRouteWarning")
        }
    }

    // MARK: - Шапка

    private var header: some View {
        VStack(spacing: t.spacing.m) {
            ProgressDashes(total: OnboardingViewModel.Step.allCases.count,
                           current: vm.step.rawValue + 1)
                .padding(.horizontal, t.spacing.xl)

        }
        .padding(.top, t.spacing.safeTop)
        .padding(.bottom, t.spacing.m)
    }

    // MARK: - Шаг 0: язык

    private var languageStep: some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            // Заголовок двуязычный — он должен читаться ДО того, как язык выбран
            Text("onboarding.language.title")
                .font(t.font.displaySerif(24))
                .foregroundStyle(t.ink)
            Text("onboarding.language.subtitle")
                .font(t.font.body)
                .foregroundStyle(t.inkMuted)

            VStack(spacing: t.spacing.s) {
                ForEach(AppLanguage.allCases) { lang in
                    ChoiceCard(
                        text: "\(lang.flag)  \(lang.nativeName)",
                        subtitle: lang.isAvailable ? nil : L10n("common.soon").text,
                        isSelected: language.current == lang,
                        isDisabled: !lang.isAvailable
                    ) {
                        language.set(lang)
                        vm.loadCatalog()          // тексты приходят на выбранном языке
                    }
                }
            }
        }
    }

    // MARK: - Шаг 1: вступление

    private var routeOptions: some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            Text("Как тебе удобнее?").font(t.font.displaySerif(29))
            LifeMapEntry(onboarding: true) { showsLifeMap = true }
                .id(showsLifeMap)
            Button { vm.step = .intake } label: {
                HStack(spacing: t.spacing.m) {
                    Image(systemName: "text.bubble").font(.title3)
                        .foregroundStyle(t.dustyBlue).frame(width: 42, height: 42)
                        .background(t.dustyBlue.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: t.spacing.xs) {
                        Text("Пройти короткий опрос").font(t.font.stepTitle)
                        Text("7–10 вопросов · 3–5 минут").font(t.font.caption).foregroundStyle(t.inkMuted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(t.inkMuted)
                }
                .foregroundStyle(t.ink).multilineTextAlignment(.leading)
                .padding(t.spacing.l)
                .background(t.surface, in: .rect(cornerRadius: t.corners.practice))
                .overlay(RoundedRectangle(cornerRadius: t.corners.practice).strokeBorder(t.border))
            }.buttonStyle(.plain).accessibilityIdentifier("route.quick")
            Divider()
            Button { showModulePicker = true } label: {
                Label("Все программы", systemImage: "books.vertical")
                    .font(t.font.bodyEmphasized).frame(minHeight: 44)
            }.disabled(vm.modules.isEmpty).accessibilityIdentifier("route.catalog")
            if vm.isLoading { ProgressView() }
        }
    }

    private var introStep: some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            Text("С чего начнём?").font(t.font.displaySerif(30))
            PageCard {
                Label("Подобрать программу", systemImage: "signpost.right")
                    .font(t.font.stepTitle).foregroundStyle(t.action)
                Text("Пять вопросов о твоей жизни и несколько уточнений по ответам. Обычно это занимает 3–5 минут.")
                Text("Подбор поможет выбрать тему. Он не заменяет консультацию специалиста.")
                    .font(t.font.caption).foregroundStyle(t.inkMuted)
            }
            LifeMapEntry(onboarding: true) { showsLifeMap = true }
            GhostButton(title: "Все программы", icon: "books.vertical") { showModulePicker = true }
            MirrorEntry { mirror = true }
            Button("В приложение без программы", action: onFinish).frame(minHeight: 44)
        }
    }

    private var remindersStep: some View {
        VStack(alignment: .leading, spacing: t.spacing.l) {
            Button("Пропустить напоминания", action: onFinish).frame(minHeight: 44)
                .accessibilityIdentifier("program.noReminders")
            Text("onboarding.reminders.title")
                .font(t.font.displaySerif(24))
                .foregroundStyle(t.ink)
            Text("onboarding.reminders.subtitle")
                .font(t.font.body)
                .foregroundStyle(t.inkMuted)

            PageCard {
                TimeRow(title: "onboarding.reminders.morning", time: $vm.reminderMorning)
                Divider().foregroundStyle(t.border)
                TimeRow(title: "onboarding.reminders.afternoon", time: $vm.reminderAfternoon)
                Divider().foregroundStyle(t.border)
                TimeRow(title: "onboarding.reminders.evening", time: $vm.reminderEvening)
            }
        }
    }

    // MARK: - Нижняя панель

    private var bottomBar: some View {
        HStack(spacing: t.spacing.m) {
            if canGoBack {
                GhostButton(title: "common.back", icon: "chevron.left") { goBack() }
                    .frame(maxWidth: 140)
            }
            AccentButton(title: primaryTitle,
                         isLoading: vm.isLoading && vm.step != .language) { advance() }
        }
        .padding(.horizontal, t.spacing.xl)
        .padding(.vertical, t.spacing.l)
        .background(t.paper)
        .overlay(alignment: .top) {
            Divider().foregroundStyle(t.border)
        }
    }

    private var canGoBack: Bool {
        switch vm.step {
        case .language:  return false
        case .intake:    return true
        case .reminders: return false        // маршрут уже начат, назад некуда
        default:         return true
        }
    }

    private var primaryTitle: LocalizedStringKey {
        switch vm.step {
        case .intro: "Подобрать программу"
        case .reminders: "Сохранить"
        default: "common.next"
        }
    }

    private func goBack() {
        vm.step = .language
    }

    private func advance() {
        switch vm.step {
        case .language: vm.step = .intro
        case .intro: vm.step = .intake
        case .intake: break
        case .reminders:
            Task {
                await vm.saveReminders()
                onFinish()
            }
        }
    }
}

// MARK: - Строка выбора времени

struct TimeRow: View {
    let title: LocalizedStringKey
    @Binding var time: DateComponents

    @Environment(\.theme) private var t

    private var date: Binding<Date> {
        Binding(
            get: { Calendar.current.date(from: time) ?? Date() },
            set: { time = Calendar.current.dateComponents([.hour, .minute], from: $0) }
        )
    }

    var body: some View {
        HStack {
            Text(title)
                .font(t.font.body)
                .foregroundStyle(t.ink)
            Spacer()
            DatePicker("", selection: date, displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Выбор маршрута вручную

struct ModulePickerSheet: View {
    let modules: [ModuleSummary]
    var browsing = false
    let onSelect: (String) -> Void

    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                t.paper.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: t.spacing.m) {
                        ForEach(Array(modules.enumerated()), id: \.element.id) { index, module in
                            NavigationLink {
                                ModuleDetailView(module: module, browsing: browsing) { onSelect(module.code) }
                            } label: {
                                ProgramCatalogRow(module: module)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("program." + module.code)
                            .staggerIn(index: index)
                        }
                    }
                    .padding(t.spacing.xl)
                }
            }
            .navigationTitle("Все программы")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                }
            }
        }
    }
}

struct ProgramCatalogRow: View {
    let module: ModuleSummary
    @Environment(\.theme) private var t

    // Codes only decorate the server response. Future catalogue entries stay visible.
    private var label: (icon: String, color: Color, summary: String) {
        let blue = Color(light: 0x386985, dark: 0xA0BDD7)
        let green = Color(light: 0x2B6458, dark: 0x96C9B3)
        switch module.code {
        case "ANX": return ("wind", blue, "Когда трудно отвлечься от тревожных мыслей.")
        case "BURN": return ("battery.25", t.action, "Когда силы заканчиваются быстрее, чем дела.")
        case "BOUND": return ("lock.shield", t.action, "Когда соглашаешься, хотя хочется сказать «нет».")
        case "REAL": return ("compass.drawing", green, "Когда привычные дела перестали радовать.")
        case "PARA": return ("bubble.left.and.bubble.right", blue, "Когда в паре повторяется один и тот же спор.")
        case "RIGHT": return ("theatermasks", green, "Когда прежняя роль стала тесной и хочется понять, кто ты теперь.")
        case "SELF": return ("person.crop.circle", blue, "Когда одна ошибка заставляет сомневаться в себе.")
        case "PROCR": return ("timer", t.action, "Когда важное дело раз за разом остаётся на завтра.")
        case "VOPREKI": return ("arrow.triangle.2.circlepath", green, "Когда решаешь поступить иначе, а реагируешь по привычке.")
        case "LIFE": return ("signpost.right", blue, "Когда трудно отличить свои желания от ожиданий других.")
        default: return ("book", t.inkMuted, module.subtitle ?? module.passport?.intro ?? "")
        }
    }

    var body: some View {
        let (icon, color, summary) = label
        return HStack(spacing: 14) {
            ProgramArtwork(code: module.code, size: 68, fallback: icon)
            VStack(alignment: .leading, spacing: 6) {
                Text(module.name).font(t.font.titleS).foregroundStyle(t.ink)
                if !summary.isEmpty {
                    Text(summary).font(t.font.body).foregroundStyle(t.inkMuted).lineLimit(4)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(color)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 20)
        .background(t.surface, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(t.border))
        .contentShape(Rectangle())
    }
}

/// Паспорт программы (§4): для кого, что будет, зачем, результат, границы метода.
struct ModuleDetailView: View {
    let module: ModuleSummary
    var browsing = false
    let onStart: () -> Void

    @Environment(\.theme) private var t

    var body: some View {
        ZStack {
            t.paper.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: t.spacing.xl) {
                    ProgramArtwork(code: module.code, size: 184)
                        .frame(maxWidth: .infinity)
                    Text(module.name)
                        .font(t.font.displaySerif(28))
                        .foregroundStyle(t.ink)
                        .accessibilityIdentifier("program.title." + module.code)

                    if let intro = module.passport?.intro {
                        Text(intro)
                            .font(t.font.body)
                            .foregroundStyle(t.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let forWhom = module.passport?.forWhom, !forWhom.isEmpty {
                        bulletSection(title: "modules.forWhom", items: forWhom)
                    }
                    if let gets = module.passport?.whatUserGets, !gets.isEmpty {
                        bulletSection(title: "modules.whatYouGet", items: gets)
                    }
                    if let important = module.passport?.important {
                        VStack(alignment: .leading, spacing: t.spacing.s) {
                            LabelTag(text: L10n("modules.important").text, color: t.inkMuted)
                            Text(important)
                                .font(t.font.caption)
                                .foregroundStyle(t.inkDim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    AccentButton(title: browsing ? "Войти и продолжить" : "modules.start", action: onStart)
                }
                .padding(t.spacing.xl)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bulletSection(title: L10n, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: t.spacing.s) {
            LabelTag(text: title.text, color: t.terracotta)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: t.spacing.s) {
                    Circle()
                        .fill(t.terracotta.opacity(0.4))
                        .frame(width: 4, height: 4)
                        .padding(.top, 7)
                        .accessibilityHidden(true)
                    Text(item)
                        .font(t.font.body)
                        .foregroundStyle(t.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

#Preview {
    OnboardingView {}
        .environmentObject(LanguageStore.shared)
        .environment(\.theme, .warm)
}
