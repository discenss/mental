import Foundation

/// One broad answer can support several programmes. No answer removes a programme.
/// Rebuilding from the prefix keeps editing and going back deterministic.
struct ProgramMatch {
    struct Answer: Equatable {
        let words: String
        let codes: [String]
        var ownWords = false
        static let skipped = Answer(words: "", codes: [])

        static func free(_ text: String) -> Answer {
            let matches = MapLanguage.fragments([text]).flatMap { $0.topics.compactMap(\.goal) }
            return Answer(words: text, codes: Array(Set(matches)).sorted(), ownWords: true)
        }
    }

    struct Question {
        let text: String
        let options: [Answer]

        init(_ text: String, _ choices: [(String, String)]) {
            self.text = text
            options = choices.map { Answer(words: $0.0, codes: $0.1.split(separator: " ").map(String.init)) }
        }
    }

    struct Candidate {
        let code: String
        let evidence: [Answer]
        let weight: Int
        let mapSource: String?

        func quotes(includeExample: Bool) -> [Answer] {
            guard let last = evidence.last else { return [] }
            if includeExample, let first = evidence.first, first.words != last.words { return [first, last] }
            return [last]
        }
    }

    private(set) var answers: [Answer] = []
    var mapHints: [String: String] = [:]
    static let codes = ["ANX", "BURN", "REAL", "BOUND", "PARA", "RIGHT", "SELF", "PROCR", "VOPREKI", "LIFE"]

    static let opening: [Question] = [
        Question("Вспомни последнюю неделю. К какому моменту ты чаще всего возвращаешься мыслями?", [
            ("К делу, за которое долго не мог взяться", "PROCR ANX"),
            ("К разговору, в котором промолчал о важном", "BOUND PARA"),
            ("К вечеру, когда уже ничего не хотелось", "BURN REAL"),
            ("К своей реакции, о которой теперь жалею", "VOPREKI SELF"),
            ("К решению, которое как будто приняли за меня", "LIFE RIGHT")
        ]),
        Question("У тебя неожиданно освободился вечер. Что скорее всего помешает провести его по-своему?", [
            ("Кто-нибудь попросит помочь, а я соглашусь", "BOUND BURN"),
            ("Буду мысленно продолжать разговор с близким", "PARA ANX"),
            ("Мне трудно понять, что меня сейчас увлечёт", "LIFE REAL"),
            ("Я опять выберу то, чего от меня ждут", "RIGHT VOPREKI"),
            ("Буду ругать себя за то, что так и не начал", "SELF PROCR")
        ]),
        Question("Когда день идёт наперекосяк, какая мысль тебе особенно знакома?", [
            ("«Надо ещё раз всё проверить»", "ANX SELF"),
            ("«Почему мы опять об этом спорим?»", "PARA VOPREKI"),
            ("«Зачем я вообще на это согласился?»", "BOUND LIFE"),
            ("«У меня нет сил даже начать»", "PROCR BURN"),
            ("«Раньше мне это подходило. А теперь?»", "RIGHT REAL")
        ]),
        Question("Что тебе труднее всего сказать вслух, даже когда хочется?", [
            ("«Я не готов это на себя брать»", "BOUND RIGHT"),
            ("«Мне сейчас нужна помощь»", "BURN SELF"),
            ("«Я хочу, чтобы мы попробовали по-другому»", "LIFE PARA"),
            ("«Я боюсь, что опять поступлю по-старому»", "ANX VOPREKI"),
            ("«Я уже не помню, зачем взялся за это дело»", "REAL PROCR")
        ]),
        Question("Если через месяц станет легче, по какому изменению ты это заметишь?", [
            ("Смогу сказать «нет» без долгих переживаний", "BOUND ANX"),
            ("В привычном споре сумею услышать и себя", "PARA SELF"),
            ("Начну действовать, даже если раньше всё время откладывал", "PROCR VOPREKI"),
            ("Появятся силы на то, что по-настоящему интересно", "BURN REAL"),
            ("Смогу выбирать, каким человеком хочу быть", "RIGHT LIFE")
        ])
    ]

