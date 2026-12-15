import XCTest

@MainActor
final class MapPortraitUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launchPreview() {
        continueAfterFailure = false
        app.launchArguments = ["-verge_map_preview", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        app.launchEnvironment["VERGE_MAP_TEST_RUN"] = UUID().uuidString
        app.launch()
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 6), id, file: file, line: line)
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private func shot(_ name: String) {
        let file = XCTAttachment(screenshot: app.screenshot())
        file.name = name
        file.lifetime = .keepAlways
        add(file)
    }

    func testThreeAnswersAdvanceAndResumeAtFour() {
        launchPreview()
        tap("lifeMap.switch")
        tap("lifeMap.start")
        func checkNumber(_ n: Int) {
            let counter = String(format: "Вопрос %02d из 20", n)
            XCTAssertTrue(app.staticTexts[counter].waitForExistence(timeout: 5), counter)
        }
        for n in 1...3 {
            checkNumber(n)
            let field = app.descendants(matching: .any)["lifeMap.words"]
            field.tap()
            field.typeText("Тестовый ответ " + String(n))
            // Leave the first field focused during navigation, as in manual entry.
            if n != 1, app.buttons["Готово"].isHittable { app.buttons["Готово"].tap() }
            tap("lifeMap.submit")
        }
        checkNumber(4)
        tap("lifeMap.pause")
        tap("lifeMap.switch")
        tap("lifeMap.switch")
        tap("lifeMap.resume")
        checkNumber(4)
        shot("14-sequence")
    }

    func testReviewAndChooseGoal() {
        launchPreview()
        let results = app.segmentedControls.buttons["Итоги"]
        XCTAssertTrue(results.waitForExistence(timeout: 6))
        results.tap()
        XCTAssertTrue(app.buttons["lifeMap.source.8"].firstMatch.waitForExistence(timeout: 6))
        shot("16-insights")
        tap("lifeMap.accept.expectations")
        XCTAssertTrue(app.buttons["lifeMap.recommended"].waitForExistence(timeout: 5))
        tap("lifeMap.recommended")
        XCTAssertTrue(app.staticTexts["Личные границы"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["lifeMap.about"].waitForExistence(timeout: 5))
        shot("17-program")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Отменить отметку")
        tap("lifeMap.dismiss.expectations")
        XCTAssertFalse(app.buttons["lifeMap.dismiss.expectations"].exists)
        shot("18-feedback")
    }

    func testDrawing() {
        launchPreview()
        let work = app.buttons["lifeMap.petal.work"]
        XCTAssertTrue(work.waitForExistence(timeout: 6))
        work.tap()
        XCTAssertTrue(app.staticTexts["lifeMap.selectedState"].label.contains("Тревожно"))
        XCTAssertTrue(app.staticTexts["lifeMap.colorReason"].label.contains("Два цвета"))
        shot("01-work")
        Thread.sleep(forTimeInterval: 0.75)
        shot("02-motion")
        if app.buttons["lifeMap.motion"].exists {
            tap("lifeMap.motion")
            XCTAssertEqual(app.buttons["lifeMap.motion"].label, "Включить движение")
        }
        app.segmentedControls.buttons["О себе"].tap()
        tap("lifeMap.petal.theme1")
        XCTAssertTrue(app.buttons["lifeMap.colorSource.strain.6"].exists)
        shot("03-personal")
        tap("lifeMap.switch")
        XCTAssertTrue(app.buttons["lifeMap.start"].waitForExistence(timeout: 5))
        shot("04-own")
        tap("lifeMap.switch")
        XCTAssertTrue(app.buttons["lifeMap.petal.work"].waitForExistence(timeout: 5))
    }

    func testAreaIcons() {
        launchPreview()
        for (id, title) in [("health", "Здоровье и сон"), ("work", "Работа и учёба"),
                            ("money", "Деньги"), ("home", "Дом и быт"),
                            ("love", "Партнёрство и близость"), ("family", "Семья"),
                            ("friends", "Друзья и общение"), ("rest", "Отдых и увлечения"),
                            ("self", "Отношение к себе"), ("future", "Планы и смысл")] {
            let key = "lifeMap.petal." + id
            tap(key)
            XCTAssertEqual(app.buttons[key].label, title)
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 3))
            if id == "family" { shot("12-family") }
            if id == "self" { shot("13-self") }
        }
    }

    func testClarification() {
        launchPreview()
        tap("lifeMap.switch")
        tap("lifeMap.assistant")
        XCTAssertTrue(app.buttons["lifeMap.enableAssistant"].waitForExistence(timeout: 5))
        shot("05-opt-in")
        tap("lifeMap.enableAssistant")
        tap("lifeMap.start")
        func answer(_ value: String) {
            let field = app.descendants(matching: .any)["lifeMap.words"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(value)
            if app.buttons["Готово"].isHittable { app.buttons["Готово"].tap() }
            tap("lifeMap.send")
        }
        answer("Нормально")
        XCTAssertTrue(app.staticTexts["lifeMap.followUp"].waitForExistence(timeout: 5))
        shot("06-question")
        answer("Люблю работу, но тревожусь из-за сроков.")
        XCTAssertTrue(app.staticTexts["lifeMap.question"].waitForExistence(timeout: 5))
        tap("lifeMap.pause")
        app.segmentedControls.buttons["Рисунок"].tap()
        XCTAssertTrue(app.buttons["lifeMap.petal.work"].waitForExistence(timeout: 5))
        tap("lifeMap.petal.work")
        XCTAssertEqual(app.staticTexts["lifeMap.selectedState"].label, "И то и другое")
        shot("07-interpretation")
    }
}
