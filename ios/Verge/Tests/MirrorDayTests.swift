import Foundation
import Testing
@testable import Verge

@MainActor @Suite("Зеркало · одна ситуация в день")
struct MirrorDayTests {
    @Test("До первого хода лимита нет. После хода другой режим и другой профиль не могут начать заново")
    func oneGame() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let game = MirrorDay(folder: url)
        let unopened = try #require(game.ticket(for: "guest"))
        let ticket = try #require(game.ticket(for: "test"))
        #expect(game.current == nil)
        try game.save(ticket, kind: .web, snapshot: "Мысль")
        #expect(game.ticket(for: "guest") == nil)
        #expect(throws: MirrorDay.Issue.self) { try game.save(unopened, kind: .classic, snapshot: "1") }
        #expect(throws: MirrorDay.Issue.self) { try game.save(ticket, kind: .classic, snapshot: "1") }
        let reopened = MirrorDay(folder: url)
        let same = try #require(reopened.ticket(for: "test"))
        #expect(same.id == ticket.id && same.snapshot == "Мысль")
        try reopened.save(same, kind: .web, snapshot: nil)
        #expect(throws: MirrorDay.Issue.self) { try reopened.save(ticket, kind: .web, snapshot: "2") }
        let spent = MirrorDay(folder: url)
        #expect(spent.ticket(for: "test") == nil && spent.current?.snapshot == nil)
    }

    @Test("В полночь по местному времени появляется новая партия. Запоздавший ответ вчерашней её не меняет")
    func midnight() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 7200))
        var time = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59)))
        let game = MirrorDay(folder: url, calendar: calendar, clock: { time })
        let ticket = try #require(game.ticket(for: "test"))
        try game.save(ticket, kind: .classic, snapshot: "1")
        time.addTimeInterval(59)
        game.refresh()
        #expect(game.ticket(for: "test")?.id == ticket.id)
        time.addTimeInterval(1)
        game.refresh()
        let tomorrow = try #require(game.ticket(for: "test"))
        #expect(tomorrow.id != ticket.id && game.current == nil)
        #expect(throws: MirrorDay.Issue.self) { try game.save(ticket, kind: .classic, snapshot: nil) }
        try game.save(tomorrow, kind: .web, snapshot: "новая")
    }

    @Test("Классическая партия после паузы сохраняет вопрос, направление и число перебросов")
    func resumeClassic() throws {
        let deck = try ZerkaloDeck.load()
        var original = ZerkaloSession(deck: deck)
        original.roll()
        original.advance()
        original.roll()
        original.reroll()
        var other = ZerkaloSession(deck: deck)
        try other.restore(original.snapshot())
        #expect(other.card == original.card && other.directionIndex == 1)
        #expect(other.rerollsLeft == 1 && other.phase == .card)
        other.goToAction()
        try original.restore(other.snapshot())
        #expect(original.phase == .action)
    }
}
