import Foundation

/// Lives inside the account's protected map file. A second run of the same
/// program is a different enrollment, with its own starting point.
struct MapProgramLog: Codable, Equatable, Identifiable {
    let id: Int
    let code, title: String
    var before: [UUID]
    var after: [UUID] = []
    var completed = false
    var startOffered = false

    // Use the original, numbered questions. The first three form a short start.
    static let focus = [
        "ANX": [11, 12, 4, 9, 6], "BURN": [4, 14, 1, 2, 18],
        "REAL": [1, 2, 18, 3, 19], "BOUND": [15, 14, 3, 8, 10],
        "PARA": [16, 13, 10, 15, 14], "RIGHT": [17, 3, 20, 8, 13],
        "SELF": [6, 5, 7, 8, 4], "PROCR": [4, 12, 19, 18, 6],
        "VOPREKI": [19, 9, 20, 16, 17], "LIFE": [3, 2, 8, 17, 18]
    ]
    var focus: [Int] { Self.focus[code] ?? [3, 4, 19] }
}

struct MapProgramRound: Codable, Equatable {
    let id: Int
    let entry: Bool
    let total: Int
    var remaining: [Int]
    var position: Int { total - remaining.count + 1 }
}

struct MapPractice: Codable, Equatable, Identifiable {
    struct Line: Codable, Equatable {
        let question, words: String
    }
    let id: String
    let title: String
    let date: Date
    let lines: [Line]
    var hints: [String: Set<MapSignal.Tone>] {
        var result: [String: Set<MapSignal.Tone>] = [:]
        // Only a named area and an explicit phrase in the very same fragment.
        // The exercise's prompt and the program name can never supply evidence.
        for f in MapLanguage.fragments(lines.map(\.words)) where f.areas.count == 1 {
            for topic in f.topics { result[f.areas[0], default: []].insert(topic.tone) }
        }
        return result
    }
    var topics: [String] {
        let fragments = MapLanguage.fragments(lines.map(\.words))
        return Array(Set(fragments.flatMap { $0.topics.map(\.title) })).sorted()
    }
}

extension LifeMapBook {
    var hasStartingPoint: Bool {
        answeredCount > 0 || !marks.isEmpty || !drafts.isEmpty || isRepeating
    }

    mutating func captureStart(_ enrollment: EnrollmentSummary) {
        guard programs?[enrollment.id] == nil, enrollment.week == 1, enrollment.day == 1,
              enrollment.status == .active else { return }
        let ids = numbers.compactMap { n -> UUID? in
            guard let answer = history(n).last, answer.kind == .words else { return nil }
            return answer.id
        }
        let hasMap = hasStartingPoint
        if programs == nil { programs = [:] }
        programs?[enrollment.id] = MapProgramLog(id: enrollment.id, code: enrollment.module,
            title: enrollment.name, before: ids, startOffered: hasMap)
    }

    // Once the first day begins, a later answer can no longer be a "before" record.
    mutating func finishStart(_ id: Int) {
        if round?.entry == true && round?.id == id { round = nil }
        programs?[id]?.startOffered = true
    }

    /// Rank explicit links to this program above generic links in the guide.
    /// A few individually relevant matches can extend the default three to five.
    func comparisonNumbers(_ log: MapProgramLog, reviewed: LifeMapBook? = nil) -> [Int] {
        let source = reviewed ?? snapshot(Set(log.before))
        let valid = Set(log.before)
        let available = source.reviewAnswers.filter { valid.contains($0.id) }
        if available.count <= 3 {
            return log.before.compactMap { id in available.first { $0.id == id }?.question.number }
        }
        let findings = source.insights.visible.filter { $0.goal?.code == log.code && $0.tone != nil }
        let evidence = Set(findings.flatMap { $0.sources.map(\.id) })
        let focus = log.focus
        func weight(_ a: LifeMapAnswer) -> Int {
            let n = a.question.number
            let linked = a.question.goals.contains(log.code) ? 10 : 0
            return (evidence.contains(n) ? 100 : 0) + (focus.firstIndex(of: n).map { 40 - $0 } ?? 0) + linked
        }
        let ordered = available.sorted {
            let a = weight($0), b = weight($1)
            return a == b ? $0.question.number < $1.question.number : a > b
        }
        return ordered.prefix(min(5, max(3, evidence.count))).map { $0.question.number }
    }

    mutating func startRound(_ id: Int, entry: Bool, selection: [Int]? = nil) {
        guard !isRepeating, round == nil, let log = programs?[id], log.completed != entry else { return }
        let available = entry ? Set(numbers.filter { canAnswer($0) && drafts[$0] == nil })
            : Set(snapshot(Set(log.before)).reviewAnswers.map { $0.question.number })
        let proposed = entry ? Array(log.focus.prefix(3)) : (selection ?? comparisonNumbers(log))
        let chosen = proposed.filter(available.contains)
        guard !chosen.isEmpty, Set(chosen).count == chosen.count, chosen.count <= 5,
              chosen.allSatisfy({ drafts[$0] == nil }) else { return }
        if entry {
            guard !log.startOffered, !hasStartingPoint else { return }
            programs?[id]?.startOffered = true
        } else {
            guard log.after.isEmpty else { return }
            beginRepeat(Set(chosen))
        }
        started = true
        round = .init(id: id, entry: entry, total: chosen.count, remaining: chosen)
    }

    mutating func advanceRound(_ answer: LifeMapAnswer) {
        guard var current = round, let i = current.remaining.firstIndex(of: answer.question.number) else { return }
        current.remaining.remove(at: i)
        if answer.kind == .words {
            if current.entry { programs?[current.id]?.before.append(answer.id) }
            else { programs?[current.id]?.after.append(answer.id) }
        }
        round = current.remaining.isEmpty ? nil : current
    }

    func pairs(_ log: MapProgramLog) -> [(old: LifeMapAnswer, new: LifeMapAnswer)] {
        guard !isRepeating, round == nil else { return [] }
        let original = Set(log.before)
        return log.after.compactMap { id in
            guard let new = answers.first(where: { $0.id == id && $0.kind == .words }),
                  let old = answers.first(where: { original.contains($0.id) && $0.question == new.question && $0.kind == .words })
            else { return nil }
            return (old, new)
        }
    }

    mutating func addPractice(_ practice: MapPractice, consent: Bool) {
        guard consent, practice.lines.contains(where: { !$0.words.isBlank }),
              practices?.contains(where: { $0.id == practice.id }) != true else { return }
        if practices == nil { practices = [] }
        practices?.append(practice)
        started = true
    }
}

extension LifeMapFile {
    static var current: Self? {
        let api = RidgeAPI.shared
        guard let id = api.userId else { return nil }
        return LifeMapFile(userID: id, server: api.baseURL)
    }

    @MainActor @discardableResult
    func update(_ change: (inout LifeMapBook) -> Void) throws -> LifeMapBook {
        let old = try read()
        var book = old
        change(&book)
        if old != book { try write(book) }
        return book
    }
}
