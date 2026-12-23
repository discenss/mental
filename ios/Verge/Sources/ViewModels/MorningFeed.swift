import Foundation

/// Элемент утренней ленты экрана «Сегодня».
///
/// Фокус дня сюда не входит: он стал абзацем вступления (см. `TodayView.dayIntro`),
/// а не отдельной карточкой.
enum MorningItem: Identifiable {
    case block(DayStep)
    case intent(DayStep)
    case task(DayTask)
    case audio(DayStep)
    case text(DayStep)
    case note

    /// Стабильный id для `ForEach`. У практики он включает код и номер части: при смене дня
    /// карточка пересоздаётся, и состояние раскрытия не переезжает на другую практику.
    var id: String {
        switch self {
        case .block(let s):  return "block-\(s.id)"
        case .intent(let s): return "intent-\(s.id)"
        case .task:          return "task"
        case .audio(let s):  return "audio-\(s.code ?? "")"
        case .text(let s):   return "text-\(s.code ?? "")-\(s.part ?? 0)"
        case .note:          return "note"
        }
    }
}

/// Порядок утренней ленты. Вынесен из вью, чтобы его можно было проверить тестом.
enum MorningFeed {
    /// Точки вставки авторских блоков v2 (`DayStep.at`) значат следующее:
    /// `week_start` — начало недели; `before_task` — прямо перед заданием; `after_task` —
    /// прямо после задания; `after_audio` — прямо после практики. Порядок блоков внутри
    /// одной точки — как пришёл с бэкенда.
    ///
    /// Обычный день v2 с текстовой практикой (без аудио, не день 7):
    /// начало недели → вопросы настройки → **практика** → `after_audio` → `before_task` →
    /// **задание** → `after_task` → заметка. Так задание, которое ссылается на «пример из
    /// текста», идёт после текста.
    ///
    /// Все остальные дни (v1, день с аудио, день 7) сохраняют прежний порядок:
    /// `week_start`/`before_task` → вопросы настройки → задание → `after_task` → аудио →
    /// текст → `after_audio` → заметка.
    static func items(steps: [DayStep], isV2: Bool, day: Int?) -> [MorningItem] {
        let allBlocks = steps.filter(\.isBlock)
        func blocks(at places: Set<String>) -> [MorningItem] {
            allBlocks.filter { places.contains($0.at ?? "") }.map(MorningItem.block)
        }

        let intents = steps.filter { $0.kind == .info && !$0.isBlock && $0.question != nil }
            .map(MorningItem.intent)

        var taskItems: [MorningItem] = []
        if let task = steps.first(where: { $0.kind == .focustask })?.task, !task.isEmpty {
            taskItems.append(.task(task))
        }

        var audioItems: [MorningItem] = []
        if let audio = steps.first(where: { $0.kind == .audio }), audio.code != nil || audio.available == false {
            audioItems.append(.audio(audio))
        }
        var textItems: [MorningItem] = []
        if let text = steps.first(where: { $0.kind == .text }), text.code != nil {
            textItems.append(.text(text))
        }

        let practiceFirst = isV2 && !textItems.isEmpty && audioItems.isEmpty && day != 7

        var items: [MorningItem]
        if practiceFirst {
            items = blocks(at: ["week_start"])
            items += intents
            items += textItems
            items += blocks(at: ["after_audio"])
            items += blocks(at: ["before_task"])
            items += taskItems
            items += blocks(at: ["after_task"])
        } else {
            items = blocks(at: ["week_start", "before_task"])
            items += intents
            items += taskItems
            items += blocks(at: ["after_task"])
            items += audioItems
            items += textItems
            items += blocks(at: ["after_audio"])
        }
        items.append(.note)
        return items
    }
}
