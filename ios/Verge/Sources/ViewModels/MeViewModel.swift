import Foundation
import Combine

@MainActor
final class MeViewModel: ObservableObject {
    @Published private(set) var activeEnrollment: EnrollmentSummary?
    @Published private(set) var schedule: ReminderSchedule?
    @Published private(set) var isSaving = false
    @Published private(set) var error: APIError?
    @Published private(set) var scheduleError: APIError?
    private let api: RidgeAPIProtocol

    init(api: RidgeAPIProtocol = RidgeAPI.shared) {
        self.api = api
    }

    func load() async {
        async let route: Void = loadRoute()
        async let times: Void = loadSchedule()
        _ = await (route, times)
    }

    private func loadRoute() async {
        do {
            let enrollments = try await api.enrollments()
            guard !Task.isCancelled else { return }
            activeEnrollment = enrollments.first { $0.status == .active || $0.status == .selfcheckDue }
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = Self.apiError(error)
        }
    }

    func loadSchedule() async {
        do {
            let next = try await api.reminderSchedule()
            guard !Task.isCancelled else { return }
            schedule = next
            scheduleError = nil
        } catch {
            guard !Task.isCancelled else { return }
            scheduleError = Self.apiError(error)
        }
    }

    /// Editing a single time should not rewrite the other two or change the account's time zone.
    func save(_ value: ReminderSchedule.Time, for slot: ReminderSchedule.Slot) async throws {
        guard let schedule, !isSaving else { throw APIError.invalidState("Расписание недоступно") }
        guard schedule[slot] != value else { return }
        isSaving = true
        defer { isSaving = false }
        try await api.updateSettings(slot: slot.rawValue, hour: value.hour, minute: value.minute,
                                     timezone: nil, language: nil)
        self.schedule?[slot] = value
        Haptics.success()
    }

    func saveLanguage(_ lang: AppLanguage) async {
        do {
            try await api.updateSettings(slot: nil, hour: nil, minute: nil, timezone: nil, language: lang.rawValue)
        } catch { self.error = Self.apiError(error) }
    }

    @discardableResult
    func abandonActiveRoute() async -> Bool {
        do {
            try await api.abandonActive()
            activeEnrollment = nil
            Haptics.success()
            return true
        } catch {
            self.error = Self.apiError(error)
            return false
        }
    }

    private static func apiError(_ error: Error) -> APIError {
        error as? APIError ?? .server(status: 0, message: error.localizedDescription)
    }
}
