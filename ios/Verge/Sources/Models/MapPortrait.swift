import Foundation

// A separate, bounded interpretation. No generated narrative is saved or exported.
struct MapSignal: Codable, Equatable, Hashable, Sendable {
    enum Tone: String, Codable, Sendable { case resource, strain }
    let area: String
    let tone: Tone
}

struct MapAssistant: Codable, Equatable, Sendable {
    let provider: String?
    var name: String? {
        switch provider {
        case "openai": return "OpenAI"
        case "anthropic": return "Anthropic"
        #if DEBUG
        case "demo": return "Демо"
        #if targetEnvironment(simulator)
        case "local": return "Qwen на Mac"
        #endif
        #endif
        default: return nil
        }
    }
}

struct MapTurn: Encodable, Sendable {
    let consent: Bool
    let provider, question, answer: String
    let followUp, detail: String?
    enum CodingKeys: String, CodingKey {
        case consent, provider, question, answer, detail
        case followUp = "follow_up"
    }
}

struct MapReflection: Codable, Equatable, Sendable {
    enum Action: String, Codable, Sendable { case map, clarify, support }
    let action: Action
    var followUp: String? = nil
    var signals: [MapSignal] = []
    enum CodingKeys: String, CodingKey {
        case action, signals
        case followUp = "follow_up"
    }
}

struct MapReading: Codable, Equatable {
    let provider: String
    let signals: [MapSignal]
}

struct PortraitItem: Identifiable, Equatable {
    enum State: String {
        case resource = "Поддерживает"
        case strain = "Требует внимания"
        case mixed = "И то и другое"
        case calm = "Спокойно"
        case blank = "Пока без оценки"

        init(tones: Set<MapSignal.Tone>) {
            if tones.count == 2 { self = .mixed }
            else if tones.contains(.resource) { self = .resource }
            else if tones.contains(.strain) { self = .strain }
            else { self = .blank }
        }

        init(mark: LifeMapMark) {
            let worry = mark.concern == .anxious || mark.concern == .worry
            if mark.satisfaction == .mixed || (mark.satisfaction == .content && worry) { self = .mixed }
            else if mark.satisfaction == .unhappy || worry { self = .strain }
            else if mark.satisfaction == .content { self = .resource }
            else if mark.concern == .calm { self = .calm }
            else { self = .blank }
        }
    }

    let id, name, icon: String
    let state: State
    let caption: String
    let fromAI: Bool
    var source: Int?
    var practice: String?
    var evidence: [MapSignal.Tone: Set<Int>] = [:]
}

extension LifeMapBook {
    /// Work only with the latest, visible response. A repeat never pre-fills the flower.
    private var currentReadings: [LifeMapAnswer] {
        numbers.compactMap { history($0).last }.filter { $0.kind == .words && $0.reading != nil }
    }

    var portrait: [PortraitItem] {
        let visible = currentReadings
        var fromPractice: [String: (String, Set<MapSignal.Tone>)] = [:]
        if !isRepeating {
            for note in practices ?? [] {
                for (area, tones) in note.hints { fromPractice[area] = (note.id, tones) }
            }
        }
        return areas.map { area in
            if let mark = latestMark(area.id) {
                return PortraitItem(id: area.id, name: area.name, icon: area.symbol,
                                    state: .init(mark: mark), caption: mark.summary, fromAI: false)
            }
            let matches = visible.filter { entry in
                (entry.areaID == nil || entry.areaID == area.id)
                    && entry.reading?.signals.contains(where: { $0.area == area.id }) == true
            }
            if matches.isEmpty, let (id, tones) = fromPractice[area.id] {
                let state = PortraitItem.State(tones: tones)
                return PortraitItem(id: area.id, name: area.name, icon: area.symbol, state: state,
                                    caption: state.rawValue, fromAI: false, practice: id)
            }
            return item(id: area.id, name: area.name, icon: area.symbol, matches: matches)
        }
    }

    var innerPortrait: [PortraitItem] {
        let icons = ["sparkles", "person.crop.circle", "waveform.path", "bubble.left.and.bubble.right", "leaf"]
        return icons.indices.compactMap { i in
            guard let q = question(i * 4 + 1) else { return nil }
            let matches = currentReadings.filter {
                $0.question.section == q.section && $0.reading?.signals.contains(where: { $0.area == "theme" }) == true
            }
            return item(id: "theme\(i)", name: q.section, icon: icons[i], matches: matches)
        }
    }

    private func item(id: String, name: String, icon: String, matches: [LifeMapAnswer]) -> PortraitItem {
        let key = id.hasPrefix("theme") ? "theme" : id
        var evidence: [MapSignal.Tone: Set<Int>] = [:]
        for entry in matches {
            for signal in entry.reading?.signals ?? [] where signal.area == key {
                evidence[signal.tone, default: []].insert(entry.question.number)
            }
        }
        let state = PortraitItem.State(tones: Set(evidence.keys))
        return PortraitItem(id: id, name: name, icon: icon, state: state,
                            caption: state.rawValue, fromAI: !evidence.isEmpty,
                            source: matches.max(by: { $0.date < $1.date })?.question.number, evidence: evidence)
    }

    var hasDrawing: Bool {
        !marks.isEmpty || (!isRepeating && practices?.contains { !$0.hints.isEmpty } == true) ||
            currentReadings.contains { !($0.reading?.signals.isEmpty ?? true) }
    }
}
