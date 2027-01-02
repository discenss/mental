import Foundation

/// The first saved map pins its entire interview, including the optional wordings.
/// Later changes to the resource must not change the meaning of a historical number.
struct LifeMapGuide: Codable, Equatable {
    struct Question: Codable, Equatable, Identifiable {
        let number: Int
        let section, text, simple, probe: String
        let goals: [String]
        var id: Int { number }

        // Separate the setting of a memory from the actual question without editing the guide.
        var presentation: (lead: String?, focus: String) {
            guard let cut = text.range(of: ". ", options: .backwards),
                  text.hasSuffix("?"), cut.upperBound < text.endIndex else { return (nil, text) }
            return (String(text[...cut.lowerBound]), String(text[cut.upperBound...]))
        }

        var label: String { String(format: "%02d", number) }
    }

    struct Area: Codable, Equatable, Identifiable {
        let id, name, symbol: String
        let goals: [String]
    }

    struct Goal: Codable, Equatable, Identifiable {
        let code, title, program, why, trial: String
        var id: String { code }
    }

    let version: Int
    let questions: [Question]
    let areas: [Area]
    let goals: [Goal]

    static func load(bundle: Bundle = .main) throws -> Self {
        guard let url = bundle.url(forResource: "life_map_ru", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let guide = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        try guide.validate()
        return guide
    }

    func validate() throws {
        let codes = Set(goals.map(\.code))
        guard version == 1, questions.map(\.number) == Array(1...20),
              Set(questions.map(\.section)).count == 5,
              Set(areas.map(\.id)).count == areas.count,
              codes.count == goals.count,
              (questions.flatMap(\.goals) + areas.flatMap(\.goals)).allSatisfy(codes.contains)
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    var cleanText: String {
        var lines = ["Карта жизни · Версия \(version)"]
        var last = ""
        for q in questions {
            if last != q.section {
                last = q.section
                lines.append("\n" + last)
            }
            lines.append("\(q.label). \(q.text)")
        }
        return lines.joined(separator: "\n")
    }
}

struct LifeMapAnswer: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case words, unknown, skipped
        var title: String {
            switch self {
            case .words: "Мои слова"
            case .unknown: "Пока не знаю"
            case .skipped: "Пропущено"
            }
        }
    }

    let id: UUID
    let question: LifeMapGuide.Question
    let date: Date
    let usedSimple: Bool
    let kind: Kind
    let words: String
    var followUp: String?
    var reading: MapReading?
    var areaID: String?
    var clarification = ""
    var example = ""
    var correction = ""
    var same = ""
    var interpretation = ""
    var action = ""
    var reason = ""

    var quote: String {
        guard kind == .words else { return kind.title }
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return "«\(text.prefix(74))\(text.count > 74 ? "…" : "")»"
    }

    var additions: [(String, String)] {
        [(followUp ?? question.probe, clarification), ("Пример", example), ("Моя поправка", correction),
         ("Осталось прежним", same), ("Теперь понимаю иначе", interpretation),
         ("Теперь поступаю иначе", action), ("С чем я это связываю", reason)]
            .filter { !$0.1.isBlank }
    }
}

struct LifeMapMark: Codable, Equatable, Identifiable {
    enum Satisfaction: String, CaseIterable, Codable {
        case content = "Устраивает", mixed = "Отчасти", unhappy = "Не устраивает"
    }
    enum Concern: String, CaseIterable, Codable {
        case calm = "Спокойно", worry = "Беспокоит", anxious = "Тревожно"
    }
    let areaID: String
    let id: UUID
    let date: Date
    var satisfaction: Satisfaction?
    var concern: Concern?
    var note = ""

