import Foundation
import SwiftUI

@MainActor
final class TodayViewModel: ObservableObject {
    @Published private(set) var day: DayResponse?
    @Published private(set) var enrollment: EnrollmentSummary?

    @Published private(set) var isLoading = false
    /// Отдельный флаг: закрытие дня не должно гасить весь экран в спиннер.
    @Published private(set) var isSubmitting = false
    @Published var error: APIError?

    // ответы вечерней сессии
    @Published var taskStatus: TaskStatus?
    @Published var taskAnswer = ""
    @Published var quizAnswer: String?
    @Published var reflections: [String] = []

    @Published var showWeekIntro = false

    @Published private(set) var program: MapProgramLog?
    @Published private(set) var canOfferStart = false
    @Published private(set) var mapProblem: String?
    private let mapFile: LifeMapFile?
    private let api: RidgeAPIProtocol
    /// Хранится, чтобы отменять на исчезновении экрана — в Rhythmos отмены не было вовсе.
    private var loadTask: Task<Void, Never>?

    init(api: RidgeAPIProtocol = RidgeAPI.shared, mapFile: LifeMapFile? = nil) {
        self.api = api
        self.mapFile = mapFile ?? (api is RidgeAPI ? LifeMapFile.current : nil)
    }

    deinit { loadTask?.cancel() }

    var hasRoute: Bool { enrollment != nil }
    var eid: Int? { enrollment?.enrollmentId }

    /// Шаги текущей сессии, собранные бэкендом (единый источник истины с ботом).
    var steps: [DayStep] { day?.steps ?? [] }

    var session: DaySession { day?.session ?? .morning }

    /// Сегодняшний день уже закрывали — открывать новый нельзя.
    var isDoneToday: Bool { day?.doneToday == true && session == .morning }

    var reflectionPrompts: [String] {
        steps.filter { $0.kind == .freeText }.compactMap(\.prompt)
    }

    var quizStep: DayStep? { steps.first { $0.kind == .quiz } }
    var focusStep: DayStep? { steps.first { $0.kind == .focustask } }
    var audioStep: DayStep? { steps.first { $0.kind == .audio } }
    var textStep: DayStep? { steps.first { $0.kind == .text } }
    /// Вопросы настройки (v1, неделя 6) — `info` без роли блока.
    var intentSteps: [DayStep] { steps.filter { $0.kind == .info && !$0.isBlock } }
    /// Авторские блоки v2 в порядке шагов («Что будет на этой неделе», «После аудио»…).
    var blockSteps: [DayStep] { steps.filter(\.isBlock) }

    /// Программа схемы v2 (стандарт VERGE 2.0).
    var isV2: Bool { (day?.schema ?? 1) >= 2 }

    // MARK: - Загрузка

    func load() {
        loadTask?.cancel()
        loadTask = Task { [weak self] in await self?.performLoad() }
    }

    func cancelLoading() {
        loadTask?.cancel()
    }

    private func performLoad() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let enrollments = try await api.enrollments()
            // Одновременно идёт только одна программа (так же подаёт бот, и бэкенд
            // теперь отдаёт 409 на попытку начать вторую). Берём активную.
            enrollment = enrollments.first {
                $0.status == .active || $0.status == .selfcheckDue
            } ?? enrollments.first { $0.status == .completed }

