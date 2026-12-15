import SwiftUI

struct MeView: View {
    @StateObject private var vm = MeViewModel()
    @EnvironmentObject private var auth: AuthViewModel
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var type
    @State private var sheet: Detail?
    @State private var confirmChangeRoute = false
    @State private var confirmSignOut = false
    @State private var signingOut = false
    @State private var showRoutes = false

    private enum Detail: String, Identifiable {
        case language, telegram, about
        var id: String { rawValue }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func reloadProfile() async {
        await vm.load()
        guard !Task.isCancelled, !signingOut, vm.scheduleError == nil,
              let zone = vm.schedule?.timezone else { return }
        await auth.syncLocalTime(reportedZone: zone)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: t.spacing.section) {
                header
                if let error = vm.error {
                    ErrorBanner(error: error) { Task { await reloadProfile() } }
                }
                if let active = vm.activeEnrollment { route(active) }
                VStack(alignment: .leading, spacing: 10) {
                    ReminderCards(vm: vm)
                    if auth.timeZonePending {
                        Text("Часовой пояс пока не обновился. Напоминания могут приходить по прежнему времени.")
                            .font(t.font.caption).foregroundStyle(t.inkMuted)
                        Button("Повторить") { Task { await reloadProfile() } }
                            .font(t.font.bodyEmphasized).foregroundStyle(t.action)
                            .frame(minHeight: 44)
                    }
                }
                settings
                signOut
            }
            .padding(.horizontal, t.spacing.xl)
            .padding(.top, t.spacing.m)
            .padding(.bottom, t.spacing.xxl)
            .frame(maxWidth: 590)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(t.ink)
        .background(t.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await reloadProfile() }
        .refreshable { await reloadProfile() }
        .onChange(of: auth.clockRevision) { _, _ in
            if !signingOut && !vm.isSaving { Task { await vm.loadSchedule() } }
        }
        .onChange(of: auth.providers) { _, _ in
            // Redeeming a Telegram code can merge profiles and change the active route.
            if !signingOut { Task { await vm.load() } }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .language: languageSheet
            case .telegram: LinkCodeSheet()
            case .about: aboutSheet
            }
        }
        .sheet(isPresented: $showRoutes, onDismiss: { Task { await vm.load() } }) {
            OnboardingView(choosingRoute: true) { showRoutes = false }
        }
        .alert(Text("me.changeRoute"), isPresented: $confirmChangeRoute) {
            Button("common.cancel", role: .cancel) {}
            Button("me.changeRoute", role: .destructive) {
                Task {
                    if await vm.abandonActiveRoute() { showRoutes = true }
                }
            }
        } message: {
            Text("me.changeRouteWarning")
        }
        .alert("Выйти из аккаунта?", isPresented: $confirmSignOut) {
            Button("common.cancel", role: .cancel) {}
            Button("me.signOut", role: .destructive) {
                signingOut = true
                Task {
                    await PushService.shared.unregister()
                    auth.signOut()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            VergePageTitle(title: "me.title").layoutPriority(1)
            Spacer(minLength: 0)
            if !type.isAccessibilitySize {
                ProfileWindow().frame(minWidth: 98, maxWidth: 150)
            }
        }
    }

    private func route(_ active: EnrollmentSummary) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            ProgramArtwork(code: active.module, size: 62)
            VStack(alignment: .leading, spacing: 3) {
                Text("me.currentRoute").font(t.font.labelS).foregroundStyle(t.action)
                Text(active.name).font(t.font.stepTitle).fixedSize(horizontal: false, vertical: true)
                Text(L10n("today.weekDay").format(active.week, active.day))
                    .font(t.font.caption).foregroundStyle(t.inkMuted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { confirmChangeRoute = true } label: {
                Text("Сменить").font(t.font.bodyEmphasized)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .foregroundStyle(t.action).accessibilityLabel(Text("me.changeRoute"))
            .accessibilityIdentifier("me.changeRoute")
        }
        .padding(14)
        .profileCard()
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Настройки").font(t.font.displaySerif(23)).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                item("me.language", value: language.current.nativeName, icon: "globe", tint: .pine, detail: .language)
                rule
                if !auth.providers.isEmpty {
                    row("me.linkedChannels", value: auth.providers.map(Self.providerTitle).joined(separator: ", "),
                        icon: "person.crop.circle", tint: t.action)
                        .accessibilityElement(children: .combine)
                    rule
                }
                if !auth.providers.contains("telegram") {
                    item("Подключить Telegram", icon: "paperplane", tint: .lake, detail: .telegram)
                    rule
                }
                item("me.about", value: version, icon: "info.circle", tint: .ochre, detail: .about)
            }.padding(.horizontal, 15).profileCard()
        }
    }

