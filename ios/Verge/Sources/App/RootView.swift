import SwiftUI

/// Корневая маршрутизация: приветствие → вход → онбординг → приложение.
struct RootView: View {
    @EnvironmentObject private var auth: AuthViewModel
    @Environment(\.theme) private var t

    @Environment(\.scenePhase) private var phase
    @State private var choice: EntryChoice = .signIn

    var body: some View {
        Group {
            switch auth.state {
            case .loading:
                LoadingScreen()
            case .needsWelcome:
                WelcomeView { choice = $0; auth.completeWelcome() }
            case .unauthenticated:
                AuthView()
                    .safeAreaInset(edge: .top, alignment: .leading) {
                        Button {
                            choice = .signIn
                            auth.returnToWelcome()
                        } label: {
                            Label("Назад", systemImage: "chevron.left")
                                .font(t.font.bodyEmphasized).frame(minHeight: 44)
                        }
                        .padding(.horizontal, 22).foregroundStyle(t.action)
                        .disabled(auth.isBusy)
                        .accessibilityIdentifier("welcome.back")
                    }
            case .needsOnboarding:
                OnboardingView(entry: choice) { auth.completeOnboarding() }
            case .ready:
                MainTabView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: auth.state)
        .onChange(of: auth.state) { _, state in
            if state == .ready || state == .needsWelcome { choice = .signIn }
        }
        .task { await auth.restoreSession() }
        .onChange(of: phase) { _, value in
            if value == .active { refreshClock() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            refreshClock()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshClock()
        }
    }

    private func refreshClock() {
        guard auth.state == .ready || auth.state == .needsOnboarding else { return }
        Task { await auth.syncLocalTime() }
    }
}

struct LoadingScreen: View {
    @Environment(\.theme) private var t

    var body: some View {
        ZStack {
            t.paper.ignoresSafeArea()
            VStack(spacing: t.spacing.l) {
                ProgressView().tint(t.terracotta)
                Text("common.loading")
                    .font(t.font.caption)
                    .foregroundStyle(t.inkDim)
            }
        }
    }
}

#Preview("Загрузка") {
    LoadingScreen()
}
