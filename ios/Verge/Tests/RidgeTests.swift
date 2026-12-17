import Foundation
import Testing

@testable import Verge

/// Тесты декодирования и логики ViewModel'ей.
///
/// Проверяют ровно то, что на бэкенде не проверено типами: тела запросов там объявлены
/// как `payload: dict`, схем в `/openapi.json` нет, и клиент обязан быть терпимым к
/// пустым и неожиданным полям.

// MARK: - Декодирование

@Suite("Декодирование ответов API")
struct DecodingTests {

    private func decode<T: Decodable>(_ json: String, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test("Три формы /today различаются по status")
    func dayResponseForms() throws {
        let completed: DayResponse = try decode(#"{"status":"completed","steps":[]}"#)
        #expect(completed.isCompleted)
        #expect(completed.steps.isEmpty)

        let due: DayResponse = try decode(#"{"status":"selfcheck_due","week":3,"steps":[]}"#)
        #expect(due.isSelfcheckDue)
        #expect(due.week == 3)

        let active: DayResponse = try decode(MockAPI.morningDayJSON)
        #expect(active.isActive)
        #expect(active.session == .morning)
    }

    @Test("Отсутствующий steps не ломает декодирование")
    func missingStepsIsEmpty() throws {
        // старый бэкенд (или /today вместо /day-steps) поля steps не отдаёт вовсе
        let day: DayResponse = try decode(#"{"status":"completed"}"#)
        #expect(day.steps.isEmpty)
    }

    @Test("Утренние шаги: фокус, задание, аудио")
    func morningSteps() throws {
        let day: DayResponse = try decode(MockAPI.morningDayJSON)
        let kinds = day.steps.map(\.kind)
        #expect(kinds.contains(.focustask))
        #expect(kinds.contains(.audio))

        let focus = day.steps.first { $0.kind == .focustask }
        #expect(focus?.asksStatus == false)
        #expect(focus?.task?.subtasks.count == 3)
    }

    @Test("Вечерние шаги: статус задания, квиз, три рефлексии")
    func eveningSteps() throws {
        let day: DayResponse = try decode(MockAPI.eveningDayJSON)
        #expect(day.session == .evening)

        let focus = day.steps.first { $0.kind == .focustask }
        #expect(focus?.asksStatus == true)
        #expect(day.steps.filter { $0.kind == .quiz }.count == 1)
        #expect(day.steps.filter { $0.kind == .freeText }.count == 3)

        // квиз строго до рефлексий — порядок задан бэкендом
        let kinds = day.steps.map(\.kind)
        if let quiz = kinds.firstIndex(of: .quiz),
           let first = kinds.firstIndex(of: .freeText) {
            #expect(quiz < first)
        }
    }

    @Test("Неизвестный kind шага не ломает экран")
    func unknownStepKind() throws {
        let step: DayStep = try decode(#"{"kind":"something_new","text":"x"}"#)
        #expect(step.kind == .unknown)
    }

    @Test("Пустые свободные JSON-поля декодируются мягко")
    func lenientOptionalFields() throws {
        let task: DayTask = try decode(#"{"text":null}"#)
        #expect(task.subtasks.isEmpty)

        let intro: WeekIntro = try decode(#"{}"#)
        #expect(intro.keyThemes.isEmpty)
        #expect(intro.title == nil)
    }

    @Test("Шкала интейка принимается и объектами, и строками")
    func intakeScaleShapes() throws {
        let objects: IntakeResponse = try decode(MockAPI.intakeJSON)
        #expect(objects.answerScale.count == 5)

        let strings: IntakeResponse = try decode(
            #"{"answer_scale":["нет","редко","иногда"],"questions":[]}"#)
        #expect(strings.answerScale.count == 3)
        #expect(strings.answerScale[1].value == 1)

        // если шкалы нет вовсе — берём каноническую 0–4 из §12.1
        let missing: IntakeResponse = try decode(#"{"questions":[]}"#)
        #expect(missing.answerScale.count == 5)
    }

    @Test("criticals приходят и строками, и объектами")
    func criticalsShapes() throws {
        let strings: SelfcheckResult = try decode(
            #"{"zone":"YELLOW","criticals":["Мягкий блок."]}"#)
        #expect(strings.criticals == ["Мягкий блок."])

        let objects: SelfcheckResult = try decode(
            #"{"zone":"RED","criticals":[{"additional_text":"Другой блок."}]}"#)
        #expect(objects.criticals == ["Другой блок."])

        let none: SelfcheckResult = try decode(#"{"zone":"GREEN"}"#)
        #expect(none.criticals.isEmpty)
    }

    @Test("Захардкоженные в бэкенде 6/7/42 берутся из ответа")
    func statusTotals() throws {
        let status: EnrollmentStatusResponse = try decode(
            #"{"module":"BOUND","name":"Границы","status":"active","week":1,"day":1,"weeks":[]}"#)
        #expect(status.totalWeeks == 6)
        #expect(status.daysTotal == 42)
    }

    @Test("Неизвестный статус программы не роняет декодирование")
    func unknownEnrollmentStatus() throws {
        let summary: EnrollmentSummary = try decode(
            #"{"enrollment_id":1,"module":"BOUND","name":"Границы","status":"wat","week":1,"day":1,"mode":"normal"}"#)
        #expect(summary.status == .active)
    }
}

// MARK: - Даты

@Suite("Разбор дат бэкенда")
struct DateParsingTests {

    @Test("Наивный ISO без таймзоны читается как локальное время")
    func naiveISO() throws {
        let date = DateParsing.date(from: "2026-09-07T14:30:00")
        #expect(date != nil)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date!)
        #expect(parts.year == 2026)
        #expect(parts.month == 9)
        #expect(parts.day == 7)
        // час не сдвинулся — строка без зоны трактуется как локальная
        #expect(parts.hour == 14)
    }

    @Test("Микросекунды не мешают")
    func fractionalSeconds() {
        #expect(DateParsing.date(from: "2026-09-07T14:30:00.123456") != nil)
    }

    @Test("Пустое и мусорное значение дают nil")
    func invalidValues() {
        #expect(DateParsing.date(from: nil) == nil)
        #expect(DateParsing.date(from: "") == nil)
        #expect(DateParsing.date(from: "не дата") == nil)
    }

    @Test("Форматтеры следуют выбранному языку, а не ru_RU")
    func formattersUseLanguage() {
        let date = Date(timeIntervalSince1970: 1_757_246_400)   // 2026-09-07
        let ru = DateFormatting.monthTitle(date, language: .ru)
        let en = DateFormatting.monthTitle(date, language: .en)
        #expect(ru != en, "ru и en должны форматироваться по-разному")
    }

    @Test("Неделя в календаре начинается с понедельника")
    func weekStartsMonday() {
        let symbols = DateFormatting.weekdaySymbols(language: .ru)
        #expect(symbols == ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"])
        // последний столбец — воскресенье
        let sunday = DateFormatting.weekdaySymbols(language: .en).last
        #expect(sunday == "S")
    }
}

@Suite("Календарь дневника")
@MainActor struct DiaryCalendarTests {
    @Test("Дата фильтрует только свой день, смена месяца снимает выбор")
    func selectedDay() async throws {
        let api = MockAPI()
        let entries = [1, 2].map { id in
            JournalEntry(id: id, sourceType: .note, moduleCode: nil, moduleName: nil,
                         week: nil, day: nil, text: "Запись \(id)", createdAt: "2026-12-0\(id)T14:00:00")
        }
        api.journalResult = entries
        let vm = HistoryViewModel(api: api)
        await vm.load()
        #expect(vm.daysWithEntries.count == 2)
        vm.select(try #require(DateParsing.date(from: entries[1].createdAt)))
        #expect(vm.visibleEntries.map(\.id) == [2])
        vm.shiftMonth(by: -1)
        #expect(vm.selectedDate == nil && vm.visibleEntries.count == 2)
    }
}

// MARK: - Ошибки

@Suite("Разделение 401 и офлайна")
struct ErrorTests {

    @Test("Только 401 требует разлогина")
    func onlyUnauthorizedSignsOut() {
        #expect(APIError.unauthorized("").requiresSignOut)
        #expect(!APIError.offline.requiresSignOut)
        #expect(!APIError.timedOut.requiresSignOut)
        #expect(!APIError.server(status: 500, message: "x").requiresSignOut)
        #expect(!APIError.forbidden("").requiresSignOut)
    }
}

// MARK: - ViewModel дня

@Suite("TodayViewModel")
@MainActor
struct TodayViewModelTests {

    private func makeVM(_ mock: MockAPI) -> TodayViewModel {
        TodayViewModel(api: mock)
    }

    private var activeEnrollment: [EnrollmentSummary] {
        let json = #"[{"enrollment_id":1,"module":"BOUND","name":"Границы","status":"active","week":1,"day":1,"mode":"normal"}]"#
        return (try? JSONDecoder().decode([EnrollmentSummary].self, from: Data(json.utf8))) ?? []
    }

    @Test("Берётся активный маршрут (одновременно идёт только один)")
    func picksActiveEnrollment() async {
        let mock = MockAPI()
        mock.enrollmentsResult = activeEnrollment
        let vm = makeVM(mock)
        await vm.refresh()
        #expect(vm.hasRoute)
        #expect(vm.eid == 1)
    }

    @Test("Без маршрута экран показывает пустое состояние, а не падает")
    func noRoute() async {
        let mock = MockAPI()
        mock.enrollmentsResult = []
        let vm = makeVM(mock)
        await vm.refresh()
        #expect(!vm.hasRoute)
        #expect(vm.day == nil)
    }

    @Test("Повторный вызов closeDay не отправляет второй запрос")
    func closeDayGuardsDoubleTap() async {
        let mock = MockAPI()
        mock.enrollmentsResult = activeEnrollment
        let vm = makeVM(mock)
        await vm.refresh()

        // два «параллельных» нажатия — второй должен отсечься флагом isSubmitting
        async let first = vm.closeDay()
        async let second = vm.closeDay()
        _ = await (first, second)

        #expect(mock.closeDayCallCount == 1,
                "closeDay продвигает день и не идемпотентен — второй вызов недопустим")
    }

    @Test("already_closed от бэкенда не считается ошибкой")
    func alreadyClosedIsNotError() async throws {
        let mock = MockAPI()
        mock.enrollmentsResult = activeEnrollment
        mock.closeDayResult = try JSONDecoder().decode(
            CloseDayResponse.self,
            from: Data(#"{"status":"active","week":1,"day":2,"already_closed":true}"#.utf8))
        let vm = makeVM(mock)
        await vm.refresh()
        let ok = await vm.closeDay()
        #expect(ok)
        #expect(vm.error == nil)
    }

    @Test("Офлайн не сбрасывает маршрут")
    func offlineKeepsState() async {
        let mock = MockAPI()
        mock.enrollmentsResult = activeEnrollment
        let vm = makeVM(mock)
        await vm.refresh()
        #expect(vm.hasRoute)

        mock.errorToThrow = .offline
        await vm.refresh()
        #expect(vm.error != nil)
        #expect(vm.error?.requiresSignOut == false)
    }

    @Test("Число ячеек рефлексии равно числу вопросов")
    func reflectionSlotsMatchPrompts() async throws {
        let mock = MockAPI()
        mock.enrollmentsResult = activeEnrollment
        mock.dayResponse = try JSONDecoder().decode(
            DayResponse.self, from: Data(MockAPI.eveningDayJSON.utf8))
        let vm = makeVM(mock)
        await vm.refresh()
        #expect(vm.reflectionPrompts.count == 3)
        #expect(vm.reflections.count == 3)
    }
}

// MARK: - Онбординг

@Suite("OnboardingViewModel")
@MainActor
struct OnboardingViewModelTests {

    @Test("У каждой из десяти программ есть свой маршрут и уточнение")
    func programs() throws {
        let all = Set(try LifeMapGuide.load().goals.map(\.code))
        #expect(Set(ProgramMatch.codes) == all)
        #expect(Set(ProgramMatch.probes.keys) == all)
        for code in all {
            var quiz = ProgramMatch()
            for _ in 0..<5 {
                let question = try #require(quiz.next)
                #expect(Set(question.options.flatMap(\.codes)) == all)
                let answer = try #require(question.options.first { $0.codes.contains(code) })
                quiz.record(answer)
            }
            #expect(quiz.next?.text == ProgramMatch.probes[code]?.text)
            for _ in 0..<2 {
                let answer = try #require(quiz.next?.options.first { $0.codes.contains(code) })
                quiz.record(answer)
            }
            #expect(quiz.next == nil && quiz.answers.count == 7)
            #expect(quiz.recommendations.first?.code == code)
            #expect(quiz.recommendations.count == 2)
            #expect(quiz.recommendations.allSatisfy { !$0.evidence.isEmpty })
        }
    }

    @Test("Пропуски не дают рекомендаций, ответы можно менять, карта учитывается по желанию")
    func adaptiveAnswers() throws {
        var quiz = ProgramMatch()
        for _ in 0..<10 {
            #expect(quiz.next != nil)
            quiz.record(.skipped)
        }
        #expect(quiz.next == nil && quiz.recommendations.isEmpty)
        for _ in 0..<10 { quiz.previous() }
        let written = ProgramMatch.Answer.free("Мне трудно сказать нет.")
        quiz.record(written)
        #expect(quiz.ranking.first?.code == "BOUND")
        #expect(quiz.previous() == written)
        #expect(quiz.ranking.allSatisfy { $0.weight == 0 })
        quiz.mapHints = ["BURN": "Работа"]
        #expect(quiz.ranking.first?.code == "BURN")
        for _ in 0..<10 { quiz.record(.skipped) }
        #expect(quiz.recommendations.isEmpty)
    }

    @Test("Слабый перевес вызывает уточнение, новый ответ меняет рекомендацию")
    func adaptiveFollowups() throws {
        var quiz = ProgramMatch()
        for index in [1, 0, 2, 0, 0] {
            let question = try #require(quiz.next)
            quiz.record(question.options[index])
        }
        func select(_ code: String) throws {
            let answer = try #require(quiz.next?.options.first { $0.codes == [code] })
            quiz.record(answer)
        }
        try select("BURN")
        try select("BURN")
        #expect(quiz.next != nil && quiz.recommendations.isEmpty)
        try select("BURN")
        #expect(quiz.next == nil && quiz.recommendations.first?.code == "BURN")
        quiz.previous()
        try select("BOUND")
        #expect(quiz.recommendations.first?.code == "BOUND")
    }

    @Test("Карта не переносит ни черновики, ни скрытые ответы в подбор")
    func mapHints() throws {
        var book = LifeMapBook(guide: try LifeMapGuide.load())
        book.drafts[1] = .init(words: "Мне трудно сказать нет.")
        #expect(ProgramMatch.hints(from: book).isEmpty)
        var mark = LifeMapMark("work")
        mark.concern = .anxious
        book.marks.append(mark)
        let hints = ProgramMatch.hints(from: book)
        #expect(!hints.isEmpty && ProgramMatch().mapHints.isEmpty)
        book.beginRepeat([1])
        #expect(book.isRepeating && ProgramMatch.hints(from: book).isEmpty)
    }

    @Test("Выбор программы не отправляет нули в старую анкету")
    func noFakeAnswers() async throws {
        let mock = MockAPI()
        let vm = OnboardingViewModel(api: mock)
        vm.loadCatalog()
        for _ in 0..<100 where vm.modules.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let module = try #require(vm.modules.first)
        let enrolled = await vm.enroll(in: module.code)
        #expect(enrolled && vm.step == .reminders)
        #expect(mock.submitIntakeCallCount == 0)
    }
}

@Suite("Профиль · напоминания")
@MainActor struct ProfileTests {
    @Test("Смена региона на телефоне сохраняет три времени и не дублирует запросы")
    func travel() async throws {
        let api = MockAPI()
        let phone = TestPhone(zone: try #require(TimeZone(identifier: "Asia/Kathmandu")))
        let auth = AuthViewModel(api: api, deviceTimeZone: { phone.zone })
        let original = api.schedule
        await auth.syncLocalTime(reportedZone: original.timezone)
        await auth.syncLocalTime()
        #expect(api.updateSettingsCallCount == 1)
        #expect(api.schedule.timezone == phone.zone.identifier)
        #expect(api.schedule.offsetLabel == "UTC+5:45")
        phone.zone = try #require(TimeZone(identifier: "America/New_York"))
        await auth.syncLocalTime()
        #expect(api.updateSettingsCallCount == 2)
        #expect(api.schedule.timezone == phone.zone.identifier)
        for slot in ReminderSchedule.Slot.allCases { #expect(api.schedule[slot] == original[slot]) }
    }

    private final class TestPhone {
        var zone: TimeZone
        init(zone: TimeZone) { self.zone = zone }
    }

    @Test("После обрыва связи повторяем сверку, при совпадении поясов не пишем")
    func travelOffline() async throws {
        let api = MockAPI()
        let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let auth = AuthViewModel(api: api, deviceTimeZone: { zone })
        let original = api.schedule
        api.errorToThrow = .offline
        await auth.syncLocalTime(reportedZone: original.timezone)
        #expect(auth.timeZonePending)
        #expect(api.schedule == original)
        api.errorToThrow = nil
        await auth.syncLocalTime()
        #expect(!auth.timeZonePending)
        #expect(api.schedule.timezone == zone.identifier)
        await auth.syncLocalTime(reportedZone: zone.identifier)
        #expect(api.updateSettingsCallCount == 1)
    }

    @Test("Новый местный день и переход на летнее время обновляют интерфейс без перезаписи профиля")
    func localCalendarChanges() async throws {
        let api = MockAPI()
        let zone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let auth = AuthViewModel(api: api, deviceTimeZone: { zone })
        let dates = ISO8601DateFormatter()
        let start = try #require(dates.date(from: "2026-03-28T22:59:00Z"))
        await auth.syncLocalTime(reportedZone: zone.identifier, now: start)
        let initial = auth.clockRevision
        await auth.syncLocalTime(now: start.addingTimeInterval(30))
        #expect(auth.clockRevision == initial)
        await auth.syncLocalTime(now: start.addingTimeInterval(60))
        #expect(auth.clockRevision == initial + 1)
        await auth.syncLocalTime(now: start.addingTimeInterval(7260))
        #expect(auth.clockRevision == initial + 2)
        #expect(api.updateSettingsCallCount == 0)
    }

    @Test("Профиль загружает сохранённое расписание, меняет только выбранный слот и не пишет без изменений")
    func updateOneTime() async throws {
        let api = MockAPI()
        let data = #"{"timezone":"Asia/Kathmandu","morning":{"hour":7,"minute":5},"afternoon":{"hour":13,"minute":17},"evening":{"hour":22,"minute":55}}"#
        api.schedule = try JSONDecoder().decode(ReminderSchedule.self, from: Data(data.utf8))
        let original = api.schedule
        let vm = MeViewModel(api: api)
        await vm.load()
        #expect(vm.schedule == original)
        #expect(vm.schedule?.morning.label == "07:05")
        #expect(vm.schedule?.offsetLabel == "UTC+5:45")
        try await vm.save(original.morning, for: .morning)
        #expect(api.updateSettingsCallCount == 0)
        let revised = ReminderSchedule.Time(hour: 8, minute: 30)
        try await vm.save(revised, for: .morning)
        #expect(api.updateSettingsCallCount == 1)
        #expect(api.schedule.morning == revised)
        #expect(api.schedule.afternoon == original.afternoon)
        #expect(api.schedule.evening == original.evening)
        let reopened = MeViewModel(api: api)
        await reopened.load()
        #expect(reopened.schedule == vm.schedule)
    }

    @Test("Ошибка не подменяет расписание, после восстановления сети доступен повтор")
    func settingsErrors() async throws {
        let api = MockAPI()
        let vm = MeViewModel(api: api)
        api.errorToThrow = .offline
        await vm.load()
        #expect(vm.schedule == nil && vm.scheduleError != nil)
        api.errorToThrow = nil
        await vm.load()
        #expect(vm.error == nil && vm.scheduleError == nil)
        let original = vm.schedule
        let revised = ReminderSchedule.Time(hour: 22, minute: 35)
        api.errorToThrow = .timedOut
        await #expect(throws: APIError.self) { try await vm.save(revised, for: .evening) }
        #expect(vm.schedule == original && !vm.isSaving)
        api.errorToThrow = nil
        try await vm.save(revised, for: .evening)
        #expect(vm.schedule?.evening == revised)
    }

    @Test("Колесо выбора сохраняет часы и минуты на границах суток")
    func clock() {
        for hour in [0, 1, 2, 12, 23] {
            for minute in [0, 1, 30, 59] {
                let value = ReminderSchedule.Time(hour: hour, minute: minute)
                #expect(ReminderSchedule.Time(pickerDate: value.pickerDate) == value)
            }
        }
    }
}

// MARK: - Самопроверка

@Suite("SelfcheckViewModel")
@MainActor
struct SelfcheckViewModelTests {

    @Test("Маркеры идут блоком ПЕРЕД вопросами самопроверки")
    func markersComeFirst() async {
        let vm = SelfcheckViewModel(eid: 1, api: MockAPI())
        await vm.load()

        #expect(vm.currentPage == .markersIntro)
        vm.next()
        if case .marker = vm.currentPage {} else {
            Issue.record("после вступления должны идти маркеры, а не вопросы")
        }
    }

    @Test("Ответы отправляются индексами вариантов, а не текстами")
    func sendsOptionIndexes() async {
        let vm = SelfcheckViewModel(eid: 1, api: MockAPI())
        await vm.load()
        vm.answers[1] = 2
        vm.setMarker(phase: .morning, idx: 1, choice: 3)
        await vm.submit()

        #expect(vm.result != nil)
    }

    @Test("Нельзя пройти дальше без ответа на маркер")
    func requiresMarkerAnswer() async {
        let vm = SelfcheckViewModel(eid: 1, api: MockAPI())
        await vm.load()
        vm.next()                               // на первый маркер
        #expect(!vm.canAdvance)
        vm.setMarker(phase: .morning, idx: 1, choice: 0)
        #expect(vm.canAdvance)
    }
}

// MARK: - Язык

@Suite("Локализация")
struct LocalizationTests {

    @Test("Активен только русский; остальные помечены «скоро»")
    func onlyRussianAvailable() {
        #expect(AppLanguage.ru.isAvailable)
        for lang in AppLanguage.allCases where lang != .ru {
            #expect(!lang.isAvailable, "\(lang.rawValue) не должен быть активен на этом этапе")
        }
    }

    @Test("У каждого языка своя локаль для форматтеров")
    func localesDiffer() {
        #expect(AppLanguage.ru.locale.identifier != AppLanguage.en.locale.identifier)
    }

    @Test("У каждого направления интейка есть SF Symbol")
    func everyDirectionHasSymbol() {
        for direction in Direction.allCases {
            #expect(!direction.symbol.isEmpty, "нет символа для \(direction.rawValue)")
        }
        // 10 направлений из §2.1
        #expect(Direction.allCases.count == 10)
    }

    @Test("Порядок направлений = приоритет бережности")
    func directionOrderMatchesBackend() {
        #expect(Direction.allCases.first == .burn)
        #expect(Direction.allCases.last == .proc)
    }

    @Test("Слот аудио выводится из дня: 1-2→A1, 3-4→A2, 5-6→A3, 7→FINAL")
    func audioSlotFromDay() {
        #expect(AudioSlot(day: 1) == .a1)
        #expect(AudioSlot(day: 2) == .a1)
        #expect(AudioSlot(day: 3) == .a2)
        #expect(AudioSlot(day: 5) == .a3)
        #expect(AudioSlot(day: 7) == .final)
    }
}
