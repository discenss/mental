import XCTest

/// Галерея экранов для ревью дизайна (#54).
///
/// Не обычный тест: ничего не проверяет, а проходит сценарии и снимает скриншоты
/// (`XCTAttachment`, `.keepAlways`). Требует локальный бэкенд с засеянными QA-пользователями —
/// запускается только из `qa/run_gallery.sh`, который передаёт через `TEST_RUNNER_*`:
///   VERGE_QA_SCENARIOS — путь к JSON из `qa/qa_seed.py`;
///   VERGE_QA_BASE_URL  — адрес локального API.
/// Имя скриншота: `<сценарий>__<NN>_<что на экране>`.
final class ScreensGalleryUITests: XCTestCase {
    struct Scenario: Decodable {
        let key: String
        let title: String
        let token: String
        let onboarded: Bool
    }

    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var counter = 0
    private var current = ""

    override func setUp() {
        continueAfterFailure = true
    }

    private func scenarios() throws -> [Scenario] {
        guard let path = env["VERGE_QA_SCENARIOS"] else {
            throw XCTSkip("VERGE_QA_SCENARIOS не задан — запускайте через qa/run_gallery.sh")
        }
        struct File: Decodable { let scenarios: [Scenario] }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let all = try JSONDecoder().decode(File.self, from: data).scenarios
        if let only = env["VERGE_QA_ONLY"], !only.isEmpty {
            let keys = Set(only.split(separator: ",").map(String.init))
            return all.filter { keys.contains($0.key) }
        }
        return all
    }

