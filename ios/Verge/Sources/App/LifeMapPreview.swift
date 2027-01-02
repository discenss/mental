#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Interactive simulator run. Personal answers and the sample have separate stores.
/// No API calls, profile changes or JWTs, even when started again from the home screen.
struct LifeMapPreview: View {
    @Environment(\.theme) private var t
    @Environment(\.scenePhase) private var phase
    @State private var sample = true
    @State private var session: LifeMapSession?
    @State private var failed = false
    @State private var program = false

    static var requested: Bool {
        #if LIFE_MAP_PREVIEW
        true
        #else
        ProcessInfo.processInfo.arguments.contains("-verge_map_preview")
        #endif
    }

    var body: some View {
        Group {
            if let session {
                LifeMapNavigation(map: session, onFinish: nil, switchExample: {
                    session.cancelReflection()
                    session.flush()
                    if !session.saveFailed { load(example: !sample) }
                }, example: sample) { program = true }
                    .id(sample)
            } else if failed {
                Button("Открыть карту ещё раз") { load(example: sample) }
            } else { ProgressView() }
        }
        .background(t.paper)
        .font(t.font.body)
        .foregroundStyle(t.ink)
        .tint(t.action)
        .onAppear { if session == nil { load(example: true) } }
        .onChange(of: phase) { _, state in if state != .active { session?.flush() } }
        .alert("Тестовый запуск", isPresented: $program) {
            Button("К карте") { session?.home(.portrait) }
        } message: { Text("Программа выбрана в демо. Запись на реальную программу не выполнялась.") }
    }

    private func load(example: Bool) {
        do {
            let mock = MockAPI()
            mock.mapProvider = "demo"
            mock.mapReply = Self.reply
            let compare = example && ProcessInfo.processInfo.arguments.contains("-verge_compare_preview")
            let run = compare ? "-changes-v1" : ProcessInfo.processInfo.environment["VERGE_MAP_TEST_RUN"] ?? ""
            let file = LifeMapFile(userID: example ? 1 : 2, server: "simulator-preview" + run)
            let next = try LifeMapSession(file: file, api: mock)
            if compare && !next.book.started {
                next.book.started = true
                for (n, words) in [(3, "Думаю, что обо мне подумают, если откажусь."),
                                   (14, "Мне трудно попросить, чтобы меня подменили на работе."),
                                   (15, "Боюсь отказать, даже когда у меня другие планы.")] {
                    next.book.drafts[n] = .init(words: words)
                    next.book.commit(n, kind: .words, now: .now.addingTimeInterval(-42 * 86400))
                }
                next.book.captureStart(.init(enrollmentId: 1, module: "BOUND", name: "Личные границы · пример",
                                             status: .active, week: 1, day: 1, mode: "normal"))
                next.book.programs?[1]?.completed = true
                next.book.startRound(1, entry: false)
                for (n, words) in [(3, "Я сама выбираю. Спрашиваю себя, хочу ли я этого, и только потом отвечаю."),
                                   (14, "Мне помогают друзья. Теперь я могу попросить о подмене заранее."),
                                   (15, "Мне важно, что он чувствует. Но теперь я могу сказать нет и объяснить почему.")] {
                    next.book.drafts[n] = .init(words: words)
                    next.book.commit(n, kind: .words)
                }
                next.flush()
            }
            if example && !next.book.started {
                next.book.started = true
                for (i, area) in next.book.guide.areas.enumerated() {
                    let values: [(LifeMapMark.Satisfaction, LifeMapMark.Concern)] = [
                        (.content, .calm), (.content, .anxious), (.unhappy, .worry),
                        (.content, .calm), (.mixed, .worry), (.content, .calm),
                        (.content, .calm), (.unhappy, .anxious), (.mixed, .calm)
                    ]
                    guard i < values.count else { break }
                    var mark = LifeMapMark(area.id)
                    (mark.satisfaction, mark.concern) = values[i]
                    next.book.marks.append(mark)
                }
                for (n, words, tone) in [(1, "Утром мы с сыном приготовили завтрак. Мне было хорошо рядом с ним.", MapSignal.Tone.resource),
                                          (6, "Весь день ругал себя за одну ошибку.", .strain),
                                          (8, "На работе боюсь разочаровать коллег.", .strain),
                                          (12, "Прогулка помогает мне отвлечься.", .resource),
                                          (14, "Мне трудно попросить, чтобы меня выслушали.", .strain),
                                          (15, "Мне трудно сказать нет, когда просят задержаться после работы.", .strain),
                                          (19, "Впервые спокойно отказался. Мне это понравилось.", .resource)] {
                    next.book.drafts[n] = .init(words: words)
                    next.book.commit(n, kind: .words, reading: .init(provider: "demo", signals: [
                        MapSignal(area: "theme", tone: tone)]))
                }
                next.flush()
            }
            if example && next.book.hasDrawing { next.tab = .portrait }
            if compare { next.path = [.changes(1)] }
            session = next
            sample = example
        } catch { failed = true }
    }

    nonisolated static func reply(_ turn: MapTurn) -> MapReflection {
        let text = (turn.detail ?? turn.answer).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if turn.detail == nil && ["нормально", "нормально.", "всё нормально", "все нормально"].contains(text) {
            return .init(action: .clarify, followUp: "Что для тебя значит «нормально» в этот момент?")
        }
        if turn.detail == nil && ["хорошо", "по-разному", "обычно", "как всегда"].contains(text) {
            return .init(action: .clarify, followUp: "Вспомни один такой случай. Что тогда произошло?")
        }
        // A tiny set of explicit sample phrases for QA. Never used in the live API.
        var signals: [MapSignal] = []
        if text.contains("люблю работу") { signals.append(.init(area: "work", tone: .resource)) }
        if text.contains("тревожусь из-за сроков") { signals.append(.init(area: "work", tone: .strain)) }
        if text.contains("отдых помогает") { signals.append(.init(area: "rest", tone: .resource)) }
        return .init(action: .map, signals: signals)
    }
}
#endif
