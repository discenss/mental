import XCTest

@MainActor final class MirrorPhoneUITests: XCTestCase {
    private func signedInApp(game: Bool, profile: String = "routes", arguments: [String] = []) throws -> XCUIApplication {
        guard let file = ProcessInfo.processInfo.environment["VERGE_LIVE_CONFIG"],
              let contents = FileManager.default.contents(atPath: file),
              let config = try JSONSerialization.jsonObject(with: contents) as? [String:Any],
              let accounts = config["accounts"] as? [String:[String:Any]],
              let login = accounts[game ? "demo" : profile]?["token"] as? String,
              let base = config["base"] as? String, let url = URL(string: base),
              url.scheme == "http", url.host == "127.0.0.1", url.port != nil
        else { throw XCTSkip("Requires the local simulator fixture") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-verge_qa_token",login,"-verge_qa_onboarded","YES",
                               "-AppleLanguages","(ru)","-AppleLocale","ru_RU",
                               "-ridge_base_url_override",base] + arguments
        app.launchEnvironment["VERGE_QA_MIRROR_RUN"] = UUID().uuidString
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

    func testProfile() throws {
        let app = try signedInApp(game: false)
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let item = app.buttons[id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 6), id, file: file, line: line)
            if !item.isHittable { app.swipeUp() }
            item.tap()
        }
        tap("tab.me")
        let morning = app.buttons["me.reminder.morning"]
        XCTAssertTrue(morning.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["me.reminder.afternoon"].exists)
        XCTAssertTrue(app.buttons["me.reminder.evening"].exists)
        XCTAssertFalse(app.buttons["me.changeRoute"].exists)
        shot(app, "Профиль")
        let before = try XCTUnwrap(morning.value as? String)
        tap("me.reminder.morning")
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        let minute = app.pickerWheels.element(boundBy: 1)
        let target = before.hasSuffix("35") ? "15" : "35"
        minute.adjust(toPickerWheelValue: target)
        shot(app, "Время")
        tap("me.reminder.save")
        XCTAssertTrue(morning.waitForExistence(timeout: 5))
        tap("tab.today")
        tap("tab.me")
        XCTAssertTrue(morning.waitForExistence(timeout: 6))
        XCTAssertEqual(morning.value as? String, String(before.prefix(3)) + target)
        tap("me.reminder.afternoon")
        tap("me.reminder.cancel")
        tap("me.language")
        XCTAssertTrue(app.buttons["me.locale.ru"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["me.locale.en"].isEnabled)
        shot(app, "Язык")
        tap("me.locale.ru")
        tap("me.telegram")
        tap("Отмена")
        tap("me.about")
        XCTAssertTrue(app.staticTexts["Verge"].waitForExistence(timeout: 4))
        shot(app, "О приложении")
        tap("me.about.close")
        tap("me.signOut")
        tap("Отмена")
        XCTAssertTrue(app.buttons["tab.me"].isSelected)
    }

    func testProfileWithRoute() throws {
        let app = try signedInApp(game: false, profile: "active")
        let tab = app.buttons["tab.me"]
        XCTAssertTrue(tab.waitForExistence(timeout: 6))
        tab.tap()
        let change = app.buttons["me.changeRoute"]
        XCTAssertTrue(change.waitForExistence(timeout: 7))
        XCTAssertTrue(app.buttons["me.reminder.morning"].waitForExistence(timeout: 6))
        shot(app, "Профиль с программой")
        change.tap()
        XCTAssertTrue(app.alerts.buttons["Отмена"].waitForExistence(timeout: 4))
        app.alerts.buttons["Отмена"].tap()
        XCTAssertTrue(change.exists)
        app.swipeUp()
        shot(app, "Настройки профиля")
    }

    func testProfileDarkAppearance() throws {
        let device = XCUIDevice.shared
        let previous = device.appearance
        defer { device.appearance = previous }
        device.appearance = .dark
        let app = try signedInApp(game: false)
        let tab = app.buttons["tab.me"]
        XCTAssertTrue(tab.waitForExistence(timeout: 7))
        tab.tap()
        XCTAssertTrue(app.buttons["me.reminder.evening"].waitForExistence(timeout: 6))
        shot(app, "Тёмная тема")
    }

