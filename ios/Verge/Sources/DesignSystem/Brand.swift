import SwiftUI

// Фирменные элементы «Тёплого обзора» (v3): шапка с знаком Verge и объёмная грань
// во вступлении экрана «Сегодня». Всё — вектор (Shape/градиенты), без картинок.
// Знак и грань — декор: из VoiceOver скрыты, смысл несут подписи.

// MARK: - Шапка

/// Shared title for the three personal tabs. The home screen has its own pinned BrandBar.
struct VergePageTitle: View {
    let title: LocalizedStringKey
    @Environment(\.theme) private var t

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                VergeMark(size: 23)
                Text(verbatim: "Verge").font(t.font.displaySerif(21))
            }.accessibilityElement(children: .combine)
            Text(title)
                .font(t.font.displaySerif(31))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(t.ink)
        .padding(.leading, 4)
    }
}

/// Компактная шапка экрана «Сегодня»: знак + слово Verge слева, название маршрута справа,
/// тонкий разделитель снизу. Закреплена над лентой (не скроллится) и заменяет большой
/// градиентный `HeroHeader` на активном экране дня.
struct BrandBar: View {
    /// Название маршрута из данных (`nil` — маршрут не выбран, справа пусто).
    let routeName: String?

    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var wordmark: some View {
        HStack(spacing: t.spacing.s) {
            VergeMark()
            Text(verbatim: "Verge")
                .font(t.font.brand)
                .foregroundStyle(t.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Verge"))
    }

    @ViewBuilder
    private var route: some View {
        if let routeName, !routeName.isEmpty {
            Text(routeName)
                .font(t.font.routeLabel)
                .tracking(1.0)
                .textCase(.uppercase)
                .foregroundStyle(t.inkMuted)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // тесная горизонтальная группа на больших размерах раскладывается вертикально
                VStack(alignment: .leading, spacing: t.spacing.xs) {
                    wordmark
                    route
                }
            } else {
                HStack(alignment: .center, spacing: t.spacing.m) {
                    wordmark
                    Spacer(minLength: t.spacing.s)
                    route
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, t.spacing.section)
        .padding(.top, t.spacing.xs)
        .padding(.bottom, t.spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(t.paper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(t.border).frame(height: 0.5)
        }
    }
}

// MARK: - Объёмная грань

/// Светлая объёмная грань справа от названия дня. Только декор: располагается внутри
/// собственного фрейма и растворяется книзу — с текстом не пересекается (вызывающий код
/// резервирует под неё место справа от заголовка и скрывает её на крупных размерах шрифта).
struct FacetArt: View {
    @Environment(\.theme) private var t

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // основная плоскость: арка с острой гранью-бликом
            UnevenRoundedRectangle(topLeadingRadius: 62, bottomLeadingRadius: 0,
                                   bottomTrailingRadius: 0, topTrailingRadius: 48,
                                   style: .continuous)
                .fill(LinearGradient(
                    stops: [
                        .init(color: t.facetLight, location: 0.0),
                        .init(color: t.facetHighlight, location: 0.38),
                        .init(color: t.facetEdge, location: 0.39),
                        .init(color: t.facetMid, location: 0.43),
                        .init(color: t.facetHighlight, location: 0.68),
                        .init(color: t.facetLight, location: 1.0)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 92, height: 118)
                .shadow(color: t.ink.opacity(0.07), radius: 9, x: -5, y: 6)

            // тонкая линия по грани
            Rectangle()
                .fill(LinearGradient(colors: [.clear, t.facetLine, t.facetHighlight],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 1, height: 96)
                .offset(x: -44, y: 18)
        }
        .rotationEffect(.degrees(14))
        .frame(width: 124, height: 128, alignment: .topTrailing)
        // растворяется книзу, чтобы не упираться в абзац под заголовком
        .mask(
            LinearGradient(stops: [.init(color: .black, location: 0.0),
                                   .init(color: .black, location: 0.62),
                                   .init(color: .clear, location: 1.0)],
                           startPoint: .top, endPoint: .bottom)
        )
        .accessibilityHidden(true)
    }
}

#Preview("Шапка и грань") {
    VStack(spacing: 0) {
        BrandBar(routeName: "Тревога")
        ZStack(alignment: .topTrailing) {
            Theme.warm.paper
            FacetArt()
        }
    }
    .environment(\.theme, .warm)
}
