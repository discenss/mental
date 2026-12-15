import SwiftUI
import CoreText

/// Дизайн-система Ridge — палитра, типографика, отступы, радиусы.
///
/// Отличия от Rhythmos, откуда взят визуальный язык (осознанные, см. RIDGE-IOS-PROMPT §2):
///
/// 1. **Есть тёмная тема.** В Rhythmos все 25 colorset'ов имели один universal-вариант
///    без `appearances`, и добавлять тему потом оказалось дорого. Здесь каждый цвет
///    объявлен парой light/dark прямо в коде (`Color(light:dark:)`), а не в ассетах:
///    пара видна рядом, её нельзя забыть, и она не требует правки в UI Xcode.
/// 2. **Нет мёртвых токенов.** `Done`/`Partial`/`Skipped` в Rhythmos побайтово дублировали
///    `Sage`/`Amber`/`InkDim`, а четыре `*Label`-цвета не использовались вовсе. Здесь
///    статусные цвета — функции от семантических, отдельных значений нет.
/// 3. **`@Environment(\.theme)` используется честно.** В Rhythmos ключ был объявлен, но
///    каждый компонент брал `Theme.warm` напрямую. Здесь ключ есть и работает; `Theme.warm`
///    остался значением по умолчанию, а не обходным путём.
struct Theme: Sendable {
    static let warm = Theme()

    // MARK: - Палитра
    //
    // Светлые значения — из Rhythmos (§2 брифа), приведены точно. Тёмные подобраны так,
    // чтобы сохранить тёплый характер: не чёрный, а тёплый уголь; акцент чуть светлее и
    // менее насыщен — терракота исходной яркости на тёмном фоне «звенит».

    let paper: Color
    let surface: Color
    let surfaceSecondary: Color
    let ink: Color
    let inkMuted: Color
    let inkDim: Color
    let inkWhisper: Color
    let border: Color
    let borderStrong: Color
    let terracotta: Color
    /// Семантическая пара «основное действие»: кнопки, ссылки, активная вкладка.
    /// Исходная `terracotta` (3,25:1 с белым) остаётся для декора — действию нужна
    /// глубже: белый на `action` даёт 5,68:1, на светлом краю градиента кнопки — 4,76:1.
    let action: Color
    /// Текст/иконка на заливке `action` (в тёмной теме — тёмный, а не белый).
    let onAction: Color
    /// Светлый край градиента основной кнопки (перепад очень мягкий).
    let actionLift: Color
    /// Мягкий терракотовый фон для небольших выделений.
    let actionSubtle: Color
    /// Объёмная грань во вступлении «Сегодня» (только декор).
    let facetLight: Color
    let facetHighlight: Color
    let facetMid: Color
    let facetEdge: Color
    let facetLine: Color
    let sage: Color
    let dustyBlue: Color
    let amber: Color
    let safety: Color

    private init() {
        // «Тёплый обзор» (v3): кремовый фон, графит, глубокая терракота действия.
        paper            = Color(light: 0xF8F5EF, dark: 0x171513)
        surface          = Color(light: 0xFFFDF9, dark: 0x201D1A)
        surfaceSecondary = Color(light: 0xF1EBE2, dark: 0x2A2622)
        ink              = Color(light: 0x352D2A, dark: 0xF2EDE6)
        inkMuted         = Color(light: 0x73665E, dark: 0xB5ADA4)
        // inkDim — только для неважного/декоративного (подсказки, выключенное):
        // на светлом фоне даёт < 4,5:1, смысловой текст им не набираем.
        inkDim           = Color(light: 0x9B958F, dark: 0x8A837B)
        inkWhisper       = Color(light: 0xD1CCC5, dark: 0x4A443E)
        border           = Color(light: 0xE5DCD1, dark: 0x322D28)
        borderStrong     = Color(light: 0xC8C2BA, dark: 0x4A443E)
        terracotta       = Color(light: 0xC97B5A, dark: 0xD98F6E)
        action           = Color(light: 0x96563F, dark: 0xD98F6E)
        onAction         = Color(light: 0xFFFFFF, dark: 0x241A14)
        actionLift       = Color(light: 0xA26346, dark: 0xE39E7F)
        actionSubtle     = Color(light: 0xEEE0D3, dark: 0x362820)
        facetLight       = Color(light: 0xE6D8C5, dark: 0x3B322B)
        facetHighlight   = Color(light: 0xF5EDE0, dark: 0x4A3F36)
        facetMid         = Color(light: 0xD9BFA0, dark: 0x5C4A3A)
        facetEdge        = Color(light: 0xBE9C77, dark: 0x7A6248)
        facetLine        = Color(light: 0xB68B58, dark: 0x9C7B52)
        sage             = Color(light: 0x7A8B73, dark: 0x93A48B)
        dustyBlue        = Color(light: 0x7B8FA8, dark: 0x93A6BD)
        amber            = Color(light: 0xD9A05B, dark: 0xE0AE72)
        safety           = Color(light: 0xB4574A, dark: 0xD4796B)
    }

