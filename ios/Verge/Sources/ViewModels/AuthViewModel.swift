import AuthenticationServices
import Foundation
import SwiftUI

/// Состояние маршрутизации приложения.
///
/// Без associated values — иначе `.animation(_:value:)` на `RootView` не работает
/// (нужен `Equatable` без полезной нагрузки). Данные живут в самой VM.
enum AuthState: Equatable {
    case loading
    case needsWelcome
    case unauthenticated
    case needsOnboarding
    case ready
}

@MainActor
final class AuthViewModel: ObservableObject {
    @Published private(set) var state: AuthState = .loading
    @Published var errorMessage: String?
    /// Офлайн отделён от ошибки авторизации: сессию не рвём, показываем «нет связи».
    @Published var isOffline = false
    @Published private(set) var isBusy = false
    @Published private(set) var providers: [String] = []

    @AppStorage("ridge_seen_welcome") private var seenWelcome = false
    @AppStorage("ridge_completed_onboarding") private var completedOnboarding = false

    private let api: RidgeAPIProtocol
    private let language = LanguageStore.shared

    @Published private(set) var clockRevision = 0
    @Published private(set) var timeZonePending = false
    private let deviceTimeZone: () -> TimeZone
    private var profileZone: String?
    private var localDay: Date?
    private var localOffset: Int?
    private var clockSession = UUID()
    private var syncingZone = false

    init(api: RidgeAPIProtocol = RidgeAPI.shared,
         deviceTimeZone: @escaping () -> TimeZone = { .autoupdatingCurrent }) {
        self.api = api
        self.deviceTimeZone = deviceTimeZone
    }

    // В профиле хранится регион, а не текущее смещение UTC. Сервер сам учтёт
    // переход на летнее время. Выбранные часы и минуты при поездке не меняем.
    func syncLocalTime(reportedZone: String? = nil, now: Date = Date()) async {
        guard !syncingZone else { return }
        if let reportedZone { profileZone = reportedZone }
        let session = clockSession
        syncingZone = true
        defer { if session == clockSession { syncingZone = false } }

        // Два системных события могут прийти подряд, в том числе во время запроса.
        while session == clockSession {
            let zone = deviceTimeZone()
            let identifier = zone.identifier
            var calendar = Calendar.autoupdatingCurrent
            calendar.timeZone = zone
            let day = calendar.startOfDay(for: now)
            let offset = zone.secondsFromGMT(for: now)
            let needsUpdate = profileZone != identifier
            if needsUpdate {
                do {
                    try await api.updateSettings(slot: nil, hour: nil, minute: nil,
                                                 timezone: identifier, language: nil)
                    guard session == clockSession else { return }
                    profileZone = identifier
                } catch {
                    // Сервер мог сохранить изменение до потери соединения.
                    guard session == clockSession else { return }
                    profileZone = nil
                    timeZonePending = true
                    return
                }
            }
            timeZonePending = false
            if needsUpdate || localDay != day || localOffset != offset {
                localDay = day
                localOffset = offset
                clockRevision += 1
            }
            if deviceTimeZone().identifier == identifier { return }
        }
    }

    private func resetClock() {
        clockSession = UUID()
        profileZone = nil
        syncingZone = false
        timeZonePending = false
        localDay = nil
        localOffset = nil
    }

    // MARK: - Восстановление сессии

    /// Вызывается один раз при старте.
    ///
    /// В Rhythmos любая ошибка `GET /me` роняла в `.unauthenticated` — то есть метро
    /// выглядело как разлогин. Здесь 401 (и только он) разлогинивает; сетевая ошибка
    /// оставляет сессию и показывает баннер.
    func restoreSession() async {
        guard RidgeAPI.shared.isAuthenticated else {
            state = seenWelcome ? .unauthenticated : .needsWelcome
            return
        }
        do {
            let me = try await api.me()
            (api as? RidgeAPI)?.userId = me.userId
            providers = me.providers
            await syncLocalTime(reportedZone: me.timezone)
            isOffline = false
            state = await resolveOnboardingState()
        } catch let error as APIError {
            if error.requiresSignOut {
                signOutLocally()
                state = .unauthenticated
            } else {
                // связи нет — но пользователь остаётся вошедшим
                isOffline = true
                state = completedOnboarding ? .ready : .needsOnboarding
            }
        } catch {
            isOffline = true
            state = completedOnboarding ? .ready : .needsOnboarding
        }
        if state == .ready {
            await PushService.shared.ensureRegistered()
            await PushService.shared.registerIfPossible()
        }
    }

