import Foundation

/// QA-режим «Зеркала» — чтобы другая модель (или человек) могла прогонять игру автономно.
///
/// Работает только в Debug (`#if DEBUG`); в Release/Beta все точки входа — обычное поведение.
/// Аргументы запуска (`xcrun simctl launch … ` или `XCUIApplication.launchArguments`):
///
/// - `-verge_qa_zerkalo YES` — приложение открывается на вкладке «Сегодня» с уже открытым листом игры;
/// - `-verge_qa_zerkalo_seed <число>` — кубик детерминирован: тот же seed даёт те же карты в том же порядке
///   (в новой партии последовательность начинается заново);
/// - `-verge_qa_zerkalo_phase welcome|card|action|finished` — стартовая фаза партии
///   (card — первая карта первого направления уже брошена).
///
/// Полный список идентификаторов и чек-лист приёмки — `qa/zerkalo/TESTING.md`.
enum ZerkaloQA {
    /// Новая партия: в QA-режиме — детерминированная, иначе обычная.
    static func newGame(deck: ZerkaloDeck) -> ZerkaloSession {
        #if DEBUG
        return ZerkaloSession(deck: deck, pick: pickerFromArguments() ?? { $0.randomElement() })
        #else
        return ZerkaloSession(deck: deck)
        #endif
    }

    /// Партия при открытии листа: как `newGame`, но с учётом стартовой фазы QA-режима.
    static func firstGame(deck: ZerkaloDeck) -> ZerkaloSession {
        #if DEBUG
        var session = newGame(deck: deck)
        advance(&session, to: arguments.value("verge_qa_zerkalo_phase"))
        return session
        #else
        return ZerkaloSession(deck: deck)
        #endif
    }

    /// Открывать ли игру сразу при запуске.
    static var opensClassic: Bool {
        #if DEBUG
        return arguments.value("verge_qa_zerkalo_classic") == "YES"
        #else
        return false
        #endif
    }

    static var opensGameOnLaunch: Bool {
        #if DEBUG
        return arguments.value("verge_qa_zerkalo") == "YES"
        #else
        return false
        #endif
    }

    #if DEBUG
    private static let arguments = LaunchArguments()

    private struct LaunchArguments {
        let all = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            guard let i = all.firstIndex(of: "-\(name)"), i + 1 < all.count else { return nil }
            return all[i + 1]
        }
    }

    private static func pickerFromArguments() -> (([ZerkaloDeck.Card]) -> ZerkaloDeck.Card?)? {
        guard let seed = arguments.value("verge_qa_zerkalo_seed").flatMap(UInt64.init) else { return nil }
        return seededPicker(seed: seed)
    }

    /// Выбор карты по seed (SplitMix64) — для тестов и QA-режима.
    static func seededPicker(seed: UInt64) -> ([ZerkaloDeck.Card]) -> ZerkaloDeck.Card? {
        let generator = SplitMix64(seed: seed)
        return { cards in
            guard !cards.isEmpty else { return nil }
            return cards[Int(generator.next() % UInt64(cards.count))]
        }
    }

    /// Довести партию до фазы, названной в QA-аргументе. Неизвестное имя — остаться на входе.
    static func advance(_ session: inout ZerkaloSession, to phase: String?) {
        switch phase {
        case "card": session.roll()
        case "action": session.roll(); session.goToAction()
        case "finished": session.roll(); session.goToAction(); session.finish()
        default: break
        }
    }

    private final class SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { state = seed }
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
    #endif
}