    private var rule: some View {
        Rectangle().fill(t.border.opacity(0.8)).frame(height: 0.6).padding(.leading, 47)
    }

    private func item(_ title: LocalizedStringKey, value: String? = nil, icon: String,
                      tint: Color, detail: Detail) -> some View {
        Button { sheet = detail } label: {
            row(title, value: value, icon: icon, tint: tint, navigates: true)
        }.buttonStyle(.plain).accessibilityIdentifier("me." + detail.rawValue)
    }

    private func row(_ title: LocalizedStringKey, value: String?, icon: String,
                     tint: Color, navigates: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18, weight: .regular))
                .foregroundStyle(tint)
                .frame(width: 35, height: 35)
                .background(tint.opacity(0.1), in: Circle()).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text(title).font(t.font.bodyEmphasized).fixedSize()
                    Spacer(minLength: 0)
                    if let value {
                        Text(value).font(t.font.body).foregroundStyle(t.inkMuted).fixedSize()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(t.font.bodyEmphasized)
                    if let value { Text(value).font(t.font.body).foregroundStyle(t.inkMuted) }
                }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            if navigates {
                Image(systemName: "chevron.right").font(.footnote.weight(.medium))
                    .foregroundStyle(t.inkMuted).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private var signOut: some View {
        Button { confirmSignOut = true } label: {
            HStack(spacing: 9) {
                if signingOut { ProgressView() }
                else { Image(systemName: "rectangle.portrait.and.arrow.right").accessibilityHidden(true) }
                Text("Выйти из аккаунта").font(t.font.bodyEmphasized)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .foregroundStyle(t.action)
        .disabled(signingOut)
        .accessibilityIdentifier("me.signOut")
    }

    private static func providerTitle(_ provider: String) -> String {
        switch provider.lowercased() {
        case "apple": "Apple"
        case "google": "Google"
        case "telegram": "Telegram"
        case "ios": "iOS"
        default: provider
        }
    }

    private var languageSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            guard lang.isAvailable else { return }
                            if lang != language.current {
                                language.set(lang)
                                Task { await vm.saveLanguage(lang) }
                            }
                            sheet = nil
                        } label: {
                            HStack {
                                Text(lang.nativeName).font(t.font.bodyReading)
                                Spacer()
                                if lang == language.current {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.pine)
                                } else if !lang.isAvailable {
                                    Text("common.soon").font(t.font.caption).foregroundStyle(t.inkMuted)
                                }
                            }.padding(.vertical, 18).contentShape(Rectangle())
                        }
                        .disabled(!lang.isAvailable)
                        .accessibilityAddTraits(lang == language.current ? .isSelected : [])
                        .accessibilityIdentifier("me.locale." + lang.rawValue)
                        if lang != AppLanguage.allCases.last { Divider() }
                    }
                }.padding(.horizontal, 18).profileCard().padding(20)
            }
            .foregroundStyle(t.ink)
            .background(t.paper.ignoresSafeArea())
            .navigationTitle(Text("me.language")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Закрыть") { sheet = nil } }
        }.presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private var aboutSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VergeMark(size: 66)
                    Text(verbatim: "Verge").font(t.font.brand)
                    Text("Версия \(version)").font(t.font.body).foregroundStyle(t.inkMuted)
                    Text("me.disclaimer").font(t.font.bodyReading).multilineTextAlignment(.center)
                }.padding(24).frame(maxWidth: .infinity)
            }
            .foregroundStyle(t.ink).background(t.paper.ignoresSafeArea())
            .navigationTitle(Text("me.about")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Закрыть") { sheet = nil }.accessibilityIdentifier("me.about.close") }
        }.presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

private extension Color {
    static let pine = Color(light: 0x346C5D, dark: 0x93C7B8)
    static let lake = Color(light: 0x386887, dark: 0x9ABFDA)
    static let ochre = Color(light: 0x96601F, dark: 0xE8B16C)
}

extension View {
    func profileCard() -> some View {
        modifier(ProfileCard())
    }
}

private struct ProfileCard: ViewModifier {
    @Environment(\.theme) private var t
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: t.corners.practice, style: .continuous)
        content.background(t.surface, in: shape).overlay(shape.strokeBorder(t.border, lineWidth: 0.8))
    }
}

#Preview {
    NavigationStack { MeView() }
        .environmentObject(AuthViewModel())
        .environmentObject(LanguageStore.shared)
        .environment(\.theme, .warm)
}
