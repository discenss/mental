import SwiftUI

@MainActor @Observable
final class LifeMapSession {
    enum Screen: Hashable {
        case question(Int)
        case changes(Int)
        case history(Int, then: Int?)
        case area(String)
        case repeatQuestions
        case pickFocus
        case goals(LifeMapBook.Focus)
        case suggestion(LifeMapBook.Focus, String)
        case catalog
        case module(String)
    }
    enum Tab { case portrait, areas, questions, insights }

    var path: [Screen] = []
    var tab: Tab = .areas
    var book: LifeMapBook {
        didSet {
            dirty = true
            delayedWrite?.cancel()
            delayedWrite = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                self?.flush()
            }
        }
    }
    private let file: LifeMapFile
    private let api: RidgeAPIProtocol
    private var dirty = false
    @ObservationIgnored private var delayedWrite: Task<Void, Never>?
    private(set) var saveFailed = false

    private(set) var modules: [ModuleSummary]?
    private(set) var busy = false
    private(set) var networkMessage: String?

    init(file: LifeMapFile, api: RidgeAPIProtocol) throws {
        self.file = file
        self.api = api
        book = try file.read()
        if book.next == nil && book.canShowInsights { tab = .insights; return }
        if book.hasDrawing { tab = .portrait }
        if book.started && (book.isRepeating || !book.drafts.isEmpty ||
                            (book.next != nil && !book.hasDrawing)) { tab = .questions }
    }

    func flush() {
        guard dirty else { return }
        do {
            try file.write(book)
            saveFailed = false
            dirty = false
        } catch {
            saveFailed = true
        }
    }

    func delete() {
        enable(nil)
        do {
            try file.erase()
            book = LifeMapBook(guide: book.guide)
            delayedWrite?.cancel()
            dirty = false
            saveFailed = false
            path = []
            tab = .areas
        } catch { saveFailed = true }
    }

    func home(_ tab: Tab) {
        cancelReflection()
        self.tab = tab
        path = []
        flush()
    }

    func start(at number: Int? = nil) {
        book.started = true
        if let number {
            tab = .questions
            path = [.question(number)]
        } else {
            tab = .areas
        }
        flush()
    }

    func editWords(_ value: String, at number: Int, followUp: String?) {
        guard path.last == .question(number), book.canAnswer(number),
              book.drafts[number]?.followUp == followUp, !analyzing else { return }
        var draft = book.drafts[number] ?? .init()
        if followUp == nil { draft.words = value }
        else { draft.detail = value }
        let updated: LifeMapBook.Draft? = draft.isEmpty ? nil : draft
        if updated != book.drafts[number] { book.drafts[number] = updated }
    }

    func submit(_ number: Int, kind: LifeMapAnswer.Kind, openDetail: Bool = false,
                reading: MapReading? = nil) {
        guard path.isEmpty || path.last == .question(number) else { return }
        cancelReflection()
        let repeating = book.isRepeating
        let round = book.round
        guard book.commit(number, kind: kind, reading: reading) != nil else { return }
        flush()
        if let round, round.remaining.contains(number) {
            if let n = book.round?.remaining.first {
                path = [.question(n)]
            } else {
                path = [.changes(round.id)]
            }
            return
        }
        let more = repeating ? book.pending.first : book.next
        let compare = book.history(number).filter { $0.kind == .words }.count > 1
        if kind == .words && (openDetail || compare) {
            path = [.history(number, then: more)]
        } else if let more {
            path = [.question(more)]
        } else {
            home(repeating ? .questions : book.canShowInsights ? .insights : book.hasDrawing ? .portrait : .areas)
        }
    }

    // Read only the pinned starting answers, once, after a separate confirmation.
    // Do not replace the current map review with a review of older records.
    func selectForRepeat(_ log: MapProgramLog, provider: MapAssistant, consent: Bool) async -> [Int]? {
        guard consent, let name = provider.provider, provider.name != nil, name != "demo",
              !book.isRepeating, book.round == nil, !analyzing, log.completed,
              book.programs?[log.id] == log, log.before.count > 3 else { return nil }
        var source = book.snapshot(Set(log.before))
        let entries = source.reviewAnswers.map(\.reviewEntry)
        let words = entries.flatMap(\.parts)
        guard words.allSatisfy({ $0.unicodeScalars.count <= 6000 }),
              words.reduce(0, { $0 + $1.unicodeScalars.count }) <= 48000 else { return nil }
        cancelReflection()
        let id = generation
        analyzing = true
        defer { if generation == id { analyzing = false } }
        do {
            let review = try await api.reviewMap(.init(consent: true, provider: name, entries: entries))
            guard id == generation, !Task.isCancelled, book.programs?[log.id] == log,
                  !review.references.isEmpty, !book.isRepeating else { return nil }
            source.review = MapReview(provider: name, ids: source.reviewAnswers.map(\.id),
                                      references: Array(review.references.prefix(32)))
            return book.comparisonNumbers(log, reviewed: source)
        } catch { return nil }
    }

    // A single-turn opt-in never authorizes a look back through the journal.
    func reviewSavedAnswers(with provider: MapAssistant, consent: Bool) async -> String? {
        guard consent, provider.name != nil, let name = provider.provider, name != "demo",
              book.canShowInsights, !analyzing else { return nil }
        let snapshot = book.reviewAnswers
        let entries = snapshot.map(\.reviewEntry)
        let texts = entries.flatMap(\.parts)
        guard texts.allSatisfy({ $0.unicodeScalars.count <= 6000 }),
              texts.reduce(0, { $0 + $1.unicodeScalars.count }) <= 48000 else {
            return "Текста слишком много для совместного разбора. Ответы остались на устройстве."
        }
        flush()
        guard !saveFailed else { return nil }
        cancelReflection()
        let id = generation
        analyzing = true
        defer { if generation == id { analyzing = false } }
        do {
            let response = try await api.reviewMap(.init(consent: true, provider: name, entries: entries))
            guard !Task.isCancelled, id == generation, book.reviewAnswers == snapshot else { return nil }
            let valid = response.references.prefix(32).filter { ref in
                guard MapTopic.named(ref.topic) != nil,
                      let entry = entries.first(where: { $0.number == ref.number }) else { return false }
                return ref.quoted(in: entry) != nil && (ref.area == nil || book.area(ref.area) != nil)
            }
            guard !valid.isEmpty else { return "Помощник не нашёл новых наблюдений с опорой на твои слова." }
            book.review = .init(provider: name, ids: snapshot.map(\.id), references: valid)
            flush()
            return nil
        } catch {
            if Task.isCancelled || id != generation { return nil }
            return "Сейчас помощник не ответил. Разбор на устройстве доступен."
        }
    }

    // Opt-in lasts for this presentation only. Only explicit sends leave the device.
    private(set) var assistant: MapAssistant?
    private(set) var analyzing = false
    private(set) var issue: String?
    private(set) var support = false
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var request: Task<Void, Never>?

    func availableAssistant() async -> MapAssistant? { try? await api.mapAssistant() }

    func enable(_ option: MapAssistant?) {
        cancelReflection()
        assistant = option?.name == nil ? nil : option
    }

    func cancelReflection() {
        request?.cancel()
        request = nil
        generation = UUID()
        analyzing = false
        issue = nil
        support = false
    }

    @discardableResult
    func send(_ number: Int) -> Task<Void, Never>? {
        guard !analyzing, let provider = assistant?.provider, let q = book.question(number),
              let draft = book.drafts[number], !draft.words.isBlank,
              path.last == .question(number) else { return nil }
        if draft.followUp != nil && draft.detail?.isBlank != false { return nil }
        guard draft.words.count <= 6000 && (draft.detail?.count ?? 0) <= 6000 else {
            issue = "Для помощника ответ слишком длинный. Сохрани его целиком без ИИ."
            return nil
        }
        flush()
        guard !saveFailed else { return nil }
        cancelReflection()
        let id = generation
        let turn = MapTurn(consent: true, provider: provider,
                           question: draft.simple ? q.simple : q.text, answer: draft.words,
                           followUp: draft.followUp, detail: draft.detail)
        analyzing = true
        let task = Task { [weak self, api] in
            do {
                try Task.checkCancellation()
                let result = try await api.reflect(turn)
                guard let self, self.generation == id else { return }
                self.analyzing = false
                guard self.book.drafts[number] == draft, self.path.last == .question(number) else { return }
                switch result.action {
                case .support:
                    self.support = true
                case .clarify:
                    guard draft.followUp == nil, let question = result.followUp, question.count <= 240,
                          question.last == "?", question.filter({ $0 == "?" }).count == 1
                    else { self.submit(number, kind: .words); return }
                    self.book.drafts[number]?.followUp = question
                    self.book.drafts[number]?.answeredAt = .now
                    self.flush()
                case .map:
                    let signals = Array(result.signals.filter { signal in
                        signal.area == "theme" || self.book.guide.areas.contains(where: { area in area.id == signal.area })
                    }.prefix(4))
                    self.submit(number, kind: .words, reading: .init(provider: provider, signals: signals))
                }
            } catch {
                guard let self, self.generation == id else { return }
                self.analyzing = false
                self.issue = "Помощник не ответил. Черновик на месте. Можно повторить или продолжить без ИИ."
            }
        }
        request = task
        return task
    }

    func programTitle(_ goal: LifeMapGuide.Goal) -> String {
        modules?.first { $0.code == goal.code }?.name ?? goal.program
    }

    @ObservationIgnored private var catalogTask: Task<[ModuleSummary], Error>?

    func loadModules(refresh: Bool = false) async {
        guard refresh || modules == nil, catalogTask == nil else { return }
        let lang = LanguageStore.shared.current.rawValue
        let task = Task { [api] in try await api.modules(lang: lang) }
        catalogTask = task
        defer { catalogTask = nil }
        networkMessage = nil
        do { modules = try await task.value }
        catch { networkMessage = "Не удалось загрузить каталог. Карта доступна без сети." }
    }

    func enroll(_ code: String) async -> Bool {
        guard !busy, modules?.contains(where: { $0.code == code }) == true else { return false }
        busy = true
        defer { busy = false }
        networkMessage = nil
        do {
            _ = try await api.enroll(moduleCode: code)
            return true
        } catch APIError.invalidState {
            networkMessage = "Программа уже идёт. Если захочешь сменить её, открой «Я» → «Сменить маршрут»."
        } catch {
            networkMessage = "Не удалось начать программу. Проверь связь и попробуй ещё раз."
        }
        return false
    }
}
