import Foundation
import Testing

@testable import Verge

/// «Тёплый обзор»: порядок утренней ленты (практика раньше задания у обычного дня v2),
/// подписи практики и шагов задания. Оформление (отступы, цвета) тестами не закрепляем.

private func decodeJSON<T: Decodable>(_ json: String, as type: T.Type = T.self) throws -> T {
    try JSONDecoder().decode(T.self, from: Data(json.utf8))
}

/// Короткая запись ленты для сравнения: порядок и роль элементов, без UUID шагов.
private func shape(_ items: [MorningItem]) -> [String] {
    items.map { item -> String in
        switch item {
        case .block(let s):  return "block:\(s.at ?? "")"
        case .intent:        return "intent"
        case .task:          return "task"
        case .audio:         return "audio"
        case .text:          return "text"
        case .note:          return "note"
        }
    }
}

private func feed(_ day: DayResponse) -> [String] {
    shape(MorningFeed.items(steps: day.steps, isV2: day.schema >= 2, day: day.day))
}

@Suite("Сегодня: порядок утренней ленты")
struct MorningFeedTests {

    private let task = #"{"kind":"focustask","role":"morning","focus":"Фокус.","asks_status":false,"task":{"text":null,"subtasks":[],"steps":[{"title":"Шаг","text":"Текст"}]}}"#
    private let text = #"{"kind":"text","code":"TEXT_A","title":"Практика","part":1,"parts_total":2,"continues":false}"#
    private let audio = #"{"kind":"audio","code":"AUDIO_A","title":"Аудио"}"#

    private func block(_ at: String) -> String {
        #"{"kind":"info","role":"block","block_kind":"\#(at)","title":"Блок","body":"Текст","at":"\#(at)"}"#
    }

    private func day(schema: Int = 2, day: Int = 2, steps: [String]) throws -> DayResponse {
        try decodeJSON(#"{"status":"active","schema":\#(schema),"session":"morning","week":1,"day":\#(day),"steps":[\#(steps.joined(separator: ","))]}"#)
    }

    @Test("Обычный день v2: практика стоит перед заданием, которое на неё ссылается")
    func v2PracticeBeforeTask() throws {
        let day: DayResponse = try decodeJSON(MockAPI.morningDayV2JSON)
        #expect(feed(day) == ["block:week_start", "text", "task", "note"])
    }

    @Test("v2: блоки остаются у своих точек вставки")
    func v2BlocksKeepAnchors() throws {
        let d = try day(steps: [block("after_audio"), block("after_task"), block("before_task"),
                                block("week_start"), task, text])
        #expect(feed(d) == ["block:week_start", "text", "block:after_audio",
                            "block:before_task", "task", "block:after_task", "note"])
    }

    @Test("v1 сохраняет прежний порядок: задание, затем аудио")
    func v1KeepsOrder() throws {
        let day: DayResponse = try decodeJSON(MockAPI.morningDayJSON)
        #expect(day.schema == 1)
        #expect(feed(day) == ["task", "audio", "note"])
    }

    @Test("v1 с текстовой практикой не переставляется")
    func v1WithTextKeepsOrder() throws {
        let d = try day(schema: 1, steps: [task, text])
        #expect(feed(d) == ["task", "text", "note"])
    }

    @Test("День v2 с аудио продолжает пользоваться прежним сценарием")
    func v2WithAudioKeepsOrder() throws {
        let d = try day(steps: [block("before_task"), task, audio, text, block("after_audio")])
        #expect(feed(d) == ["block:before_task", "task", "audio", "text", "block:after_audio", "note"])
    }

    @Test("День 7 v2 не переставляется")
    func v2Day7KeepsOrder() throws {
        let d = try day(day: 7, steps: [task, text])
        #expect(feed(d) == ["task", "text", "note"])
    }

    @Test("Практика без кода не попадает в ленту — фиктивной практики нет")
    func noFakePractice() throws {
        let d = try day(steps: [task, #"{"kind":"text","title":"Без кода"}"#])
        #expect(feed(d) == ["task", "note"])
    }

    @Test("Фокус не отдельный элемент ленты, а часть вступления")
    func focusIsNotAnItem() throws {
        let d = try day(steps: [task, text])
        #expect(!feed(d).contains("focus"))
    }

    @Test("Id практики зависит от кода и части — состояние раскрытия не переезжает на другую")
    func textIdChangesWithPractice() throws {
        let a = try day(steps: [text]).steps[0]
        let b = try day(steps: [#"{"kind":"text","code":"TEXT_B","part":1,"parts_total":2}"#]).steps[0]
        let c = try day(steps: [#"{"kind":"text","code":"TEXT_A","part":2,"parts_total":2}"#]).steps[0]
        #expect(MorningItem.text(a).id != MorningItem.text(b).id)
        #expect(MorningItem.text(a).id != MorningItem.text(c).id)
    }

    @Test("Id элементов ленты не повторяются (индексы каскада уникальны)")
    func idsAreUnique() throws {
        let d = try day(steps: [block("week_start"), block("before_task"), task, text,
                                block("after_task"), block("after_audio")])
        let ids = MorningFeed.items(steps: d.steps, isV2: true, day: 2).map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}

@Suite("Сегодня: практика и шаги задания")
struct TodayLabelsTests {

    @Test("Метка над заголовком практики")
    func kicker() {
        #expect(TextCard.kicker(part: 2, partsTotal: 2, continues: false) == "Чтение · Часть 2 из 2")
        #expect(TextCard.kicker(part: 1, partsTotal: 1, continues: true) == "Чтение · Продолжаем вчерашнюю практику")
        #expect(TextCard.kicker(part: nil, partsTotal: nil, continues: false) == "Чтение")
    }

    @Test("Содержательное название практики сохраняется, служебное и повтор дня — нет")
    func displayTitle() {
        #expect(TextCard.displayTitle(title: "Как проявляется тревога", code: "T1",
                                      dayTitle: "Как у меня проявляется тревога") == "Как проявляется тревога")
        #expect(TextCard.displayTitle(title: "Как проявляется тревога", code: "T1",
                                      dayTitle: " как проявляется ТРЕВОГА ") == nil)
        #expect(TextCard.displayTitle(title: "Текстовая практика 1", code: "T1", dayTitle: nil) == nil)
        #expect(TextCard.displayTitle(title: "T1", code: "T1", dayTitle: nil) == nil)
        #expect(TextCard.displayTitle(title: "  ", code: "T1", dayTitle: nil) == nil)
        #expect(TextCard.displayTitle(title: nil, code: "T1", dayTitle: nil) == nil)
    }

    @Test("Шаг задания: пустой заголовок не рисуется, VoiceOver читает «Шаг N» и текст по порядку")
    func stepLabels() {
        #expect(TaskStepsCard.cleanTitle("  ") == nil)
        #expect(TaskStepsCard.cleanTitle(nil) == nil)
        #expect(TaskStepsCard.cleanTitle(" Вспомните случай ") == "Вспомните случай")

        let withTitle = TaskStepItem(title: "Вспомните случай", text: "Что тогда происходило?")
        #expect(TaskStepsCard.spokenLabel(index: 0, step: withTitle)
                == "Шаг 1. Вспомните случай Что тогда происходило?")
        let noTitle = TaskStepItem(title: nil, text: "Назовите одно сходство.")
        #expect(TaskStepsCard.spokenLabel(index: 1, step: noTitle) == "Шаг 2. Назовите одно сходство.")
    }
}
