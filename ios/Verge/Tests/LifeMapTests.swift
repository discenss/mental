import Foundation
import Testing
@testable import Verge

@Suite("Карта жизни")
struct LifeMapTests {
    @Test("Пять разделов, постоянные номера и полный каталог")
    func guide() throws {
        let guide = try LifeMapGuide.load()
        #expect(guide.version == 1)
        #expect(guide.questions.map(\.number) == Array(1...20))
        #expect(Dictionary(grouping: guide.questions, by: \.section).values.allSatisfy { $0.count == 4 })
        #expect(guide.areas.count == 10)
        #expect(guide.questions[15].text == "Как ты понимаешь, что для тебя ссора закончилась?")
        #expect(guide.questions.allSatisfy { $0.text != $0.simple && !$0.probe.isEmpty })
        #expect(Set(guide.goals.map(\.code)) == Set("ANX BURN REAL BOUND PARA RIGHT SELF PROCR VOPREKI LIFE".split(separator: " ").map(String.init)))
    }

    @Test("Нельзя принять пустой ответ или молча заменить текст пропуском")
    func answerStates() throws {
        var b = LifeMapBook(guide: try .load())
        #expect(b.commit(1, kind: .words) == nil)
        #expect(b.commit(1, kind: .unknown)?.kind == .unknown)
        #expect(b.commit(2, kind: .skipped)?.kind == .skipped)
        #expect(b.next == 3 && b.answeredCount == 0)
        b.drafts[3] = .init(words: " Фраза\nкак есть. ", simple: true)
        #expect(b.commit(3, kind: .skipped) == nil)
        let saved = b.commit(3, kind: .words)
        var answer = try #require(saved)
        answer.correction = "Моя поправка"
        answer.example = "Случай из жизни"
        answer.clarification = "Уточнение"
        b.updateNotes(answer)
        #expect(b.answeredCount == 1)
        #expect(b.history(3).last?.words == " Фраза\nкак есть. ")
        #expect(b.drafts[3] == nil)
        let export = try #require(b.export)
        for item in [answer.question.text, answer.question.simple, answer.words, answer.correction,
                     answer.question.probe, answer.clarification, answer.example, "Пропущено", "Пока не знаю"] {
            #expect(export.contains(item))
        }
        #expect(!b.guide.cleanText.contains("Моя поправка"))
        #expect(!b.guide.cleanText.contains(answer.words))
    }

    @Test("Скрытие действует для списка, рекомендаций, подробностей и выгрузки")
    func repeatRound() throws {
        var b = LifeMapBook(guide: try .load())
        for n in 1...20 {
            b.drafts[n] = .init(words: "Раньше \(n)")
            b.commit(n, kind: .words, now: Date(timeIntervalSince1970: 10))
        }
        #expect(b.next == nil)
        let before = try #require(b.history(16).last)
        b.beginRepeat([16, 99, 1])
        #expect(b.pending == [1,16])
        #expect(b.export == nil)
        #expect(b.context(.answer(before.id)) == nil)
        #expect(b.highlights.count == 18)
        #expect(b.history(1).isEmpty && b.history(16).isEmpty)
        b.commit(1, kind: .skipped)
        #expect(b.history(1).isEmpty)
        #expect(b.next == 16)
        b.drafts[16] = .init(words: "Сейчас иначе")
        b.commit(16, kind: .words)
        #expect(b.history(16).map(\.words) == ["Раньше 16", "Сейчас иначе"])
        #expect(b.history(1).isEmpty)
        #expect(b.isRepeating && b.next == 1)
        b.endRepeat()
        #expect(b.history(1).count == 2)
        #expect(b.history(2).count == 1)
        #expect(b.answeredCount == 20)
        b.beginRepeat(Set(b.numbers))
        #expect(b.pending.count == 20 && b.highlights.isEmpty)
    }

    @Test("Удовлетворённость и тревога независимы. Цель выбирает человек")
    func focus() throws {
        var b = LifeMapBook(guide: try .load())
        var work = LifeMapMark("work")
        work.satisfaction = .content
        work.concern = .anxious
        work.note = "Мне нравится работа. Тревожусь о сроках."
        b.marks.append(work)
        #expect(b.latestMark("work")?.summary == "Устраивает · Тревожно")
        #expect(b.latestMark("money") == nil)
        #expect(b.summary.map { $0.0 } == ["Устраивает", "Тревожно"])
        #expect(b.summary.map { $0.1 } == ["Работа и учёба", "Работа и учёба"])
        #expect(b.suggestedGoals(for: .area("work")).map(\.code) == ["ANX", "BURN", "BOUND", "PROCR"])
        #expect(b.suggestedGoals(for: .area("money")).isEmpty)
        b.drafts[16] = .init(words: "Тревога не мешает.")
        let saved = b.commit(16, kind: .words)
        let answer = try #require(saved)
        #expect(b.suggestedGoals(for: .answer(answer.id)).map(\.code) == ["PARA","BOUND","VOPREKI"])
        #expect(b.export?.contains(work.note) == true)
    }