    init(_ areaID: String, date: Date = .now) {
        self.areaID = areaID
        self.id = UUID()
        self.date = date
    }
    var isEmpty: Bool { satisfaction == nil && concern == nil && note.isBlank }
    var summary: String {
        [satisfaction?.rawValue, concern?.rawValue].compactMap { $0 }.joined(separator: " · ")
    }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct LifeMapBook: Codable, Equatable {
    struct Draft: Codable, Equatable {
        var words = ""
        var simple = false
        var followUp: String?
        var detail: String?
        var answeredAt: Date?

        var isEmpty: Bool {
            words.isBlank && !simple && followUp == nil && (detail?.isBlank ?? true)
        }
    }

    let guide: LifeMapGuide
    var started = false
    var drafts: [Int: Draft] = [:]
    var extraAreas: [LifeMapGuide.Area] = []
    var marks: [LifeMapMark] = []
    var review: MapReview?
    // Optional keys preserve maps written before program comparisons existed.
    var programs: [Int: MapProgramLog]?
    var round: MapProgramRound?
    var practices: [MapPractice]?
    var decisions: [String: Bool]?
    private(set) var answers: [LifeMapAnswer] = []

    /// Compare the same answered questions on both dates. An omitted answer
    /// cannot turn a previous difficulty into a positive change.
    func snapshot(_ ids: Set<UUID>) -> Self {
        var copy = LifeMapBook(guide: guide)
        copy.answers = answers.filter { ids.contains($0.id) }
        copy.decisions = decisions
        if let review, ids.isSubset(of: Set(review.ids)) {
            let numbers = Set(copy.reviewAnswers.map { $0.question.number })
            copy.review = .init(provider: review.provider, ids: copy.reviewAnswers.map(\.id),
                                references: review.references.filter { numbers.contains($0.number) })
        }
        return copy
    }
    private(set) var pending: [Int] = []
    // A skip during a repeat is not permission to show the old answer.
    private(set) var hidden: Set<Int> = []

    // The saved interview freezes question wording, not the catalogue copy.
    private static let currentGoals = try? LifeMapGuide.load().goals
    var programGoals: [LifeMapGuide.Goal] { Self.currentGoals ?? guide.goals }
    var areas: [LifeMapGuide.Area] { guide.areas + extraAreas }
    var numbers: [Int] { guide.questions.map(\.number) }
    private func hasRecord(_ n: Int) -> Bool {
        answers.contains { $0.question.number == n }
    }

    // An old keyboard callback must never turn a saved answer into a new interview.
    // Only an explicit repeat hides that answer and permits another submission.
    func canAnswer(_ n: Int) -> Bool { hidden.contains(n) || !hasRecord(n) }

    var firstUnseen: Int? { numbers.first { !hasRecord($0) } }
    var next: Int? {
        if let first = round?.remaining.first { return first }
        if isRepeating { return pending.first ?? hidden.sorted().first }
        return numbers.first { drafts[$0]?.isEmpty == false && !hasRecord($0) } ?? firstUnseen
    }
    var answeredCount: Int { Set(answers.filter { $0.kind == .words }.map(\.question.number)).count }
    var isRepeating: Bool { !hidden.isEmpty }

    /// Ordered by the two independent dimensions. Missing values are never scored.
    var summary: [(String, String)] {
        let current = areas.compactMap { area in latestMark(area.id).map { (area.name, $0) } }
        let content = LifeMapMark.Satisfaction.allCases.map { value in
            (value.rawValue, current.filter { $0.1.satisfaction == value }.map { $0.0 })
        }
        let feeling = LifeMapMark.Concern.allCases.map { value in
            (value.rawValue, current.filter { $0.1.concern == value }.map { $0.0 })
        }
        return (content + feeling).filter { !$0.1.isEmpty }.map { ($0.0, $0.1.joined(separator: ", ")) }
    }

    func question(_ n: Int) -> LifeMapGuide.Question? { guide.questions.first { $0.number == n } }
    func area(_ id: String?) -> LifeMapGuide.Area? { areas.first { $0.id == id } }
    func latestMark(_ id: String) -> LifeMapMark? { marks.last { $0.areaID == id } }
    func history(_ n: Int) -> [LifeMapAnswer] {
        guard !hidden.contains(n) else { return [] }
        return answers.filter { $0.question.number == n }
    }

    var highlights: [LifeMapAnswer] {
        numbers.compactMap { history($0).last { $0.kind == .words } }
    }

    mutating func beginRepeat(_ selection: Set<Int>) {
        guard !isRepeating, round == nil else { return }
        pending = numbers.filter(selection.contains)
        hidden = Set(pending)
    }

    mutating func endRepeat() {
        round = nil
        pending.removeAll()
        hidden.removeAll()
    }

    @discardableResult
    mutating func commit(_ n: Int, kind: LifeMapAnswer.Kind, now: Date = .now, reading: MapReading? = nil) -> LifeMapAnswer? {
        guard canAnswer(n), let question = question(n) else { return nil }
        let draft = drafts[n] ?? Draft()
        guard kind == .words ? !draft.words.isBlank : draft.words.isBlank else { return nil }
        var entry = LifeMapAnswer(id: UUID(), question: question, date: draft.answeredAt ?? now, usedSimple: draft.simple,
                                  kind: kind, words: kind == .words ? draft.words : "")
        if kind == .words {
            entry.followUp = draft.followUp
            entry.clarification = draft.detail ?? ""
            entry.reading = reading
        }
        review = nil
        answers.append(entry)
        drafts[n] = nil
        pending.removeAll { $0 == n }
        if kind == .words { hidden.remove(n) }
        advanceRound(entry)
        return entry
    }

    mutating func updateNotes(_ entry: LifeMapAnswer) {
        guard !hidden.contains(entry.question.number),
              let i = answers.firstIndex(where: { $0.id == entry.id }) else { return }
        let previous = answers[i]
        answers[i] = entry
        if previous.correction != entry.correction || previous.clarification != entry.clarification
            || previous.example != entry.example || previous.areaID != entry.areaID {
            invalidateReview(for: entry.id)
            answers[i].reading = nil
        }
    }

    mutating func clearReadings() {
        review = nil
        for i in answers.indices { answers[i].reading = nil }
    }

    enum Focus: Hashable { case answer(UUID), area(String), insight, observation(String) }

    /// Relevance orders goals only. A user-confirmed goal is the sole program selector.
    func context(_ focus: Focus) -> (label: String, words: String, codes: [String])? {
        switch focus {
        case .insight: return insights.programContext
        case .observation(let id):
            guard let item = insights.visible.first(where: { $0.id == id }), let topic = item.topic else { return nil }
            let suggestions = topic.code == "approval" ? ["LIFE", "BOUND", "SELF"] : ["BOUND", "BURN", "SELF"]
            return ("По ответам · №\(item.numbers)", item.question, suggestions)
        case .answer(let id):
            guard let a = answers.first(where: { $0.id == id }), a.kind == .words,
                  !hidden.contains(a.question.number) else { return nil }
            let sphere = area(a.areaID)
            let title = ["Вопрос \(a.question.label)", sphere?.name].compactMap { $0 }.joined(separator: " · ")
            let text = a.correction.isBlank ? a.words : a.correction
            return (title, text, a.question.goals + (sphere?.goals ?? []))
        case .area(let id):
            guard let area = area(id), let mark = latestMark(id) else { return nil }
            let text = [mark.summary, mark.note].filter { !$0.isBlank }.joined(separator: "\n")
            var codes = area.goals
            if mark.concern == .anxious { codes.insert("ANX", at: 0) }
            return (area.name, text, codes)
        }
    }

    func suggestedGoals(for focus: Focus) -> [LifeMapGuide.Goal] {
        guard let context = context(focus) else { return [] }
        var codes = context.codes.filter { $0 != "RIGHT" }
        if case .insight = focus { codes = context.codes }
        if case .answer(let id) = focus,
           insights.visible.contains(where: { finding in
               finding.topic?.code == "role" && finding.sources.contains { $0.record.id == id }
           }) { codes.insert("RIGHT", at: 0) }
        var seen = Set<String>()
        return codes.filter { seen.insert($0).inserted }
            .compactMap { code in programGoals.first { $0.code == code } }
    }

    var export: String? {
        guard !isRepeating else { return nil }
        let stamp = ISO8601DateFormatter()
        var lines = ["Карта жизни · Версия \(guide.version)", "Сферы жизни"]
        for mark in marks {
            guard let area = area(mark.areaID) else { continue }
            lines.append("\n\(stamp.string(from: mark.date)) · \(area.name)")
            if !mark.summary.isEmpty { lines.append(mark.summary) }
            if !mark.note.isBlank { lines.append(mark.note) }
        }
        for q in guide.questions {
            lines.append("\n\(q.label). \(q.text)")
            let records = history(q.number)
            if records.isEmpty { lines.append("Ещё нет записи") }
            for a in records {
                lines.append(stamp.string(from: a.date))
                if a.usedSimple { lines.append("Проще\n" + a.question.simple) }
                lines.append(a.kind.title)
                if a.kind == .words { lines.append(a.words) }
                if let area = area(a.areaID) { lines.append("Сфера · " + area.name) }
                for (title, words) in a.additions { lines.append(title + "\n" + words) }
            }
        }
        return lines.joined(separator: "\n")
    }
}
