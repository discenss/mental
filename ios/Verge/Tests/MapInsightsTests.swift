import Testing
import Foundation
@testable import Verge

@Suite("Карта жизни · связи и выбор программы")
@MainActor struct MapInsightsTests {
    private func record(_ texts: [Int: String]) throws -> LifeMapBook {
        var b = LifeMapBook(guide: try .load())
        b.started = true
        for n in texts.keys.sorted() {
            b.drafts[n] = .init(words: texts[n]!)
            b.commit(n, kind: .words)
        }
        return b
    }

    @Test("Два разных содержания при тех же номерах дают разные темы. Одна оценка не выбирает маршрут")
    func dependsOnWords() throws {
        var b = try record([4:"На работе сижу до ночи, пока не закончу всё.", 6:"Я ругаю себя за ошибку."])
        var work = LifeMapMark("work")
        work.concern = .anxious
        work.satisfaction = .content
        b.marks.append(work)
        let link = try #require(b.insights.suggestion)
        #expect(link.sources.map(\.id) == [4, 6])
        #expect(link.topic?.code == "demands")
        #expect(link.goal?.code == "BURN")
        #expect(link.marks.first == work)
        #expect(b.context(.insight)?.words.contains("пока не закончу") == true)
        #expect(b.portrait.first { $0.id == "work" }?.state == .mixed)
        b.decide(link, false)
        #expect(b.insights.suggestion == nil)
        b.decide(link, true)
        #expect(b.insights.suggestion?.goal?.code == "BURN")
        var other = try record([4:"На работе боюсь разочаровать коллег.", 6:"Мне трудно сказать нет."])
        other.marks.append(work)
        #expect(other.insights.suggestion?.goal?.code == "BOUND")
        let first = try #require(other.history(4).last)
        var corrected = first
        corrected.correction = "Мне нравится моя работа."
        other.updateNotes(corrected)
        #expect(other.insights.suggestion == nil)
        #expect(other.insights.visible.contains { $0.tone == .resource })
        #expect(other.history(4).first?.words == first.words)
    }

    @Test("Простое упоминание и отрицание не создают оценки. Сравнение ждёт подтверждения")
    func noGuess() throws {
        var b = try record([6:"Я не ругаю себя.", 7:"Обсудим, что случилось.", 9:"Работа.", 16:"Работа."])
        #expect(!b.insights.visible.contains { $0.topic?.code == "critic" })
        #expect(b.insights.suggestion == nil)
        #expect(b.portrait.allSatisfy { $0.state == .blank })
        let pair = try #require(b.insights.visible.first { $0.isComparison })
        #expect(pair.tone == nil)
        b.decide(pair, true)
        #expect(b.insights.suggestion?.goal?.code == "SELF")
        b.decide(pair, false)
        #expect(b.insights.suggestion == nil)
        #expect(!b.insights.visible.contains { $0.id == pair.id })
        b.decide(pair, nil)
        #expect(b.insights.visible.contains { $0.id == pair.id })
    }

    @Test("Повтор не раскрывает старые связи, не считает один вопрос дважды и не возвращает пропуски")
    func repeatScope() throws {
        var b = try record([4:"Нет сил.", 6:"Я ругаю себя.", 14:"Мне трудно попросить о помощи."])
        #expect(b.insights.suggestion != nil)
        b.beginRepeat([4])
        #expect(b.insights.findings.isEmpty)
        #expect(!b.canShowInsights)
        b.commit(4, kind: .skipped)
        b.endRepeat()
        #expect(b.reviewAnswers.map { $0.question.number } == [6, 14])
        #expect(b.insights.suggestion == nil)
        b.beginRepeat([6])
        b.drafts[6] = .init(words: "Я ругаю себя и сейчас.")
        b.commit(6, kind: .words)
        #expect(b.insights.findings.first { $0.topic?.code == "critic" }?.sources.count == 1)
    }