    // The first follow-up checks a concrete situation against the leading theme.
    static let probes: [String: Question] = [
        "ANX": Question("Представь, что важное сообщение уже отправлено. Что происходит, пока нет ответа?", [
            ("Перечитываю и перебираю возможные последствия", "ANX"),
            ("Нахожу, за что себя упрекнуть", "SELF"),
            ("Не могу переключиться на следующее дело", "PROCR")]),
        "BURN": Question("Вспомни день, когда удалось отдохнуть. Что было на следующее утро?", [
            ("Мне всё ещё не хватало сил", "BURN"), ("Силы были, но ничто не увлекало", "REAL"),
            ("Я уже думал о том, что может пойти не так", "ANX")]),
        "REAL": Question("Когда в последний раз появилось время для любимого занятия, что ты заметил?", [
            ("Я мог заняться им, но уже не тянуло", "REAL"), ("Очень хотелось, но сил не было", "BURN"),
            ("Не понимал, мне ли это вообще нужно", "LIFE")]),
        "BOUND": Question("Тебя просят об услуге, которая меняет твои планы. В какой момент становится трудно?", [
            ("Когда нужно сказать «нет»", "BOUND"), ("Позже, когда на свои дела уже нет сил", "BURN"),
            ("Когда пытаюсь понять, чего хочу сам", "LIFE")]),
        "PARA": Question("Вспомни последний непростой разговор с партнёром. Что в нём хотелось бы изменить?", [
            ("Перестать ходить по кругу и договориться", "PARA"), ("Сказать, что для меня неприемлемо", "BOUND"),
            ("Не срываться в знакомую реакцию", "VOPREKI")]),
        "RIGHT": Question("Если завтра от тебя перестанут ждать привычной роли, что будет труднее всего?", [
            ("Понять, кто я без этой роли", "RIGHT"), ("Разобраться, чего мне хочется", "LIFE"),
            ("Справиться с сомнениями в себе", "SELF")]),
        "SELF": Question("Вспомни недавнюю ошибку. Что осталось с тобой дольше всего?", [
            ("То, как жёстко я с собой разговаривал", "SELF"), ("Беспокойство о последствиях", "ANX"),
            ("Досада, что опять сделал то же самое", "VOPREKI")]),
        "PROCR": Question("Вспомни дело, которое давно ждёт. Что происходит, когда ты садишься за него?", [
            ("Нахожу десяток других дел", "PROCR"), ("Беспокоюсь, что всё испорчу", "ANX"),
            ("Мне не хватает сил даже на первый шаг", "BURN")]),
        "VOPREKI": Question("Что происходит, когда ты решаешь в этот раз поступить иначе?", [
            ("Замечаю привычную реакцию уже после", "VOPREKI"), ("Боюсь кого-то подвести и соглашаюсь", "BOUND"),
            ("Так и не перехожу от решения к делу", "PROCR")]),
        "LIFE": Question("Если бы никто не узнал о твоём решении, что изменилось бы?", [
            ("Мне было бы проще выбрать то, чего хочу я", "LIFE"), ("Я мог бы выйти из привычной роли", "RIGHT"),
            ("Мне всё равно было бы трудно найти что-то интересное", "REAL")])
    ]

