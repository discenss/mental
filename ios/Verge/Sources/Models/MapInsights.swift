import Foundation

// This payload is constructed only for the separate, one-time review of saved answers.
// It excludes dates, account identifiers, area notes, ratings and past versions.
struct MapReviewEntry: Codable, Equatable, Sendable {
    let number: Int
    let parts: [String]
}

struct MapReviewRequest: Encodable, Sendable {
    let consent: Bool
    let provider: String
    let entries: [MapReviewEntry]
}

// The server verifies evidence against the parts and returns references, never generated prose.
struct MapReference: Codable, Equatable, Sendable {
    let number: Int
    let part: Int
    let topic: String
    let area: String?
    let offset: Int
    let length: Int

    func quoted(in entry: MapReviewEntry) -> String? {
        guard entry.number == number, entry.parts.indices.contains(part), offset >= 0,
              length > 0, length <= 960 else { return nil }
        let bytes = entry.parts[part].utf8
        guard offset <= bytes.count, length <= bytes.count - offset,
              let value = String(bytes: bytes.dropFirst(offset).prefix(length), encoding: .utf8),
              (4...240).contains(value.count), !value.isBlank else { return nil }
        return value
    }
}

struct MapReviewResponse: Decodable, Sendable {
    let references: [MapReference]
}

struct MapReview: Codable, Equatable {
    let provider: String
    let ids: [UUID]
    let references: [MapReference]
}

extension LifeMapAnswer {
    var reviewEntry: MapReviewEntry {
        // A correction replaces earlier wording. It is never appended to a superseded claim.
        let texts = correction.isBlank ? [words, clarification, example] : [correction]
        return .init(number: question.number, parts: texts.filter { !$0.isBlank })
    }
}

struct MapEvidence: Identifiable {
    let record: LifeMapAnswer
    let excerpt: String
    let area: String?
    var id: Int { record.question.number }
}

struct MapFinding: Identifiable {
    let topic: MapTopic?
    let area: LifeMapGuide.Area?
    let sources: [MapEvidence]
    let marks: [LifeMapMark]
    let goal: LifeMapGuide.Goal?
    let decision: Bool?
    let id: String
    let inferred: Bool
    var isComparison: Bool { topic?.code.hasPrefix("compare") == true }
    var isLink: Bool { topic?.phrases.isEmpty == true && !isComparison }

    var title: String { topic?.title ?? area?.name ?? "" }
    var tone: MapSignal.Tone? { isComparison && decision != true ? nil : topic?.tone }
    var repeated: Bool { sources.count > 1 }
    var numbers: String { sources.map { $0.record.question.label }.joined(separator: ", ") }
    var question: String {
        if let topic { return topic.prompt }
        return repeated ? "В этих ответах речь об одной и той же ситуации или о разных?" :
            "Этот ответ связан с тем, как ты сейчас оцениваешь эту сферу?"
    }
    var reason: String {
        let label = decision == true ? "Ты отметил эту связь" : "В этих ответах есть возможная связь"
        let why = sources.prefix(2).map { source in
            let fragment = source.excerpt
            return "«\(fragment.prefix(110))\(fragment.count > 110 ? "…" : "")»"
        }.joined(separator: " и ")
        let intro = repeated ? label : "Ты отметил эту тему"
        return "\(intro). \(why)\n\n\(question)"
    }
    var priority: Int {
        let concerns = marks.filter(\.needsAttention).count
        return (decision == true ? 100 : 0) - (isComparison ? 35 : 0) + (repeated ? 16 : 0) + min(5, sources.count) * 3
            + min(concerns, 2) * 6 + (tone == .strain ? 3 : 0) + (inferred ? 10 : 0) + (isLink ? 12 : 0)
    }
}

extension LifeMapMark {
    var needsAttention: Bool {
        concern == .worry || concern == .anxious || satisfaction == .mixed || satisfaction == .unhappy
    }
}

struct MapInsights {
    let findings: [MapFinding]
    var visible: [MapFinding] { findings.filter { $0.decision != false } }
    var suggestion: MapFinding? {
        visible.first {
            $0.goal != nil && ($0.decision == true || (!$0.isComparison && $0.repeated))
        }
    }
    var programContext: (label: String, words: String, codes: [String])? {
        guard let match = suggestion, let goal = match.goal else { return nil }
        return ("Из карты · №\(match.numbers)", match.reason, [goal.code])
    }
}

extension LifeMapBook {
    var reviewAnswers: [LifeMapAnswer] {
        guard !isRepeating else { return [] }
        return numbers.compactMap { history($0).last }.filter { $0.kind == .words && !$0.words.isBlank }
    }

