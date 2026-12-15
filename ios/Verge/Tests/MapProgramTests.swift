import Foundation
import Testing
@testable import Verge

@Suite("Старт программы и сравнение карты") @MainActor
struct MapProgramTests {
    private func enrollment(_ code: String = "SELF", id: Int = 81, day: Int = 1) -> EnrollmentSummary {
        .init(enrollmentId: id, module: code, name: code, status: .active, week: 1, day: day, mode: "normal")
    }

    private func file() -> LifeMapFile {
        LifeMapFile(userID: 3, server: "test", root: URL.temporaryDirectory.appending(path: UUID().uuidString))
    }

    private func answer(_ n: Int, _ text: String, in book: inout LifeMapBook) {
        book.drafts[n] = .init(words: text)
        #expect(book.commit(n, kind: .words) != nil)
    }

    @Test("Короткий старт не повторяет вопросы при последующем полном заполнении, все программы доступны")
    func start() throws {
        let guide = try LifeMapGuide.load()
        #expect(Set(MapProgramLog.focus.keys) == Set(guide.goals.map(\.code)))
        for goal in guide.goals {
            var book = LifeMapBook(guide: guide)
            book.captureStart(enrollment(goal.code))
            book.startRound(81, entry: true)
            let run = try #require(book.round)
            #expect(run.remaining.count == 3 && run.total == 3 && run.position == 1)
            for n in run.remaining {
                #expect(book.next == n)
                answer(n, "В начале \(n)", in: &book)
            }
            #expect(book.round == nil && book.answeredCount == 3)
            #expect(book.programs?[81]?.before.count == 3)
            #expect(!run.remaining.contains(book.next ?? 0))
            book.startRound(81, entry: true)
            #expect(book.round == nil)
        }
    }

    @Test("Старая карта не запускает три вопроса, повтор не читает записи вперёд, дата старта фиксирована")
    func pinned() throws {
        let file = file()
        var book = LifeMapBook(guide: try .load())
        for n in 1...20 { answer(n, "Мои слова \(n)", in: &book) }
        try file.write(book)
        book = try file.read()
        book.captureStart(enrollment())
        book.startRound(81, entry: true)
        #expect(book.round == nil)
        let baseline = try #require(book.programs?[81])
        #expect(baseline.before.count == 20)
        book.beginRepeat([6])
        answer(6, "Другой ответ в середине программы", in: &book)
        book.captureStart(enrollment())
        #expect(book.programs?[81] == baseline)
        book.programs?[81]?.completed = true
        book.startRound(81, entry: false)
        let run = try #require(book.round)
        #expect(run.remaining == [6, 5, 7])
        #expect(book.history(6).isEmpty && book.export == nil)
        answer(6, "Сейчас", in: &book)
        try file.write(book)
        book = try file.read()
        #expect(book.next == 5 && book.history(5).isEmpty)
        book.commit(5, kind: .skipped)
        answer(7, "Новый ответ", in: &book)
        let log = try #require(book.programs?[81])
        #expect(book.pairs(log).isEmpty && book.history(5).isEmpty)
        book.endRepeat()
        let pairs = book.pairs(log)
        #expect(pairs.count == 2 && pairs.first?.old.words == "Мои слова 6" && pairs.first?.new.words == "Сейчас")
        book.captureStart(enrollment(id: 82))
        #expect(book.programs?[82]?.before != baseline.before)
        #expect(book.pairs(log).first?.old.words == "Мои слова 6")
    }

    @Test("Пустую или позднюю стартовую точку не подменяем выдуманным сравнением")
    func noFakeBaseline() throws {
        var b = LifeMapBook(guide: try .load())
        b.captureStart(enrollment(day: 3))
        #expect(b.programs == nil)
        b.captureStart(enrollment())
        b.programs?[81]?.completed = true
        b.startRound(81, entry: false)
        #expect(b.round == nil)
        #expect(!b.isRepeating)
    }

