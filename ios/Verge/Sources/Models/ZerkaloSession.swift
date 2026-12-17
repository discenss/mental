import Foundation

struct ZerkaloDeck: Decodable {
    struct Card: Decodable, Equatable {
        let face: Int
        let text: String
    }

    struct Direction: Decodable {
        let id: Int
        let title: String
        let cards: [Card]
    }

    let version: Int
    let language: String
    let directions: [Direction]
    let actionQuestion: String
    let actionHint: String

    static func load(bundle: Bundle = .main) throws -> Self {
        guard let url = bundle.url(forResource: "zerkalo_universal_ru", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> Self {
        let deck = try JSONDecoder().decode(Self.self, from: data)
        func hasText(_ value: String) -> Bool {
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard deck.version == 1, deck.language == "ru",
              deck.directions.map(\.id) == Array(1...6),
              hasText(deck.actionQuestion), hasText(deck.actionHint),
              deck.directions.allSatisfy({ direction in
                  hasText(direction.title) && direction.cards.map(\.face).sorted() == Array(1...6)
                      && direction.cards.allSatisfy { hasText($0.text) }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return deck
    }
}

/// Pausing keeps the current face and the number of unused rerolls.
struct ZerkaloSession {
    enum Phase: String, Codable { case welcome, ready, card, action, finished }
    private struct Progress: Codable {
        let phase: Phase
        let direction: Int
        let faces: [Int]
    }

    func snapshot() throws -> String {
        let state = Progress(phase: phase, direction: directionIndex, faces: shown.map(\.face))
        return String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
    }

    mutating func restore(_ snapshot: String) throws {
        let state = try JSONDecoder().decode(Progress.self, from: Data(snapshot.utf8))
        guard deck.directions.indices.contains(state.direction), state.faces.count <= 3,
              Set(state.faces).count == state.faces.count, state.phase != .finished, state.phase != .welcome,
              (state.phase == .ready) == state.faces.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let choices = deck.directions[state.direction].cards
        let cards = state.faces.compactMap { face in choices.first { $0.face == face } }
        guard cards.count == state.faces.count else { throw CocoaError(.fileReadCorruptFile) }
        directionIndex = state.direction
        shown = cards
        phase = state.phase
    }

    let deck: ZerkaloDeck
    private(set) var phase: Phase = .welcome
    private(set) var directionIndex = 0
    private var shown: [ZerkaloDeck.Card] = []

    private let pick: ([ZerkaloDeck.Card]) -> ZerkaloDeck.Card?

    init(deck: ZerkaloDeck, pick: @escaping ([ZerkaloDeck.Card]) -> ZerkaloDeck.Card? = { $0.randomElement() }) {
        self.deck = deck
        self.pick = pick
    }

    var direction: ZerkaloDeck.Direction { deck.directions[directionIndex] }
    var card: ZerkaloDeck.Card? { shown.last }
    var rerollsLeft: Int { phase == .card ? 3 - shown.count : 0 }
    var isLastDirection: Bool { directionIndex == deck.directions.count - 1 }

    mutating func roll() {
        guard phase == .ready || phase == .welcome else { return }
        draw()
    }

    mutating func reroll() {
        guard rerollsLeft > 0 else { return }
        draw()
    }

    private mutating func draw() {
        guard let next = pick(direction.cards.filter { !shown.contains($0) }) else { return }
        shown.append(next)
        phase = .card
    }

    mutating func advance() {
        guard phase == .card else { return }
        if isLastDirection {
            goToAction()
        } else {
            directionIndex += 1
            shown.removeAll()
            phase = .ready
        }
    }

    mutating func goToAction() {
        guard phase == .card else { return }
        phase = .action
    }

    mutating func finish() {
        guard phase == .action else { return }
        phase = .finished
    }
}