    var canShowInsights: Bool { reviewAnswers.count >= 2 }
    var currentReview: MapReview? {
        guard !isRepeating, let review, review.ids == reviewAnswers.map(\.id) else { return nil }
        return review
    }

    var insights: MapInsights {
        let entries = reviewAnswers
        guard entries.count >= 2 else { return .init(findings: []) }
        let references = currentReview?.references ?? []
        var groups: [String: [MapEvidence]] = [:]
        var ai = Set<String>()
        func add(_ key: String, _ value: MapEvidence) {
            guard groups[key]?.contains(where: { $0.id == value.id }) != true else { return }
            groups[key, default: []].append(value)
        }
        for entry in entries {
            let input = entry.reviewEntry
            let link = entry.areaID
            for ref in references where ref.number == input.number {
                guard MapTopic.named(ref.topic) != nil, let excerpt = ref.quoted(in: input) else { continue }
                // A model tag alone cannot turn a reference to approval or a request for help
                // into a change of identity. The user can still pick any goal manually.
                if ref.topic == "role", !MapLanguage.mentionsRoleChange(excerpt) { continue }
                let mentioned = Set(MapLanguage.fragments([excerpt]).flatMap(\.areas))
                let area = link ?? self.area(ref.area)?.id ?? (mentioned.count == 1 ? mentioned.first : nil)
                let evidence = MapEvidence(record: entry, excerpt: excerpt, area: area)
                add(ref.topic, evidence)
                ai.insert(ref.topic)
                if let area { add("area-" + area, evidence) }
            }
            let fragments = MapLanguage.fragments(input.parts)
            for part in fragments {
                let local = link.map { [$0] } ?? part.areas
                for id in local {
                    add("area-" + id, .init(record: entry, excerpt: part.text, area: id))
                }
                for topic in part.topics {
                    add(topic.code, .init(record: entry, excerpt: part.text,
                                          area: local.count == 1 ? local.first : nil))
                }
            }
        }
        for (link, keys) in MapTopic.links where keys.allSatisfy({ groups[$0] != nil }) {
            let evidence = keys.sorted().flatMap { groups[$0] ?? [] }
            guard Set(evidence.map(\.id)).count > 1 else { continue }
            // The first two excerpts must show both sides of the proposed connection.
            let sides = keys.sorted().compactMap { groups[$0] }
            if let a = sides.first, let b = sides.last {
                for left in a {
                    if let right = b.first(where: { $0.id != left.id }) {
                        for source in [left, right].sorted(by: { $0.id < $1.id }) { add(link.code, source) }
                        break
                    }
                }
            }
            for e in evidence.sorted(by: { $0.id < $1.id }) { add(link.code, e) }
            if !ai.isDisjoint(with: keys) { ai.insert(link.code) }
        }
        for (pair, first, second) in MapTopic.comparisons {
            guard let a = entries.first(where: { $0.question.number == first }),
                  let b = entries.first(where: { $0.question.number == second }) else { continue }
            for entry in [a, b] {
                add(pair.code, .init(record: entry, excerpt: entry.reviewEntry.parts[0], area: entry.areaID))
            }
        }
        let list = groups.compactMap { key, evidence -> MapFinding? in
            let topic = MapTopic.named(key) ?? MapTopic.links.first { $0.0.code == key }?.0
                ?? MapTopic.comparisons.first { $0.0.code == key }?.0
            let area = key.hasPrefix("area-") ? self.area(String(key.dropFirst(5))) : nil
            let marks = areas.filter { a in evidence.contains { $0.area == a.id } }.compactMap { latestMark($0.id) }
            let unmet = marks.contains(where: \.needsAttention)
            guard topic != nil || (area != nil && (evidence.count > 1 || unmet)) else { return nil }
            // A mention or a rating alone cannot select a program.
            let code = topic?.goal
            let goal = code.flatMap { c in programGoals.first { $0.code == c } }
            let id = key + "/" + evidence.map { $0.record.id.uuidString }.joined(separator: "/")
            return .init(topic: topic, area: area, sources: evidence, marks: marks, goal: goal,
                         decision: decisions?[id], id: id, inferred: ai.contains(key))
        }.sorted { a, b in
            if a.priority != b.priority { return a.priority > b.priority }
            if a.isComparison && b.isComparison { return a.sources[0].id < b.sources[0].id }
            return a.id < b.id
        }
        return .init(findings: list)
    }

    mutating func decide(_ finding: MapFinding, _ value: Bool?) {
        guard !isRepeating else { return }
        if decisions == nil { decisions = [:] }
        decisions?[finding.id] = value
    }

    mutating func invalidateReview(for id: UUID) {
        review = nil
        decisions = decisions?.filter { !$0.key.contains(id.uuidString) }
    }
}