    @Test("Только с согласия и только начальные ответы, уточнение привязано к словам человека")
    func assistantSelection() async throws {
        let mock = MockAPI()
        let map = try LifeMapSession(file: file(), api: mock)
        var book = map.book
        for n in 1...20 { answer(n, "Ответ номер \(n)", in: &book) }
        book.captureStart(enrollment())
        book.programs?[81]?.completed = true
        let log = try #require(book.programs?[81])
        book.beginRepeat([11])
        answer(11, "Секрет нового ответа", in: &book)
        book.addPractice(.init(id: "one", title: "Программа", date: .now,
                              lines: [.init(question: "Сегодня", words: "Личная практика")]), consent: true)
        map.book = book
        mock.mapProvider = "openai"
        let provider = MapAssistant(provider: "openai")
        let none = await map.selectForRepeat(log, provider: provider, consent: false)
        #expect(none == nil && mock.reviews.isEmpty)
        mock.replyToReview = { _ in
            .init(references: [11,12,13,14,15,16].map {
                .init(number: $0, part: 0, topic: "critic", area: "self", offset: 0,
                      length: "Ответ номер \($0)".utf8.count)
            })
        }
        let selected = await map.selectForRepeat(log, provider: provider, consent: true)
        // 11 and 13 also match SELF in the guide, so precede the other model references.
        #expect(selected == [11, 13, 12, 14, 15])
        #expect(mock.reviews.count == 1)
        #expect(mock.reviews.first?.entries.flatMap(\.parts) == (1...20).map { "Ответ номер \($0)" })
        #expect(map.book == book)
    }

    @Test("Ответы практики попадают в карту только после успешного закрытия и по явному выбору")
    func privacy() async throws {
        for mode in 0...3 {
            let mock = MockAPI(), file = file()
            mock.enrollmentsResult = [enrollment()]
            mock.dayResponse = try JSONDecoder().decode(DayResponse.self, from: Data(MockAPI.eveningDayJSON.utf8))
            let vm = TodayViewModel(api: mock, mapFile: file)
            await vm.refresh()
            vm.reflections = ["", "Я ругаю себя.", ""]
            if mode == 2 { mock.errorToThrow = .offline }
            if mode == 3 { mock.closeDayResult = .init(status: .active, week: 1, day: 2, alreadyClosed: true) }
            _ = await vm.closeDay(includeInMap: mode != 0)
            let copy = try file.read()
            if mode == 1 {
                #expect(copy.practices?.first?.lines.first?.words == "Я ругаю себя.")
                #expect(copy.practices?.first?.lines.count == 1)
                #expect(copy.started && copy.answers.isEmpty && copy.marks.isEmpty)
            } else { #expect(copy.practices == nil) }
        }
    }

    @Test("Только слова человека влияют на рисунок. Отметка важнее подсказки из упражнения")
    func practiceEvidence() throws {
        var b = LifeMapBook(guide: try .load())
        let note = MapPractice(id: "9-1-1", title: "Работа", date: .now, lines: [
            .init(question: "Работаю до ночи", words: "Ясно."),
            .init(question: "Что сегодня?", words: "На работе нет сил.")])
        b.addPractice(note, consent: false)
        #expect(!b.hasDrawing)
        b.addPractice(note, consent: true)
        b.addPractice(note, consent: true)
        #expect(b.hasDrawing && b.practices?.count == 1)
        let item = try #require(b.portrait.first { $0.id == "work" })
        #expect(item.state == .strain && item.practice == note.id)
        var mark = LifeMapMark("work")
        mark.satisfaction = .content
        b.marks.append(mark)
        #expect(b.portrait.first { $0.id == "work" }?.state == .resource)
        b.practices = nil
        #expect(b.portrait.first { $0.id == "work" }?.state == .resource)
    }

    @Test("Короткий подбор не принимает неподтверждённую роль или ссылку на предложенный приложением текст")
    func groundedMatch() {
        let words = MapReviewEntry(number: 2, parts: ["Боюсь огорчить друга"])
        let refs = [MapReference(number: 1, part: 0, topic: "critic", area: nil, offset: 0, length: 10),
                    MapReference(number: 2, part: 0, topic: "role", area: nil, offset: 0, length: words.parts[0].utf8.count)]
        #expect(QuickMatch.suggested(refs, words: words) == nil)
        let explicit = MapReviewEntry(number: 2, parts: ["Мне трудно сказать нет."])
        #expect(QuickMatch.suggested([], words: explicit) == "BOUND")
        let mixed = MapReviewEntry(number: 2, parts: ["Мне трудно сказать нет.", "Нет сил."])
        #expect(QuickMatch.suggested([], words: mixed) == nil)
    }
}