    private static let goals = (try? LifeMapGuide.load().goals) ?? []
    private static let followUps = [
        "В какой момент тебе особенно пригодилась бы поддержка?",
        "Представь, что ты можешь изменить одно привычное действие. С чего начнёшь?",
        "Что тебе сейчас больше всего мешает сделать этот шаг?",
        "К какому результату ты хочешь вернуться через неделю?"
    ]
    private static let contrasts: [String: [String]] = [
        "ANX": ["Когда приходится ждать в неизвестности", "Оставлю одну проверку вместо пяти", "Мысли о том, что может случиться", "Я могу спокойно дождаться ответа"],
        "BURN": ["Когда к вечеру не остаётся сил", "Остановлюсь до того, как совсем устану", "Усталость, которая накапливается каждый день", "Мне хватает сил и на жизнь после работы"],
        "REAL": ["Когда привычные занятия больше не радуют", "Выделю время на то, что вызывает любопытство", "Мне почти ничто не интересно", "Я снова жду чего-то с интересом"],
        "BOUND": ["Когда хочу отказать и не решаюсь", "Возьму паузу перед тем, как соглашаться", "Страх обидеть человека отказом", "Я сохранил время для своих планов"],
        "PARA": ["Когда разговор с партнёром переходит в спор", "Скажу партнёру, чего мне не хватает", "Мы перестаём слышать друг друга", "Мы с партнёром договорились о важном"],
        "RIGHT": ["Когда тесно в роли, к которой все привыкли", "Попробую побыть собой за пределами своей роли", "Страшно потерять привычную роль", "Я лучше понимаю, кем хочу быть сейчас"],
        "SELF": ["Когда ругаю себя за ошибку", "Попробую сказать себе то же, что сказал бы другу", "Внутренний голос, который меня обесценивает", "После ошибки я умею себя поддержать"],
        "PROCR": ["Когда долго не удаётся начать дело", "Начну с одного маленького действия", "Постоянно переключаюсь на другое", "Я приступил к делу, которое откладывал"],
        "VOPREKI": ["Когда поступаю совсем не так, как решил", "Сделаю паузу перед привычной реакцией", "Действую по привычке, не успев подумать", "Я заметил момент, когда можно поступить иначе"],
        "LIFE": ["Когда чужие планы вытесняют мои", "Сначала спрошу себя, чего я хочу", "Трудно отличить своё желание от чужого ожидания", "Я сделал выбор по своему желанию"]
    ]

    var ranking: [Candidate] {
        let candidates = Self.codes.map { code in
            let evidence = answers.filter { $0.codes.contains(code) }
            let points = evidence.reduce(0) { $0 + ($1.codes.count == 1 ? 2 : 1) }
            return Candidate(code: code, evidence: evidence,
                             weight: points + (mapHints[code] == nil ? 0 : 1), mapSource: mapHints[code])
        }
        return candidates.sorted { a, b in
            if a.weight != b.weight { return a.weight > b.weight }
            // For an even score prefer the most recently mentioned theme.
            return (answers.lastIndex { $0.codes.contains(a.code) } ?? -1)
                > (answers.lastIndex { $0.codes.contains(b.code) } ?? -1)
        }
    }

    var next: Question? {
        let n = answers.count
        if n < Self.opening.count { return Self.opening[n] }
        let order = ranking
        let lead = order[0], other = order[1]
        if n >= 10 { return nil }
        if n >= 7, lead.evidence.count >= 3, lead.weight >= other.weight + 2,
           answers.suffix(2).contains(where: { $0.codes.contains(lead.code) }) { return nil }
        if n == 5 && lead.weight > other.weight { return Self.probes[lead.code] }
        if n == 5 {
            return Question("Если выбрать одну цель на ближайшее время, что тебе ближе?",
                            order.prefix(4).compactMap { item in
                Self.goals.first { $0.code == item.code }.map { ($0.title, item.code) }
            })
        }
        let index = n - 6
        return Question(Self.followUps[index], order.prefix(n == 6 ? 4 : 3).compactMap { item in
            Self.contrasts[item.code].map { ($0[index], item.code) }
        })
    }

    var recommendations: [Candidate] {
        guard next == nil, answers.filter({ !$0.codes.isEmpty }).count >= 2 else { return [] }
        let supported = ranking.filter { !$0.evidence.isEmpty }
        guard let first = supported.first, first.evidence.count >= 2 else { return [] }
        return Array(supported.prefix(2))
    }

    mutating func record(_ answer: Answer) {
        guard next != nil else { return }
        answers.append(answer)
    }

    @discardableResult mutating func previous() -> Answer? { answers.popLast() }

    static func hints(from book: LifeMapBook) -> [String: String] {
        guard !book.isRepeating else { return [:] }
        var result: [String: String] = [:]
        for area in book.areas where book.latestMark(area.id)?.needsAttention == true {
            for code in area.goals { result[code] = "По твоей отметке в карте стоит присмотреться к сфере «\(area.name)»." }
        }
        for finding in book.insights.visible where finding.decision == true || (!finding.isComparison && finding.repeated) {
            if let code = finding.goal?.code { result[code] = "В твоей карте эта тема есть в ответах № \(finding.numbers)." }
        }
        return result
    }
}