    private func launch(token: String?, onboarded: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-verge_qa_reset", "YES",
                    "-ridge_base_url_override", env["VERGE_QA_BASE_URL"] ?? "http://127.0.0.1:8765",
                    "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        if let token {
            args += ["-verge_qa_token", token, "-verge_qa_onboarded", onboarded ? "YES" : "NO"]
        }
        app.launchArguments = args
        app.launch()
        settle(3)
        return app
    }

    private func settle(_ seconds: TimeInterval = 1.2) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func shot(_ app: XCUIApplication, _ what: String) {
        counter += 1
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = String(format: "%@__%02d_%@", current, counter, what)
        a.lifetime = .keepAlways
        add(a)
    }

    /// Снимок, затем прокрутка вниз до конца ленты (пока экран меняется, не больше `max`).
    private func shotScrolling(_ app: XCUIApplication, _ what: String, max: Int = 6) {
        shot(app, what)
        var last = app.screenshot().pngRepresentation
        for i in 1...max {
            app.swipeUp(velocity: .slow)
            settle(0.8)
            let now = app.screenshot().pngRepresentation
            if now == last { break }
            last = now
            shot(app, "\(what)_scroll\(i)")
        }
    }

    @discardableResult
    private func tap(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 4) -> Bool {
        let b = app.buttons[label].firstMatch
        guard b.waitForExistence(timeout: timeout), b.isEnabled else { return false }
        if !b.isHittable { app.swipeUp(velocity: .slow); settle(0.5) }
        guard b.isHittable else { return false }
        b.tap()
        settle()
        return true
    }

    private func tab(_ app: XCUIApplication, _ label: String) -> Bool {
        let b = app.tabBars.buttons[label]
        guard b.waitForExistence(timeout: 3) else { return false }
        b.tap()
        settle(1.5)
        return true
    }

    /// Пройти анкету (тест программы / вопросы недели / самопроверку): выбирать
    /// вариант на каждой странице и снимать её.
    private func walkQuestionnaire(_ app: XCUIApplication, _ what: String, maxPages: Int = 40,
                                   shootPages: Int = 40) {
        for page in 1...maxPages {
            pickOption(app)
            if page <= shootPages { shot(app, "\(what)_p\(page)") }
            if tap(app, "Дальше", timeout: 1) { continue }
            if page > shootPages { shot(app, "\(what)_p\(page)_last") }
            break
        }
    }

    /// Выбрать вариант ответа на странице анкеты: варианты — кнопки внутри прокрутки;
    /// берём средний, чтобы на снимке было видно выбранное состояние.
    private func pickOption(_ app: XCUIApplication) {
        let options = app.scrollViews.firstMatch.buttons
        let n = options.count
        guard n >= 2 else { return }
        let b = options.element(boundBy: n / 2)
        if b.isHittable { b.tap(); settle(0.6) }
    }

    // MARK: - Сценарии

    func testWelcomeAndAuth() throws {
        current = "welcome"
        let app = launch(token: nil, onboarded: false)
        shotScrolling(app, "welcome", max: 2)
        for label in ["Начать", "Продолжить", "Дальше"] where tap(app, label, timeout: 1) {
            shot(app, "after_\(label)")
            break
        }
        app.terminate()
    }

    func testScenarios() throws {
        for sc in try scenarios() {
            XCTContext.runActivity(named: sc.title) { _ in
                current = sc.key
                counter = 0
                let app = launch(token: sc.token, onboarded: sc.onboarded)
                run(sc.key, app)
                app.terminate()
            }
        }
    }

    /// В первый день недели поверх «Сегодня» открывается лист «Новая неделя» —
    /// снимаем его и закрываем, чтобы дальше снимать сам день.
    private func passWeekIntro(_ app: XCUIApplication) {
        let label = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Новая неделя")).firstMatch
        guard label.waitForExistence(timeout: 1.5) else { return }
        shotScrolling(app, "week_intro", max: 2)
        if !tap(app, "Продолжить", timeout: 1) { _ = tap(app, "Закрыть", timeout: 1) }
        settle(1.5)
    }

    private func run(_ scenario: String, _ app: XCUIApplication) {
        if scenario != "onboarding" { passWeekIntro(app) }
        switch scenario {
        case "onboarding":
            // язык → вступление подбора маршрута → 30 вопросов → результат подбора
            shot(app, "language")
            guard tap(app, "Дальше", timeout: 2) else { return }
            shot(app, "intake_intro")
            guard tap(app, "Дальше", timeout: 2) else { return }
            for q in 1...32 {
                let option = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "иногда")).firstMatch
                if option.waitForExistence(timeout: 2), option.isHittable { option.tap(); settle(0.8) }
                if q <= 2 || q >= 30 { shot(app, "intake_q\(q)") }
                if tap(app, "Подвести итоги", timeout: 0.5) { break }
                _ = tap(app, "Дальше", timeout: 0.5)
            }
            settle(2)
            for page in 1...4 {
                shotScrolling(app, "intake_result_\(page)", max: 3)
                let next = ["Начать этот маршрут", "Готово", "Продолжить", "Дальше"]
                guard next.contains(where: { tap(app, $0, timeout: 1) }) else { break }
            }

        case "v2_entry_test", "v2_final_test":
            shotScrolling(app, "today", max: 2)
            if tap(app, "Пройти тест") {
                walkQuestionnaire(app, "test")
                if tap(app, "Сохранить ответы") { shot(app, "test_saved") }
            }

        case "v2_w1_questions", "v1_bound_selfcheck":
            shotScrolling(app, "today", max: 2)
            if tap(app, "Ответить на вопросы недели") || tap(app, "Пройти самопроверку") {
                walkQuestionnaire(app, "questions")
                if tap(app, "Подвести итоги") || tap(app, "Сохранить ответы") { shot(app, "questions_result") }
            }

        case "v2_w1d1_morning", "v1_anx_w1d1_morning":
            shotScrolling(app, "today_morning")
            if tap(app, "Открыть день") { shotScrolling(app, "today_opened", max: 3) }

        case "v2_w1d1_evening":
            shotScrolling(app, "today_evening", max: 3)
            if tap(app, "Закрыть день") {
                for page in 1...6 {
                    shot(app, "close_day_p\(page)")
                    let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
                    if field.exists, field.isHittable {
                        field.tap()
                        field.typeText("Заметила, что тревога начинается с плеч.")
                        settle(0.6)
                        shot(app, "close_day_p\(page)_typed")
                    }
                    for option in ["Сделано", "Частично"] where tap(app, option, timeout: 0.5) { break }
                    guard tap(app, "Дальше", timeout: 1) || tap(app, "Закрыть день", timeout: 1) else { break }
                }
                shot(app, "close_day_done")
            }

        case "v2_w1d2_morning":
            shotScrolling(app, "today_morning")
            if tap(app, "Вчерашняя часть", timeout: 2) { shot(app, "previous_part_expanded") }

        case "v2_w1d7_morning", "v1_anx_w3d2", "v1_bound_w3d2", "v2_completed":
            shotScrolling(app, "today")
            if tab(app, "Путь") { shotScrolling(app, "path", max: 4) }
            if tab(app, "История") { shotScrolling(app, "history", max: 3) }
            if scenario == "v2_w1d7_morning", tab(app, "Я") { shotScrolling(app, "me", max: 3) }

        default:
            shotScrolling(app, "today")
        }
    }
}
