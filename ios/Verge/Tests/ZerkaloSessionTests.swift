import Foundation
import Testing
@testable import Verge

@Suite("Самостоятельное Зеркало")
struct ZerkaloSessionTests {
    @Test func bundledDeckAndAllSixDirections() throws {
        let deck = try ZerkaloDeck.load()
        #expect(deck.directions.flatMap(\.cards).count == 36)
        #expect(deck.directions[0].cards.first { $0.face == 2 }?.text == "Что я точно знаю, а о чём только догадываюсь?")
        var game = ZerkaloSession(deck: deck, pick: { $0.min { $0.face < $1.face } })
        for index in deck.directions.indices {
            #expect(game.directionIndex == index)
            game.roll()
            game.roll()
            #expect(game.card?.face == 1)
            #expect(game.rerollsLeft == 2)
            game.reroll()
            #expect(game.card?.face == 2)
            #expect(game.rerollsLeft == 1)
            game.reroll()
            game.reroll()
            #expect(game.card?.face == 3)
            #expect(game.rerollsLeft == 0)
            game.advance()
            #expect(game.phase == (index == 5 ? .action : .ready))
        }
        game.finish()
        #expect(game.phase == .finished)
    }

    @Test func earlyActionOnlyFromAnOpenCard() throws {
        var game = ZerkaloSession(deck: try ZerkaloDeck.load())
        game.advance()
        game.goToAction()
        #expect(game.phase == .welcome)
        game.roll()
        game.goToAction()
        game.reroll()
        game.advance()
        game.roll()
        #expect(game.phase == .action)
        #expect(game.directionIndex == 0)
        game.finish()
        game.finish()
        #expect(game.phase == .finished)
    }

    @Test func rejectsIncompleteOrCorruptDeck() throws {
        let url = try #require(Bundle.main.url(forResource: "zerkalo_universal_ru", withExtension: "json"))
        let source = try String(contentsOf: url, encoding: .utf8)
        for (before, after) in [("\"face\": 2", "\"face\": 1"), ("\"id\": 6", "\"id\": 7"),
                                ("\"version\": 1", "\"version\": 2"), ("\"language\": \"ru\"", "\"language\": \"xx\"")] {
            let edited = Data(source.replacingOccurrences(of: before, with: after).utf8)
            #expect(throws: (any Error).self) { try ZerkaloDeck.decode(edited) }
        }
    }
}

@Suite("Зеркало: QA-режим")
struct ZerkaloQAModeTests {
    /// Один и тот же seed — те же карты в том же порядке; другой seed — другая последовательность.
    @Test func seededPickerIsDeterministic() throws {
        let deck = try ZerkaloDeck.load()
        func faces(seed: UInt64) -> [Int] {
            var game = ZerkaloSession(deck: deck, pick: ZerkaloQA.seededPicker(seed: seed))
            var result: [Int] = []
            for _ in deck.directions.indices {
                game.roll()
                result.append(game.card!.face)
                game.reroll()
                result.append(game.card!.face)
                game.advance()
            }
            return result
        }
        #expect(faces(seed: 7) == faces(seed: 7))
        #expect(faces(seed: 7) != faces(seed: 8))
    }

    /// Переброс не возвращает уже показанную грань — и в QA-режиме тоже.
    @Test func seededPickerNeverRepeatsAFaceInADirection() throws {
        let deck = try ZerkaloDeck.load()
        var game = ZerkaloSession(deck: deck, pick: ZerkaloQA.seededPicker(seed: 42))
        game.roll()
        var seen = [game.card!.face]
        game.reroll(); seen.append(game.card!.face)
        game.reroll(); seen.append(game.card!.face)
        #expect(Set(seen).count == 3)
    }

    @Test func startPhaseArgumentJumpsToRequestedPhase() throws {
        let deck = try ZerkaloDeck.load()
        func phase(_ name: String?) -> ZerkaloSession.Phase {
            var game = ZerkaloSession(deck: deck, pick: { $0.first })
            ZerkaloQA.advance(&game, to: name)
            return game.phase
        }
        #expect(phase(nil) == .welcome)
        #expect(phase("unknown") == .welcome)
        #expect(phase("card") == .card)
        #expect(phase("action") == .action)
        #expect(phase("finished") == .finished)
    }
}