    // MARK: - Статусные цвета (§2.6: не заводим дублирующий слой токенов)

    /// Статус задания: Сделано / Частично / Не сделано.
    func statusColor(_ status: TaskStatus) -> Color {
        switch status {
        case .done:    return sage
        case .partial: return amber
        case .notDone: return inkDim
        }
    }

    /// Зона недели GREEN / YELLOW / RED (§7.2 архитектуры).
    func zoneColor(_ zone: Zone) -> Color {
        switch zone {
        case .green:  return sage
        case .yellow: return amber
        case .red:    return safety
        }
    }

    // MARK: - Типографика
    //
    // Две гарнитуры «Тёплого обзора» (v3): Cormorant Garamond — заголовки, знак Verge и
    // номера шагов; Manrope — интерфейс и длинное чтение. Rounded остаётся для чисел.
    // Все шрифты заданы через `relativeTo:`, поэтому масштабируются с Dynamic Type; если
    // файл шрифта не подключён, система подставит свой — без падения и без обрезки.

    struct Fonts: Sendable {
        // PostScript-имена из файлов в Resources/Fonts (регистрация — UIAppFonts).
        private static let displayMedium = "CormorantGaramond-Medium"
        private static let displaySemibold = "CormorantGaramond-SemiBold"
        private static let uiRegular = "Manrope-Regular"
        private static let uiMedium = "Manrope-Medium"
        private static let uiSemibold = "Manrope-SemiBold"

        /// Заголовок в стиле Cormorant. Cormorant визуально мельче системного шрифта того же
        /// кегля, поэтому размеры прежних вызовов (26, 24, 22…) слегка увеличены.
        func displaySerif(_ size: CGFloat = 28) -> Font {
            .custom(Self.displayMedium, size: size * 1.15, relativeTo: .title)
        }

        var calendarMonth: Font { .custom(Self.displaySemibold, size: 26, relativeTo: .title2) }
        /// Cormorant defaults to old-style numerals. Lining figures give the grid
        /// a common baseline and tabular figures centre two-digit dates evenly.
        func calendarDay(size: CGFloat) -> Font {
            let features: [[UIFontDescriptor.FeatureKey: Int]] = [
                [.type: kNumberCaseType, .selector: kUpperCaseNumbersSelector],
                [.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector]
            ]
            let descriptor = UIFontDescriptor(name: Self.displaySemibold, size: size)
                .addingAttributes([.featureSettings: features])
            return Font(UIFont(descriptor: descriptor, size: size))
        }

        var titleL: Font { .custom(Self.uiMedium, size: 24, relativeTo: .title2) }
        var titleM: Font { .custom(Self.uiMedium, size: 22, relativeTo: .title3) }
        var titleS: Font { .custom(Self.uiMedium, size: 17, relativeTo: .headline) }

        var body: Font { .custom(Self.uiRegular, size: 15, relativeTo: .body) }
        var bodyEmphasized: Font { .custom(Self.uiMedium, size: 15, relativeTo: .body) }
        var bodySerif: Font { .system(size: 15, design: .serif).italic() }
        /// Текст карточек-чтения (фокус/задание дня и т.п.). Длинное чтение набираем
        /// Manrope, не Cormorant.
        var bodyReading: Font { .custom(Self.uiRegular, size: 16, relativeTo: .body) }