    /// Локальный флаг — не единственный источник истины: переустановка, новое устройство
    /// или привязка аккаунта, где программа уже начата (например, в боте), оставляют его
    /// сброшенным. Сверяемся с бэкендом, чтобы не гонять по опросу того, кто уже идёт по курсу.
    private func resolveOnboardingState() async -> AuthState {
        if completedOnboarding { return .ready }
        if let enrollments = try? await api.enrollments(),
           enrollments.contains(where: { $0.status == .active || $0.status == .selfcheckDue }) {
            completedOnboarding = true
            return .ready
        }
        return .needsOnboarding
    }

    func returnToWelcome() {
        guard state == .unauthenticated, !isBusy else { return }
        errorMessage = nil
        seenWelcome = false
        state = .needsWelcome
    }

    func completeWelcome() {
        seenWelcome = true
        state = .unauthenticated
    }

    func completeOnboarding() {
        completedOnboarding = true
        state = .ready
    }

    // MARK: - Apple Sign-In

    /// Apple обязателен в App Store, если есть другие способы входа.
    func handleAppleCompletion(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            // отмена пользователем — не ошибка, молчим
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = error.localizedDescription
        case .success(let auth):
            guard
                let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                let tokenData = credential.identityToken,
                let identityToken = String(data: tokenData, encoding: .utf8)
            else {
                errorMessage = L10n("error.unauthorized").text
                return
            }
            await signIn { [language] in
                try await self.api.signInWithApple(
                    identityToken: identityToken,
                    language: language.current.rawValue,
                    timezone: self.deviceTimeZone().identifier)
            }
        }
    }

    /// Google Sign-In. Токен добывает вызывающий экран через GoogleSignIn SDK —
    /// сюда приходит уже готовый `id_token`, чтобы VM не зависела от SDK.
    func signInWithGoogle(idToken: String) async {
        await signIn { [language] in
            try await self.api.signInWithGoogle(
                idToken: idToken,
                language: language.current.rawValue,
                timezone: self.deviceTimeZone().identifier)
        }
    }

    private func signIn(_ operation: @escaping () async throws -> AuthResponse) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            _ = try await operation()
            let me = try? await api.me()
            providers = me?.providers ?? []
            await syncLocalTime(reportedZone: me?.timezone)
            isOffline = false
            state = await resolveOnboardingState()
        } catch let error as APIError {
            errorMessage = error.errorDescription
            #if DEBUG
            // «Ничего не происходит» почти всегда означает недоступный бэкенд.
            // Печатаем адрес, чтобы это было видно в консоли Xcode сразу.
            print("[Ridge] вход не удался: \(error) | базовый адрес: \(RidgeAPI.shared.baseURL)")
            #endif
        } catch {
            errorMessage = error.localizedDescription
            #if DEBUG
            print("[Ridge] вход не удался: \(error) | базовый адрес: \(RidgeAPI.shared.baseURL)")
            #endif
        }
    }

    // MARK: - Связка каналов

    /// Код из Telegram-бота: аккаунты сливаются в один, прогресс не теряется.
    func redeemLinkCode(_ code: String) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let linked = try await api.redeemLinkCode(code)
            (api as? RidgeAPI)?.userId = linked.userId
            let me = try? await api.me()
            resetClock()
            await syncLocalTime(reportedZone: me?.timezone)
            providers = me?.providers ?? []
            return true
        } catch let error as APIError {
            errorMessage = error.errorDescription
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Выход

    func signOut() {
        signOutLocally()
        state = .unauthenticated
    }

    private func signOutLocally() {
        resetClock()
        RidgeAPI.shared.clearSession()
        providers = []
        completedOnboarding = false
    }

    /// Реакция на 401 из любого экрана: сессия недействительна — на вход.
    func handleUnauthorized() {
        signOut()
    }
}
