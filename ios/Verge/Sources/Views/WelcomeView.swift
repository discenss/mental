import SwiftUI

/// A one-time intent. An existing route takes priority when the session is restored.
enum EntryChoice: Equatable {
    case signIn, map, questions, program(String)
}

struct WelcomeView: View {
    let onStart: (EntryChoice) -> Void
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var type
    @State private var catalog = false
    @State private var mirror = false
    @ObservedObject private var mirrorDay = MirrorDay.shared

    private let jade = Color(light: 0x2B6458, dark: 0x96C9B3)
    private let blue = Color(light: 0x3B6180, dark: 0xA0BDD7)

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        VergeMark()
                        Text(verbatim: "Verge").font(t.font.brand)
                        Spacer()
                        Button("Войти") { onStart(.signIn) }
                            .font(t.font.stepTitle).foregroundStyle(t.action)
                            .frame(minHeight: 44).accessibilityIdentifier("welcome.signIn")
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 7)
                    WelcomeLandscape()
                        .frame(height: min(234, max(120, proxy.size.height * 0.27)))
                        .padding(.top, 6)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("welcome.title")
                            .font(t.font.displaySerif(32))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 5)
                        choice("Составить карту жизни", detail: "Что тебя радует, а что беспокоит?",
                               symbol: "map", color: jade, id: "map", note: "20 вопросов  ·  около 20 минут") {
                            onStart(.map)
                        }
                        choice("Подобрать программу", detail: "7–10 вопросов · 3–5 минут",
                               symbol: "checklist", color: t.action, id: "questions") { onStart(.questions) }
                        choice("Все программы", detail: "Можно посмотреть без входа",
                               symbol: "books.vertical", color: blue, id: "catalog") { catalog = true }
                        choice("Зеркало", detail: mirrorDay.caption(guest: true),
                               symbol: "die.face.5", color: jade, id: "mirror") { mirror = true }
                            .disabled(mirrorDay.ticket(for: "guest") == nil)
                    }
                    .padding(.horizontal, 21)
                    .padding(.top, 18)
                    Spacer(minLength: 24)
                    Text("welcome.disclaimer")
                        .font(t.font.caption)
                        .foregroundStyle(t.inkMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 35)
                        .padding(.bottom, 15)
                }
                .frame(minHeight: proxy.size.height)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(t.paper.ignoresSafeArea())
        .foregroundStyle(t.ink)
        .fullScreenCover(isPresented: $mirror) { MirrorPlayView(guest: true) }
        .sheet(isPresented: $catalog) {
            PublicPrograms { code in
                catalog = false
                onStart(.program(code))
            }
        }
    }

    private func choice(_ title: String, detail: String, symbol: String, color: Color,
                        id: String, note: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if id == "mirror" && !type.isAccessibilitySize {
                    ProgramArtwork(code: "mirror", size: 50, fallback: symbol)
                } else if !type.isAccessibilitySize {
                    Image(systemName: symbol)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(color)
                        .frame(width: 46, height: 46)
                        .background(color.opacity(0.115), in: Circle())
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.custom("Manrope-SemiBold", size: 17, relativeTo: .headline))
                        .foregroundStyle(t.ink)
                    Text(detail).font(t.font.caption).foregroundStyle(t.inkMuted)
                    if let note {
                        Text(note).font(t.font.labelUppercase).foregroundStyle(color).padding(.top, 2)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .background(t.surface, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(t.border, lineWidth: 0.8))
            .contentShape(.rect(cornerRadius: 20))
        }
        .multilineTextAlignment(.leading)
        .buttonStyle(.plain)
        .accessibilityIdentifier("welcome." + id)
    }
}

private struct PublicPrograms: View {
    let select: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var t
    @State private var modules: [ModuleSummary] = []
    @State private var loading = true

    var body: some View {
        Group {
            if !modules.isEmpty {
                ModulePickerSheet(modules: modules, browsing: true, onSelect: select)
            } else {
                NavigationStack {
                    VStack(spacing: 18) {
                        if loading { ProgressView("Загружаю программы…") }
                        else {
                            Text("Пока не удалось открыть каталог.").font(t.font.body)
                            Button("Попробовать снова") { Task { await load() } }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(t.paper)
                    .toolbar { Button("Закрыть") { dismiss() } }
                }
            }
        }.task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        modules = (try? await RidgeAPI.shared.modules(lang: LanguageStore.shared.current.rawValue)) ?? []
    }
}