            guard let eid = enrollment?.enrollmentId else {
                day = nil
                return
            }
            let response = try await api.daySteps(eid: eid)
            try Task.checkCancellation()
            apply(response)
        } catch is CancellationError {
            return
        } catch let e as APIError {
            error = e
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
        }
    }

    func refreshProgram() {
        program = nil
        canOfferStart = false
        guard let mapFile, let enrollment, let day else { return }
        do {
            let book = try mapFile.update { book in
                if day.isCompleted {
                    book.finishStart(enrollment.id)
                    book.programs?[enrollment.id]?.completed = true
                } else if day.testKind == .entry || (day.isActive && day.session == .morning && day.doneToday != true) {
                    book.captureStart(enrollment)
                }
                if day.isActive && (day.schema >= 2 || day.session == .evening || day.week != 1 ||
                                    day.day != 1 || day.doneToday == true) {
                    book.finishStart(enrollment.id)
                }
            }
            if book.programs?[enrollment.id]?.code == enrollment.module {
                program = book.programs?[enrollment.id]
            }
            canOfferStart = program?.startOffered == false && !book.hasStartingPoint &&
                (day.testKind == .entry || (day.schema == 1 && day.week == 1 && day.day == 1 &&
                   day.isActive && day.session == .morning && day.doneToday != true))
        } catch {
            mapProblem = "Не удалось открыть карту. Программу можно продолжить без неё."
        }
    }

    private func apply(_ response: DayResponse) {
        day = response
        refreshProgram()
        // Вводный экран недели — один раз за неделю, а не при каждой загрузке дня 1
        // (бот отправляет это сообщением в чат, повтор там не мешает; шит — мешает).
        if response.day == 1, response.weekIntro?.introScreen?.isEmpty == false,
           let eid = enrollment?.enrollmentId, let week = response.week,
           !hasSeenWeekIntro(eid: eid, week: week) {
            showWeekIntro = true
            markWeekIntroSeen(eid: eid, week: week)
        }
        // подготовить пустые ответы под число вопросов рефлексии
        let promptCount = response.steps.filter { $0.kind == .freeText }.count
        if reflections.count != promptCount {
            reflections = Array(repeating: "", count: promptCount)
        }
    }

    private func hasSeenWeekIntro(eid: Int, week: Int) -> Bool {
        UserDefaults.standard.bool(forKey: weekIntroSeenKey(eid: eid, week: week))
    }

    private func markWeekIntroSeen(eid: Int, week: Int) {
        UserDefaults.standard.set(true, forKey: weekIntroSeenKey(eid: eid, week: week))
    }

    private func weekIntroSeenKey(eid: Int, week: Int) -> String {
        "ridge_week_intro_seen_\(eid)_\(week)"
    }

    func refresh() async {
        await performLoad()
    }

    // MARK: - Действия дня

    func openDay() async {
        guard let eid, !isSubmitting else { return }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            _ = try await api.openDay(eid: eid)
            Haptics.success()
            await performLoad()
        } catch let e as APIError {
            error = e
            Haptics.error()
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
        }
    }

    /// Закрытие дня продвигает маршрут и **не идемпотентно** на бэкенде: два вызова
    /// раньше означали два дня. Бэкенд теперь возвращает `already_closed`, но защита
    /// от повторного нажатия нужна и здесь — не полагаемся на одну сторону.
    func closeDay(includeInMap: Bool = false) async -> Bool {
        guard let eid, !isSubmitting else { return false }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            let practice = includeInMap ? practiceForMap() : nil
            let result = try await api.closeDay(
                eid: eid,
                taskStatus: taskStatus,
                taskAnswer: taskAnswer.isEmpty ? nil : taskAnswer,
                quizAnswer: quizAnswer,
                // Все ответы по позициям, включая пустые: бэкенд сопоставляет ответ с вопросом
                // по индексу и пустые сам пропускает. Фильтр здесь сдвигал ответ на второй
                // вопрос под первый, если первый оставили пустым.
                reflection: reflections)
            if result.alreadyClosed == true {
                // день уже закрывали — не ошибка, просто обновляем экран
                await performLoad()
                return true
            }
            if let practice {
                do {
                    guard let mapFile else { throw CocoaError(.fileNoSuchFile) }
                    try mapFile.update { $0.addPractice(practice, consent: includeInMap) }
                } catch {
                    mapProblem = "День закрыт. Копию ответов не удалось сохранить в карте."
                }
            }
            Haptics.success()
            resetAnswers()
            await performLoad()
            return true
        } catch let e as APIError {
            error = e
            Haptics.error()
            return false
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
            return false
        }
    }

    var canAddPractice: Bool { mapFile != nil && practiceForMap() != nil }

    private func practiceForMap() -> MapPractice? {
        guard let enrollment, let week = day?.week, let number = day?.day else { return nil }
        var lines: [MapPractice.Line] = []
        if !taskAnswer.isBlank {
            lines.append(.init(question: focusStep?.task?.text ?? "Задание", words: taskAnswer))
        }
        for (step, words) in zip(steps.filter { $0.kind == .freeText }, reflections) where !words.isBlank {
            lines.append(.init(question: step.prompt ?? "Мои наблюдения", words: words))
        }
        guard !lines.isEmpty else { return nil }
        return MapPractice(id: "\(enrollment.id)-\(week)-\(number)",
            title: "\(enrollment.name) · Неделя \(week), день \(number)", date: .now, lines: lines)
    }

    private func resetAnswers() {
        taskStatus = nil
        taskAnswer = ""
        quizAnswer = nil
        reflections = []
    }

    // MARK: - Заметка

    func addNote(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? await api.addNote(trimmed, moduleCode: enrollment?.module)
    }
}
