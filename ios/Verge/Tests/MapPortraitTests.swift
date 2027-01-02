import Foundation
import Testing
@testable import Verge

@MainActor
@Suite("Карта жизни · помощник и рисунок")
struct MapPortraitTests {
    private func temporary(_ root: URL) -> LifeMapFile {
        LifeMapFile(userID: 14, server: "test", root: root)
    }

    @Test("Прежняя карта без полей ИИ по-прежнему читается")
    func oldVersion() throws {
        var b = LifeMapBook(guide: try .load())
        b.drafts[1] = .init(words: "Один ответ")
        b.commit(1, kind: .words)
        b.drafts[2] = .init(words: "Черновик")
        let data = try JSONEncoder().encode(b)
        #expect(!String(decoding: data, as: UTF8.self).contains("\"reading\""))
        let decoded = try JSONDecoder().decode(LifeMapBook.self, from: data)
        #expect(decoded == b)
        #expect(!decoded.hasDrawing)
        #expect(decoded.portrait.allSatisfy { $0.state == .blank })
    }

    @Test("Без разрешения, при пропуске и при «не знаю» нет запросов")
    func optIn() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let api = MockAPI()
        api.mapProvider = "openai"
        let map = try LifeMapSession(file: temporary(root), api: api)
        map.start(at: 1)
        map.book.drafts[1] = .init(words: "Мои слова")
        let request = map.send(1)
        #expect(request == nil)
        map.submit(1, kind: .words)
        map.enable(.init(provider: "openai"))
        map.submit(2, kind: .unknown)
        map.submit(3, kind: .skipped)
        #expect(api.mapTurns.isEmpty)
        #expect(map.book.history(1).last?.reading == nil)
    }

    @Test("Уточнение отделено от первого ответа. Сигналы остаются только в файле")
    func reflection() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let api = MockAPI()
        api.mapProvider = "openai"
        let probe = "Что значит «нормально»?"
        api.mapReply = { turn in
            if turn.detail == nil { return .init(action: .clarify, followUp: probe) }
            return .init(action: .map, signals: [
                .init(area: "work", tone: .resource), .init(area: "work", tone: .strain),
                .init(area: "theme", tone: .resource), .init(area: "forbidden", tone: .strain)])
        }
        let file = temporary(root)
        let map = try LifeMapSession(file: file, api: api)
        map.start(at: 1)
        map.book.drafts[1] = .init(words: "Только локально")
        map.submit(1, kind: .words)
        map.enable(await map.availableAssistant())
        map.book.drafts[2] = .init(words: "Нормально")
        let first = map.send(2)
        let duplicate = map.send(2)
        #expect(duplicate == nil)
        await first?.value
        #expect(map.book.drafts[2]?.followUp == probe)
        #expect(map.book.history(2).isEmpty)
        map.book.drafts[2]?.detail = "Люблю работу, но тревожусь из-за сроков."
        await map.send(2)?.value
        #expect(api.mapTurns.count == 2)
        #expect(api.mapTurns.allSatisfy { $0.consent && $0.answer == "Нормально" })
        #expect(api.mapTurns.last?.followUp == probe)
        let restored = try LifeMapSession(file: file, api: api)
        #expect(restored.assistant == nil)
        let b = restored.book
        #expect(b.history(2).first?.words == "Нормально")
        #expect(b.history(2).first?.clarification == "Люблю работу, но тревожусь из-за сроков.")
        #expect(b.history(2).first?.reading?.signals.count == 3)
        #expect(b.portrait.first { $0.id == "work" }?.state == .mixed)
        #expect(b.innerPortrait.first?.state == .resource)
        #expect(b.export?.contains(probe) == true)
        #expect(b.export?.contains("strain") == false)
        #expect(b.export?.contains("openai") == false)
        restored.book.beginRepeat([2])
        #expect(!restored.book.hasDrawing)
        #expect(restored.book.innerPortrait.first?.state == .blank)
        restored.book.endRepeat()
        var a = try #require(restored.book.history(2).first)
        a.correction = "Речь шла о друзьях."
        restored.book.updateNotes(a)
        #expect(!restored.book.hasDrawing)
    }

    @Test("Ручная отметка приоритетнее. Можно удалить только подсказки")
    func overrides() throws {
        var b = LifeMapBook(guide: try .load())
        b.drafts[2] = .init(words: "Мне тяжело на работе")
        b.commit(2, kind: .words, reading: .init(provider: "openai", signals: [.init(area: "work", tone: .strain)]))
        #expect(b.portrait.first { $0.id == "work" }?.state == .strain)
        var mark = LifeMapMark("work")
        mark.satisfaction = .content
        b.marks.append(mark)
        #expect(b.portrait.first { $0.id == "work" }?.state == .resource)
        mark.concern = .anxious
        b.marks.append(mark)
        b.clearReadings()
        #expect(b.portrait.first { $0.id == "work" }?.state == .mixed)
        #expect(b.history(2).first?.reading == nil)
        #expect(b.history(2).first?.words == "Мне тяжело на работе")
    }

    @Test("Обрыв связи и отмена сохраняют черновик. Фоновые ответы не меняют карту")
    func cancel() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let api = MockAPI()
        api.mapProvider = "openai"
        let map = try LifeMapSession(file: temporary(root), api: api)
        map.start(at: 1)
        map.enable(await map.availableAssistant())
        map.book.drafts[1] = .init(words: "Черновик")
        api.errorToThrow = .offline
        await map.send(1)?.value
        #expect(map.issue != nil)
        #expect(map.book.history(1).isEmpty)
        api.errorToThrow = nil
        api.mapReply = { _ in .init(action: .map, signals: [.init(area: "work", tone: .strain)]) }
        let task = map.send(1)
        map.home(.questions)
        await task?.value
        #expect(!map.analyzing && !map.book.hasDrawing)
        #expect(map.book.drafts[1]?.words == "Черновик")
    }
}