        var caption: Font { .custom(Self.uiRegular, size: 13, relativeTo: .footnote) }
        var labelS: Font { .custom(Self.uiMedium, size: 12, relativeTo: .caption) }
        var labelUppercase: Font { .custom(Self.uiSemibold, size: 12, relativeTo: .caption) }
        var tab: Font { .system(size: 10, weight: .medium) }

        // Экран «Сегодня» (v3)
        /// Словесный знак Verge в шапке.
        var brand: Font { .custom(Self.displaySemibold, size: 34, relativeTo: .title) }
        /// Название дня — центр композиции.
        var dayTitle: Font { .custom(Self.displayMedium, size: 49, relativeTo: .largeTitle) }
        /// Для узких экранов (iPhone SE, mini): длинные слова названия дня не переносятся посреди слова.
        var dayTitleCompact: Font { .custom(Self.displayMedium, size: 41, relativeTo: .largeTitle) }
        /// Заголовки секций («Практика дня», «Задание на сегодня»).
        var sectionTitle: Font { .custom(Self.displayMedium, size: 29, relativeTo: .title) }
        /// Собственное название практики внутри карточки.
        var practiceName: Font { .custom(Self.displayMedium, size: 24, relativeTo: .title2) }
        /// Номер шага 01/02 — декоративная метка.
        var stepNumber: Font { .custom(Self.displayMedium, size: 30, relativeTo: .title) }
        var stepTitle: Font { .custom(Self.uiSemibold, size: 15, relativeTo: .body) }
        /// Фокус дня под названием и анонс практики.
        var lead: Font { .custom(Self.uiRegular, size: 15, relativeTo: .callout) }
        /// Полный текст практики.
        var longRead: Font { .custom(Self.uiRegular, size: 17, relativeTo: .body) }
        var buttonLabel: Font { .custom(Self.uiSemibold, size: 16, relativeTo: .body) }
        var routeLabel: Font { .custom(Self.uiMedium, size: 12, relativeTo: .caption) }

        var numericL: Font { .system(size: 28, weight: .medium, design: .rounded) }
        var numericM: Font { .system(size: 17, weight: .medium, design: .rounded) }
    }

    let font = Fonts()

    // MARK: - Отступы

    struct Spacing: Sendable {
        let xs: CGFloat = 4
        let s: CGFloat = 8
        let m: CGFloat = 12
        let l: CGFloat = 16
        let xl: CGFloat = 20
        let section: CGFloat = 24
        let xxl: CGFloat = 28
        let safeTop: CGFloat = 12
    }

    let spacing = Spacing()

    // MARK: - Радиусы

    struct Corners: Sendable {
        let card: CGFloat = 14
        let cardLarge: CGFloat = 16
        let button: CGFloat = 12
        /// Поверхность практики.
        let practice: CGFloat = 18
        let input: CGFloat = 12
        /// Для «таблеток» на практике используется `Capsule()`; значение — для рамок.
        let pill: CGFloat = 100
    }

    let corners = Corners()
}

// MARK: - Color с парой light/dark

extension Color {
    /// Цвет с явными вариантами для светлой и тёмной темы.
    ///
    /// Пара задаётся здесь, а не в ассетах: оба значения видны рядом, и нельзя добавить
    /// цвет, забыв тёмный вариант, — ровно та ошибка, что случилась в Rhythmos.
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(rgbHex: dark)
                : UIColor(rgbHex: light)
        })
    }
}

extension UIColor {
    fileprivate convenience init(rgbHex hex: UInt32) {
        self.init(
            red:   CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue:  CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Environment

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.warm
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Модификаторы

extension View {
    /// 11pt medium, uppercase, tracking 0.5 — заголовок секции.
    func labelUppercase() -> some View {
        self
            .font(Theme.warm.font.labelUppercase)
            .tracking(0.5)
            .textCase(.uppercase)
    }
}
