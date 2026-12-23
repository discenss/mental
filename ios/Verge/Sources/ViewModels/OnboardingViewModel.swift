import Foundation
import SwiftUI

@MainActor
final class OnboardingViewModel: ObservableObject {
    enum Step: Int, CaseIterable {
        case language
        case intro
        case intake
        case reminders
    }

    @Published var step: Step = .language
    @Published private(set) var modules: [ModuleSummary] = []

    @Published var reminderMorning = DateComponents(hour: 10, minute: 0)
    @Published var reminderAfternoon = DateComponents(hour: 14, minute: 0)
    @Published var reminderEvening = DateComponents(hour: 20, minute: 0)

    @Published private(set) var isLoading = false
    @Published var error: APIError?
    /// Код модуля, на который пытались записаться, когда уже идёт другая программа (409)
    /// — экран должен спросить подтверждение смены, а не застревать в повторе той же ошибки.
    @Published private(set) var conflictModuleCode: String?

    private let api: RidgeAPIProtocol
    private let language: LanguageStore
    private var loadTask: Task<Void, Never>?

    init(api: RidgeAPIProtocol = RidgeAPI.shared, language: LanguageStore = .shared) {
        self.api = api
        self.language = language
    }

    deinit { loadTask?.cancel() }

    // MARK: - Загрузка

    func loadCatalog() {
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
    }

    private func performLoad() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            modules = try await api.modules(lang: language.current.rawValue)
        } catch is CancellationError {
            return
        } catch let e as APIError {
            error = e
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
        }
    }

    func enroll(in moduleCode: String) async -> Bool {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            _ = try await api.enroll(moduleCode: moduleCode)
            step = .reminders
            return true
        } catch let e as APIError {
            if case .invalidState = e {
                // уже идёт другая программа (HTTP 409) — спросить подтверждение смены
                // вместо показа тупиковой ошибки (паритет с ботом: route_switch)
                conflictModuleCode = moduleCode
            } else {
                error = e
            }
            return false
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
            return false
        }
    }

    /// Подтверждена смена программы: сбросить текущую и повторить запись на выбранную.
    func confirmSwitchProgram() async {
        guard let code = conflictModuleCode else { return }
        conflictModuleCode = nil
        isLoading = true
        defer { isLoading = false }
        do {
            try await api.abandonActive()
        } catch let e as APIError {
            error = e
            return
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
            return
        }
        _ = await enroll(in: code)
    }

    func cancelSwitchProgram() {
        conflictModuleCode = nil
    }

    /// Слоты сохраняются по одному за вызов — так устроен эндпоинт.
    func saveReminders() async {
        isLoading = true
        defer { isLoading = false }
        let slots: [(String, DateComponents)] = [
            ("morning", reminderMorning),
            ("afternoon", reminderAfternoon),
            ("evening", reminderEvening),
        ]
        for (slot, time) in slots {
            try? await api.updateSettings(slot: slot, hour: time.hour, minute: time.minute,
                                          timezone: TimeZone.autoupdatingCurrent.identifier,
                                          language: language.current.rawValue)
        }
        // разрешение на пуши спрашиваем ПОСЛЕ того, как человек выбрал время:
        // так системный диалог появляется осмысленно, а не в вакууме
        await PushService.shared.requestAuthorization()
        await PushService.shared.registerIfPossible()
    }
}
