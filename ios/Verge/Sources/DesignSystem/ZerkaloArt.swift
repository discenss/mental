import SwiftUI

// Графика игры «Зеркало»: знаки шести направлений и знак финала.
// Вектор (Shape + токены темы), без картинок: подстраивается под светлую и тёмную тему.
// Только декор — из VoiceOver скрыт; смысл несут заголовки и подписи.

/// Линии знака направления. Координаты — в единичном квадрате.
private struct GlyphLines: Shape {
    let direction: Int

    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        /// Дуга окружности ломаной: углы в градусах, ось Y вниз (как в экранных координатах).
        func arc(_ path: inout Path, center: CGPoint, radius: CGFloat, from: Double, to: Double) {
            let steps = 48
            for i in 0...steps {
                let a = (from + (to - from) * Double(i) / Double(steps)) * .pi / 180
                let pt = CGPoint(x: center.x + radius * CGFloat(cos(a)), y: center.y + radius * CGFloat(sin(a)))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
        }
        let side = min(rect.width, rect.height)
        var path = Path()
        switch direction {
        case 1: // «Моя ситуация» — взгляд: окружность и линия горизонта
            arc(&path, center: p(0.5, 0.5), radius: side * 0.40, from: 0, to: 360)
            path.move(to: p(0.10, 0.62)); path.addLine(to: p(0.90, 0.62))
        case 2: // «Моя реакция» — круги от точки
            for r in [0.26, 0.48, 0.70] as [CGFloat] {
                arc(&path, center: p(0.16, 0.84), radius: side * r, from: -90, to: 0)
            }
        case 3: // «Мой привычный сценарий» — замкнутый круг
            arc(&path, center: p(0.5, 0.5), radius: side * 0.34, from: 0, to: 360)
        case 4: // «Мой новый сценарий» — круг размыкается и уходит вправо
            arc(&path, center: p(0.40, 0.56), radius: side * 0.30, from: 30, to: 320)
            path.addLine(to: p(0.95, 0.56 - 0.30 * CGFloat(sin(40 * Double.pi / 180))))
        case 5: // «Что для меня главное» — кольца вокруг центра
            arc(&path, center: p(0.5, 0.5), radius: side * 0.40, from: 0, to: 360)
            arc(&path, center: p(0.5, 0.5), radius: side * 0.24, from: 0, to: 360)
        default: // «Мой выбор» — развилка
            path.move(to: p(0.5, 0.92)); path.addLine(to: p(0.5, 0.56))
            path.move(to: p(0.5, 0.56)); path.addCurve(to: p(0.22, 0.14), control1: p(0.5, 0.34), control2: p(0.24, 0.36))
            path.move(to: p(0.5, 0.56)); path.addCurve(to: p(0.78, 0.14), control1: p(0.5, 0.34), control2: p(0.76, 0.36))
        }
        return path
    }
}

/// Акцентная точка знака.
private struct GlyphAccent: Shape {
    let direction: Int

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let (x, y, r): (CGFloat, CGFloat, CGFloat)
        switch direction {
        case 1: (x, y, r) = (0.50, 0.40, 0.07)
        case 2: (x, y, r) = (0.16, 0.84, 0.08)
        case 3: (x, y, r) = (0.50, 0.16, 0.07)
        case 4: (x, y, r) = (0.95, 0.56 - 0.30 * CGFloat(sin(40 * Double.pi / 180)), 0.07)
        case 5: (x, y, r) = (0.50, 0.50, 0.10)
        default: (x, y, r) = (0.78, 0.14, 0.07)
        }
        let center = CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        return Path(ellipseIn: CGRect(x: center.x - side * r, y: center.y - side * r,
                                      width: side * r * 2, height: side * r * 2))
    }
}

/// Плитка со знаком направления 1…6 (рядом с названием направления).
struct ZerkaloEmblem: View {
    let direction: Int
    @Environment(\.theme) private var t

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: t.corners.card, style: .continuous)
                .fill(LinearGradient(colors: [t.facetHighlight, t.facetLight],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            GlyphLines(direction: direction)
                .stroke(t.ink.opacity(0.85), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                .padding(12)
            GlyphAccent(direction: direction)
                .fill(t.facetLine)
                .padding(12)
        }
        .frame(width: 60, height: 60)
        .accessibilityHidden(true)
    }
}

/// Знак финала: крупный знак грани в плитке.
struct ZerkaloFinishArt: View {
    @Environment(\.theme) private var t

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: t.corners.cardLarge, style: .continuous)
                .fill(LinearGradient(colors: [t.facetHighlight, t.facetLight],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            VergeMark(size: 65)
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }
}

#Preview("Зеркало: знаки") {
    VStack(spacing: 16) {
        HStack(spacing: 12) { ForEach(1...6, id: \.self) { ZerkaloEmblem(direction: $0) } }
        ZerkaloFinishArt()
    }
    .padding()
    .background(Theme.warm.paper)
    .environment(\.theme, .warm)
}
