import XCTest

@MainActor final class MirrorPhoneUITests: XCTestCase {
    private func signedInApp(game: Bool) throws -> XCUIApplication {
        guard let file = ProcessInfo.processInfo.environment["VERGE_LIVE_CONFIG"],
              let contents = FileManager.default.contents(atPath: file),
              let config = try JSONSerialization.jsonObject(with: contents) as? [String:Any],
              let accounts = config["accounts"] as? [String:[String:Any]],
              let login = accounts[game ? "demo" : "routes"]?["token"] as? String,
              let base = config["base"] as? String, base == "http://127.0.0.1:49751"
        else { throw XCTSkip("Requires the local simulator fixture") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-verge_qa_token",login,"-verge_qa_onboarded","YES",
                               "-AppleLanguages","(ru)","-AppleLocale","ru_RU",
                               "-ridge_base_url_override",base]
        if game { app.launchArguments += ["-verge_qa_zerkalo", "YES"] }
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.lifetime = .keepAlways
        a.name = name
        add(a)
    }

    func testCatalogIllustrations() throws {
        guard let file = ProcessInfo.processInfo.environment["VERGE_LIVE_CONFIG"],
              let data = FileManager.default.contents(atPath: file),
              let config = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let codes = config["catalog"] as? [String],
              let base = config["base"] as? String, base == "http://127.0.0.1:49751"
        else { throw XCTSkip("Requires the local simulator fixture") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-verge_qa_reset", "YES", "-AppleLanguages", "(ru)",
                               "-AppleLocale", "ru_RU", "-ridge_base_url_override", base]
        app.launch()
        XCTAssertTrue(app.buttons["welcome.catalog"].waitForExistence(timeout: 6))
        shot(app, "Welcome")
        app.buttons["welcome.catalog"].tap()
        XCTAssertEqual(codes.count, 10)
        for (index, code) in codes.enumerated() {
            let row = app.buttons["program." + code]
            XCTAssertTrue(row.waitForExistence(timeout: 5), code)
            if !row.isHittable { app.swipeUp() }
            if index == 0 || index == 5 || index == 9 { shot(app, "Catalog-\(index)") }
            row.tap()
            let title = app.staticTexts["program.title." + code]
            XCTAssertTrue(title.waitForExistence(timeout: 6), code)
            shot(app, code + "-A")
            Thread.sleep(forTimeInterval: 0.65)
            shot(app, code + "-B")
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    func testTodayMapAndRoutes() throws {
        let app = try signedInApp(game: false)
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
            if !button.isHittable { app.swipeUp() }
            button.tap()
        }

        XCTAssertTrue(app.buttons["today.chooseRoute"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["lifeMap.entry"].isHittable)
        XCTAssertTrue(app.buttons["today.chooseRoute"].isHittable)
        shot(app, "Сегодня")
        tap("today.chooseRoute")
        XCTAssertTrue(app.buttons["route.quick"].waitForExistence(timeout: 5))
        shot(app, "Выбор маршрута")
        tap("route.dismiss")
        tap("lifeMap.entry")
        XCTAssertTrue(app.buttons["lifeMap.close"].waitForExistence(timeout: 6))
        if app.buttons["lifeMap.start"].exists {
            XCTAssertTrue(app.staticTexts["Около 20 минут"].waitForExistence(timeout: 4))
            shot(app, "Начало карты")
            tap("lifeMap.start")
        } else {
            tap("lifeMap.resume")
        }
        let field = app.descendants(matching: .any)["lifeMap.words"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let draft = "Утренняя прогулка"
        if !(field.value as? String ?? "").contains(draft) {
            field.tap()
            field.typeText(draft)
        }
        tap("lifeMap.pause")
        tap("lifeMap.close")
        tap("today.chooseRoute")
        XCTAssertTrue(app.buttons["route.quick"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["route.catalog"].exists)
        XCTAssertFalse(app.buttons["program.BOUND"].exists)
        shot(app, "Сохранённый черновик")
        tap("lifeMap.entry")
        tap("lifeMap.resume")
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertTrue((field.value as? String ?? "").contains(draft))
        tap("lifeMap.pause")
        tap("lifeMap.close")
        tap("route.quick")
        tap("quick.topic.1")
        tap("quick.case.BOUND")
        tap("quick.goal.BOUND")
        XCTAssertTrue(app.buttons["quick.about"].waitForExistence(timeout: 5))
        shot(app, "Подбор за три вопроса")
        tap("route.dismiss")
        app.tabBars.buttons["Путь"].tap()
        tap("Выбрать маршрут")
        XCTAssertTrue(app.buttons["route.quick"].waitForExistence(timeout: 5))
        tap("route.catalog")
        XCTAssertTrue(app.buttons["program.BOUND"].waitForExistence(timeout: 5))
    }

    func testOptInAndFallback() throws {
        let app = try signedInApp(game: true)
        let enabled = app.buttons["mirror.ai"]
        XCTAssertTrue(enabled.waitForExistence(timeout: 8))
        enabled.tap()
        XCTAssertTrue(app.buttons["Включить"].waitForExistence(timeout: 7))
        app.buttons["Включить"].tap()
        let web = app.webViews.firstMatch
        let topic = web.textViews.firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 5))
        XCTAssertTrue(web.buttons["Надиктовать"].exists)
        if !topic.isHittable { web.swipeUp() }
        topic.tap()
        topic.typeText("Хочу отказать коллеге")
        let roll = web.buttons["Бросить кубик"]
        if !roll.isHittable { web.swipeUp() }
        roll.tap()
        XCTAssertTrue(web.staticTexts["Что вам сегодня особенно важно сохранить?"].waitForExistence(timeout: 10))
        let reply = web.textViews.firstMatch
        if !reply.isHittable { web.swipeUp() }
        reply.tap()
        reply.typeText("Мой свободный вечер")
        let next = web.buttons["Ответить и продолжить"]
        if !next.isHittable { web.swipeUp() }
        next.tap()
        XCTAssertTrue(web.staticTexts["ИИ не ответил. Вопрос подобран на устройстве."].waitForExistence(timeout: 8))
        XCTAssertTrue(web.staticTexts.matching(NSPredicate(format:"label BEGINSWITH 'Ход 2'")).firstMatch.waitForExistence(timeout: 6))
        shot(app, "Локальный вопрос")
    }

    func testGuestCardAndRequiredAnswer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-verge_qa_reset","YES","-verge_qa_manual_voice","YES","-AppleLanguages","(ru)","-AppleLocale","ru_RU",
                               "-ridge_base_url_override","http://127.0.0.1:49617"]
        app.launch()
        let entry = app.buttons["welcome.mirror"]
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        shot(app, "Вход")
        if !entry.isHittable { app.swipeUp() }
        entry.tap()
        let web = app.webViews.firstMatch
        let roll = web.buttons["Бросить кубик"]
        XCTAssertTrue(roll.waitForExistence(timeout: 10))
        XCTAssertFalse(roll.isEnabled)
        shot(app, "01-Начало")
        XCTAssertFalse(web.buttons["Отказать коллеге"].exists)
        let dictate = web.buttons["Надиктовать"]
        XCTAssertTrue(dictate.waitForExistence(timeout: 5))
        if !dictate.isHittable { web.swipeUp() }
        dictate.tap()
        let editor = app.textViews["mirror.voice.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let insert = app.buttons["mirror.voice.insert"]
        XCTAssertFalse(insert.isEnabled)
        editor.tap()
        editor.typeText("Меня просят подменить коллегу")
        shot(app, "Диктовка")
        insert.tap()
        XCTAssertTrue(roll.waitForExistence(timeout: 4))
        XCTAssertTrue(roll.isEnabled)
        dictate.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, "Меня просят подменить коллегу")
        app.buttons["mirror.voice.cancel"].tap()
        XCTAssertTrue(roll.waitForExistence(timeout: 4))
        XCTAssertTrue(roll.isEnabled)
        if !roll.isHittable { web.swipeUp() }
        roll.tap()
        XCTAssertTrue(web.staticTexts["Ход 1"].waitForExistence(timeout: 10))
        let next = web.buttons["Ответить и продолжить"]
        XCTAssertTrue(next.waitForExistence(timeout: 7))
        XCTAssertFalse(next.isEnabled)
        XCTAssertTrue(dictate.exists)
        shot(app, "02-Вопрос")
        let cards = web.descendants(matching: .any).matching(NSPredicate(format:"label == %@", "Карты")).firstMatch
        XCTAssertTrue(cards.waitForExistence(timeout: 4))
        cards.tap()
        XCTAssertTrue(web.staticTexts["Ход 1"].waitForExistence(timeout: 5))
        let reply = web.textViews.firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        if !reply.isHittable { web.swipeUp() }
        reply.tap()
        reply.typeText("Не знаю")
        if !next.isHittable { web.swipeUp() }
        next.tap()
        XCTAssertTrue(web.staticTexts["Ход 2"].waitForExistence(timeout: 10))
        shot(app, "03-Продолжение")
        app.buttons["mirror.close"].tap()
        XCTAssertTrue(app.buttons["Остаться"].waitForExistence(timeout: 4))
    }
}