    @Test("На диске сохраняются черновик, версия, история и очередь для одного аккаунта")
    @MainActor func persistence() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = LifeMapFile(userID: 11, server: "local", root: root)
        let api = MockAPI()
        let map = try LifeMapSession(file: file, api: api)
        #expect(!map.book.started)
        map.start(at: 1)
        map.book.drafts[1] = .init(words: "Первый")
        map.submit(1, kind: .words)
        map.book.beginRepeat([1])
        map.book.drafts[1] = .init(words: "Черновик", simple: true)
        map.home(.questions)
        #expect(!map.saveFailed)
        let restored = try LifeMapSession(file: file, api: api)
        #expect(restored.book == map.book)
        #expect(restored.book.history(1).isEmpty)
        #expect(try !LifeMapFile(userID: 12, server: "local", root: root).read().started)
        #expect(try !LifeMapFile(userID: 11, server: "other", root: root).read().started)
        restored.submit(1, kind: .words)
        #expect(restored.book.history(1).count == 2)
        #expect(restored.path == [.history(1, then: nil)])
        restored.delete()
        restored.flush()
        #expect(try !file.read().started)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
        #expect(api.submitIntakeCallCount == 0)
    }

    @Test("Ошибку чтения нельзя принять за пустую карту и перезаписать данные")
    func corruptStorage() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = LifeMapFile(userID: 10, server: "local", root: root)
        try file.write(LifeMapBook(guide: .load()))
        let invalid = Data("unreadable".utf8)
        try invalid.write(to: file.url)
        #expect(throws: (any Error).self) { try file.read() }
        #expect(try Data(contentsOf: file.url) == invalid)
    }

    @Test("Без сети доступна карта. Запрос записи возможен только для кода из каталога")
    @MainActor func catalog() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let api = MockAPI()
        let file = LifeMapFile(userID: 1, server: "local", root: root)
        let map = try LifeMapSession(file: file, api: api)
        api.errorToThrow = .offline
        map.start(at: 1)
        map.submit(1, kind: .unknown)
        await map.loadModules()
        #expect(map.modules == nil && map.networkMessage != nil)
        #expect(map.book.next == 2)
        api.errorToThrow = nil
        await map.loadModules()
        #expect(map.networkMessage == nil)
        #expect(await !map.enroll("BOUND21"))
        api.errorToThrow = .invalidState("active")
        #expect(await !map.enroll("BOUND"))
        #expect(map.networkMessage?.contains("уже идёт") == true)
        api.errorToThrow = nil
        #expect(await map.enroll("BOUND"))
        #expect(api.submitIntakeCallCount == 0)
    }
}

@Test("Вёрстка сохраняет исходный текст всех вопросов карты")
func questionPresentation() throws {
    let guide = try LifeMapGuide.load()
    for q in guide.questions {
        let pair = q.presentation
        #expect([pair.lead, pair.focus].compactMap { $0 }.joined(separator: " ") == q.text)
        #expect(pair.focus.hasSuffix("?"))
    }
    #expect(guide.questions.first?.presentation.focus == "Ради какого момента ты бы его повторил?")
    #expect(guide.questions[1].presentation.lead == nil)
}

@Suite("Карта жизни · порядок вопросов")
struct LifeMapSequenceTests {
    @Test("В старой карте после 01, 02, 01, 03 и пустого черновика 01 идёт 04")
    @MainActor func legacyResume() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = LifeMapFile(userID: 17, server: "test", root: root)
        var b = LifeMapBook(guide: try .load())
        b.started = true
        for n in [1, 2, 1, 3] {
            if n == 1 && !b.history(1).isEmpty { b.beginRepeat([1]) }
            b.drafts[n] = .init(words: "Запись №\(b.answers.count + 1)")
            b.commit(n, kind: .words)
        }
        b.drafts[1] = .init()
        #expect(b.next == 4)
        try file.write(b)
        let restored = try LifeMapSession(file: file, api: MockAPI())
        #expect(restored.book.answers == b.answers)
        #expect(restored.book.history(1).count == 2)
        #expect(restored.book.next == 4)
        #expect(restored.book.drafts[1] == nil)
    }

    @Test("Старый номер не возвращается из запоздалого черновика")
    func delayedWrite() throws {
        var b = LifeMapBook(guide: try .load())
        b.drafts[1] = .init(words: "Парк")
        b.commit(1, kind: .words)
        b.drafts[1] = .init(words: "Поздняя запись")
        b.commit(2, kind: .unknown)
        #expect(b.next == 3)
        #expect(b.commit(1, kind: .words) == nil)
        #expect(b.history(1).count == 1)
        b.drafts[9] = .init(words: "Осознанно начал с девятого")
        #expect(b.next == 9)
        b.commit(9, kind: .words)
        #expect(b.next == 3)
        for n in 3...20 where n != 9 { b.commit(n, kind: .skipped) }
        #expect(b.next == nil)
    }
}

extension LifeMapSequenceTests {
    @MainActor @Test("После сохранения сообщения из старого поля не меняют вопрос или ответ")
    func fieldLifecycle() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = LifeMapFile(userID: 27, server: "test", root: root)
        let map = try LifeMapSession(file: file, api: MockAPI())
        map.start(at: 1)
        map.editWords(" ", at: 1, followUp: nil)
        #expect(map.book.drafts.isEmpty)
        for n in 1...3 {
            map.editWords("Ответ \(n)", at: n, followUp: nil)
            map.submit(n, kind: .words)
            map.editWords("", at: n, followUp: nil)
            map.editWords("Текст закрытого поля", at: n, followUp: nil)
            map.submit(n, kind: .skipped)
            #expect(map.path == [.question(n + 1)])
            #expect(map.book.drafts[n] == nil)
        }
        map.home(.questions)
        let next = try LifeMapSession(file: file, api: MockAPI())
        #expect(next.book.next == 4)
        #expect(next.book.answers.map(\.question.number) == [1, 2, 3])
        next.book.beginRepeat([1])
        next.start(at: 1)
        next.editWords("Ответ при повторе", at: 1, followUp: nil)
        next.submit(1, kind: .words)
        #expect(next.book.history(1).map(\.words) == ["Ответ 1", "Ответ при повторе"])
        #expect(next.book.next == 4)
    }
}