    func testProfileLargeText() throws {
        let app = try signedInApp(game: false, arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"
        ])
        let tab = app.buttons["tab.me"]
        XCTAssertTrue(tab.waitForExistence(timeout: 7))
        tab.tap()
        XCTAssertTrue(app.buttons["me.reminder.evening"].waitForExistence(timeout: 6))
        shot(app, "Крупный шрифт")
        app.swipeUp()
        shot(app, "Крупные настройки")
    }

    func testHistoryAndPathTitles() throws {
        let app = try signedInApp(game: false, profile: "catalog")
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let element = app.buttons[id].firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 6), id, file: file, line: line)
            if !element.isHittable { app.swipeUp() }
            element.tap()
        }
        tap("tab.history")
        let month = app.staticTexts["history.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 6))
        let name = month.label
        XCTAssertTrue(app.staticTexts["История"].exists)
        let number = Calendar.current.component(.day, from: Date())
        let id = "history.day.\(number)"
        let today = app.buttons[id].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        shot(app, "История")
        tap(id)
        XCTAssertTrue(today.isSelected)
        shot(app, "Выбранный день")
        if app.buttons["history.entry"].firstMatch.exists {
            tap("history.entry")
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 6))
            shot(app, "Запись")
            back.tap()
            XCTAssertTrue(today.waitForExistence(timeout: 6))
        }
        tap("history.previous")
        XCTAssertNotEqual(month.label, name)
        tap("history.next")
        XCTAssertEqual(month.label, name)
        XCTAssertFalse(today.isSelected)
        tap("tab.path")
        XCTAssertTrue(app.staticTexts["Пройденный путь"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Выбрать маршрут"].waitForExistence(timeout: 5))
        shot(app, "Пройденный путь")
    }

    func testHistoryDarkAndLarge() throws {
        let device = XCUIDevice.shared
        let previous = device.appearance
        defer { device.appearance = previous }
        device.appearance = .dark
        let app = try signedInApp(game: false, arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"
        ])
        let tab = app.buttons["tab.history"]
        XCTAssertTrue(tab.waitForExistence(timeout: 6))
        tab.tap()
        XCTAssertTrue(app.buttons["history.day.22"].waitForExistence(timeout: 5))
        shot(app, "Календарь крупным шрифтом")
        app.buttons["tab.path"].tap()
        XCTAssertTrue(app.staticTexts["Пройденный путь"].waitForExistence(timeout: 6))
        shot(app, "Путь крупным шрифтом")
    }

    func testCatalogIllustrations() throws {
        guard let file = ProcessInfo.processInfo.environment["VERGE_LIVE_CONFIG"],
              let data = FileManager.default.contents(atPath: file),
              let config = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let codes = config["catalog"] as? [String],
              let base = config["base"] as? String, let url = URL(string: base),
              url.scheme == "http", url.host == "127.0.0.1", url.port != nil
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
        XCTAssertTrue(app.buttons["zerkalo.entry"].exists)
        shot(app, "Сегодня")
        tap("tab.history")
        tap("tab.me")
        tap("tab.today")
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
        XCTAssertTrue(app.buttons["quick.own"].waitForExistence(timeout: 5))
        shot(app, "Первый вопрос")
        tap("quick.own")
        XCTAssertTrue(app.buttons["quick.dictate"].waitForExistence(timeout: 3))
        tap("quick.own")
        for (i, index) in [1,0,2,0,0,0,0].enumerated() {
            if i == 5 { shot(app, "Уточнение") }
            tap("quick.option.\(i + 1).\(index)")
        }
        XCTAssertTrue(app.buttons["quick.about"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["quick.result.BOUND"].exists)
        XCTAssertTrue(app.buttons["quick.other"].exists)
        shot(app, "Подбор программы")
        tap("route.dismiss")
        tap("tab.path")
        XCTAssertFalse(app.buttons["lifeMap.entry"].exists)
        XCTAssertFalse(app.buttons["zerkalo.entry"].exists)
        shot(app, "Путь")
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

    func testTodayWithProgram() throws {
        let app = try signedInApp(game: false, profile: "active")
        if app.navigationBars.buttons["Закрыть"].waitForExistence(timeout: 3) {
            app.navigationBars.buttons["Закрыть"].tap()
        }
        let entry = app.buttons["zerkalo.entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["lifeMap.entry"].isHittable)
        XCTAssertTrue(entry.isHittable)
        XCTAssertFalse(app.buttons["today.chooseRoute"].exists)
        shot(app, "Сегодня с программой")
        app.buttons["tab.path"].tap()
        XCTAssertTrue(app.buttons["tab.path"].isSelected)
        XCTAssertFalse(app.buttons["lifeMap.entry"].exists)
        XCTAssertFalse(app.buttons["zerkalo.entry"].exists)
        shot(app, "Путь с программой")
    }

    func testClassicSharesDay() throws {
        let app = try signedInApp(game: false)
        func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
            if !button.isHittable { app.swipeUp() }
            button.tap()
        }
        tap("zerkalo.entry")
        tap("Другие режимы")
        tap("Классическая игра")
        tap("zerkalo.roll")
        XCTAssertTrue(app.buttons["zerkalo.early"].waitForExistence(timeout: 5))
        tap("zerkalo.close")
        tap("zerkalo.entry")
        tap("zerkalo.early")
        tap("zerkalo.finish")
        XCTAssertFalse(app.buttons["zerkalo.replay"].exists)
        tap("zerkalo.return")
        let entry = app.buttons["zerkalo.entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        XCTAssertFalse(entry.isEnabled)
    }

    func testOneSituationPerDay() throws {
        let app = try signedInApp(game: false)
        let entry = app.buttons["zerkalo.entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        if !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(app.buttons["mirror.close"].waitForExistence(timeout: 5))
        app.buttons["mirror.close"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        XCTAssertTrue(entry.isEnabled)
        entry.tap()
        let web = app.webViews.firstMatch
        let topic = web.textViews.firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 8))
        if !topic.isHittable { web.swipeUp() }
        topic.tap()
        topic.typeText("Снова спор с другом")
        let roll = web.buttons["Бросить кубик"]
        if !roll.isHittable { web.swipeUp() }
        roll.tap()
        let branch = web.buttons["Завершить с этим ответом"]
        XCTAssertTrue(branch.waitForExistence(timeout: 9))
        let reply = web.textViews.firstMatch
        if !reply.isHittable { web.swipeUp() }
        reply.tap()
        reply.typeText("Хочу сохранить дружбу")
        if !branch.isHittable { web.swipeUp() }
        branch.tap()
        let close = web.buttons["Закрыть «Зеркало»"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        XCTAssertFalse(web.buttons["Начать заново"].exists)
        if !close.isHittable { web.swipeUp() }
        close.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 7))
        XCTAssertFalse(entry.isEnabled)
        shot(app, "На сегодня всё")
        app.terminate()
        app.launch()
        XCTAssertTrue(entry.waitForExistence(timeout: 7))
        XCTAssertFalse(entry.isEnabled)
    }

    func testGuestCardAndRequiredAnswer() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["VERGE_QA_MIRROR_RUN"] = UUID().uuidString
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
        XCTAssertTrue(web.textViews.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.45)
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
        app.buttons["Сделать паузу"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(entry.waitForExistence(timeout: 7))
        if !entry.isHittable { app.swipeUp() }
        entry.tap()
        XCTAssertTrue(web.staticTexts["Ход 2"].waitForExistence(timeout: 10))
        XCTAssertFalse(web.buttons["Бросить кубик"].exists)
        XCTAssertFalse(app.buttons["Другие режимы"].exists)
        shot(app, "После паузы")
        app.buttons["mirror.close"].tap()
        XCTAssertTrue(app.buttons["Завершить на сегодня"].waitForExistence(timeout: 4))
        app.buttons["Завершить на сегодня"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        XCTAssertFalse(entry.isEnabled)
    }
}