    @Test("Старая карта открывает итоги. Поправки, отклонение и исходники сохраняются раздельно")
    func persist() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = LifeMapFile(userID: 47, server: "test", root: root)
        var b = try record([4:"На работе боюсь разочаровать коллег.", 15:"Сложно отказать."])
        for n in b.numbers where b.history(n).isEmpty { b.commit(n, kind: .unknown) }
        let raw = try JSONEncoder().encode(b)
        #expect(!String(decoding: raw, as: UTF8.self).contains("\"decisions\""))
        try file.write(b)
        let map = try LifeMapSession(file: file, api: MockAPI())
        #expect(map.tab == .insights)
        let match = try #require(map.book.insights.suggestion)
        map.book.decide(match, false)
        map.flush()
        let saved = try file.read()
        #expect(saved.answers == b.answers)
        #expect(saved.insights.suggestion == nil)
        #expect(saved.export == b.export)
    }

    @Test("Право быть — смена роли. Просьбы о помощи и чужое мнение сами по себе не выбирают программу")
    func roleRequiresEvidence() throws {
        var b = try record([8: "Жду одобрения.", 10: "Боюсь разочаровать маму.",
                            13: "Мне трудно попросить помощи.", 14: "Мне сложно попросить о поддержке."])
        #expect(b.insights.suggestion == nil)
        let help = try #require(b.insights.visible.first { $0.topic?.code == "help" })
        b.decide(help, true)
        #expect(b.insights.suggestion == nil)
        #expect(b.insights.visible.first { $0.id == help.id }?.tone == .strain)
        #expect(!b.suggestedGoals(for: .observation(help.id)).contains { $0.code == "RIGHT" })
        #expect(!b.suggestedGoals(for: .answer(b.answers[0].id)).contains { $0.code == "RIGHT" })
        // A mislabeled model result cannot supply the missing change of role.
        b.review = .init(provider: "local", ids: b.reviewAnswers.map(\.id), references:
            b.reviewAnswers.map { .init(number: $0.question.number, part: 0, topic: "role",
                                        area: nil, offset: 0, length: $0.words.utf8.count) })
        #expect(!b.insights.visible.contains { $0.topic?.code == "role" })
        let roles = try record([8: "После увольнения спрашиваю себя, кто я теперь?", 17: "Устал быть сильным для всех."])
        #expect(roles.insights.suggestion?.goal?.code == "RIGHT")
        #expect(roles.suggestedGoals(for: .answer(roles.answers[0].id)).first?.code == "RIGHT")
        #expect(roles.insights.suggestion?.goal?.title.contains("прежняя роль") == true)
    }

    @Test("Все десять программ достижимы, в том числе из старого опроса")
    func catalogCoverage() throws {
        for (a, b, expected) in [
            ("Мне тревожно.", "Боюсь неизвестности.", "ANX"),
            ("Нет сил.", "Не могу отдохнуть.", "BURN"),
            ("Потерял интерес.", "Ничего не радует.", "REAL"),
            ("Не умею отказывать.", "Мне трудно сказать нет.", "BOUND"),
            ("Ругаемся с женой.", "Мы с женой ссоримся.", "PARA"),
            ("Кто я теперь?", "Хочу выйти из роли спасателя.", "RIGHT"),
            ("Я ругаю себя.", "Я виню себя.", "SELF"),
            ("Трудно начать.", "Важное откладываю на потом.", "PROCR"),
            ("Снова срываюсь.", "Всё повторяется.", "VOPREKI"),
            ("Не знаю чего хочу.", "Живу чужой жизнью.", "LIFE")
        ] {
            let map = try record([1: a, 19: b])
            #expect(map.insights.suggestion?.goal?.code == expected)
        }
    }

    @Test("Оба цвета имеют свои источники. Скрытая связь и повтор не оставляют старые номера")
    func explainColor() throws {
        var b = try record([1: "Мне нравится читать.", 4: "Нет сил."])
        let item = try #require(b.personalItems(b.insights).first)
        #expect(item.state == .mixed)
        #expect(item.evidence[.strain] == [4])
        #expect(item.evidence[.resource] == [1])
        let load = try #require(b.insights.visible.first { $0.topic?.code == "load" })
        b.decide(load, false)
        #expect(b.personalItems(b.insights).first?.state == .resource)
        b.beginRepeat([1])
        #expect(b.personalItems(b.insights).first?.evidence.isEmpty == true)
        b.endRepeat()
        var work = LifeMapMark("work")
        work.satisfaction = .content
        work.concern = .anxious
        b.marks.append(work)
        let selected = try #require(b.portrait.first { $0.id == "work" })
        #expect(selected.state == .mixed && selected.evidence.isEmpty && !selected.fromAI)
    }

    @Test("Общий разбор требует отдельного согласия и сохраняет только валидные ссылки")
    func modelReview() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let api = MockAPI()
        api.mapProvider = "openai"
        let model = MapAssistant(provider: "openai")
        let file = LifeMapFile(userID: 23, server: "test", root: root)
        let map = try LifeMapSession(file: file, api: api)
        map.book = try record([2:"Старые слова", 10:"🕯 жду похвалы"])
        var revised = try #require(map.book.history(2).last)
        revised.correction = "Ищу одобрения"
        map.book.updateNotes(revised)
        map.book.commit(3, kind: .unknown)
        map.book.drafts[12] = .init(words: "Черновик")
        let before = map.book.export
        api.replyToReview = { _ in
            .init(references: [
                .init(number:2, part:0, topic:"approval", area:nil, offset:0, length: "Ищу одобрения".utf8.count),
                .init(number:10, part:0, topic:"approval", area:nil, offset:"🕯 ".utf8.count, length:"жду похвалы".utf8.count),
                .init(number:3, part:0, topic:"load", area:nil, offset:0, length:3),
                .init(number:10, part:0, topic:"load", area:nil, offset:1, length:14),
                .init(number:10, part:0, topic:"load", area:nil, offset:Int.max, length:Int.max)
            ])
        }
        map.enable(model)
        _ = await map.reviewSavedAnswers(with: model, consent: false)
        #expect(api.reviews.isEmpty)
        _ = await map.reviewSavedAnswers(with: model, consent: true)
        #expect(api.reviews.count == 1)
        #expect(api.reviews[0].entries.flatMap(\.parts) == ["Ищу одобрения", "🕯 жду похвалы"])
        #expect(map.book.review?.references.count == 2)
        let loaded = try file.read()
        #expect(loaded.insights.suggestion == nil)
        let approval = try #require(loaded.insights.visible.first { $0.topic?.code == "approval" })
        #expect(approval.sources.last?.excerpt == "жду похвалы")
        #expect(loaded.export == before)
        var removed = loaded
        removed.clearReadings()
        #expect(removed.review == nil)
        #expect(removed.answers == loaded.answers)
        revised.correction = "Выбираю время"
        map.book.updateNotes(revised)
        #expect(map.book.currentReview == nil)
        #expect(map.book.insights.suggestion == nil)
    }
}
