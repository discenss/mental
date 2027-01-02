import SwiftUI

/// A small view of the landscape from the welcome screen, seen through a window.
struct ProfileWindow: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width / 160
            let arch = UnevenRoundedRectangle(topLeadingRadius: 55 * unit, topTrailingRadius: 55 * unit, style: .circular)
            ZStack {
                WelcomeLandscape()
                    .frame(width: 243 * unit, height: 126 * unit)
                    .offset(x: -14 * unit, y: 5 * unit)
                    .frame(width: 110 * unit, height: 114 * unit)
                    .clipShape(arch)
                    .overlay(arch.stroke(Color(light: 0xE3B893, dark: 0x855640), lineWidth: 4 * unit))
                    .overlay(arch.stroke(Color(light: 0xB37351, dark: 0xD2A782), lineWidth: 0.9 * unit).padding(3 * unit))
                    .position(x: 86 * unit, y: 63 * unit)
                Canvas { g, _ in
                    g.scaleBy(x: unit, y: unit)
                    stillLife(&g)
                }
                TimelineView(.animation(minimumInterval: 1.0 / 18, paused: reduce || phase != .active)) { moment in
                    let time = reduce ? 0 : moment.date.timeIntervalSinceReferenceDate
                    Canvas { g, _ in
                        g.scaleBy(x: unit, y: unit)
                        for i in 0..<2 {
                            let x = 107.0 + 8.0 * Double(i)
                            let u = sin(time * 1.6 + Double(i))
                            var steam = Path()
                            steam.move(to: .init(x: x, y: 88))
                            steam.addCurve(to: .init(x: x + u * 3, y: 68 - u * 3),
                                           control1: .init(x: x - 8 + u * 3, y: 81),
                                           control2: .init(x: x + 6, y: 78))
                            g.stroke(steam, with: .linearGradient(Gradient(colors: [.white.opacity(0.85), .clear]),
                                      startPoint: .init(x: x, y: 88), endPoint: .init(x: x, y: 66)),
                                     style: .init(lineWidth: 2, lineCap: .round))
                        }
                    }
                }
            }
        }
        .aspectRatio(160.0 / 137, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func stillLife(_ g: inout GraphicsContext) {
        let terracotta = Color(light: 0xC67048, dark: 0xBE7152)
        let ochre = Color(light: 0xE6A458, dark: 0xCF9357)
        let pine = Color(light: 0x20504B, dark: 0x2C605D)
        let olive = Color(light: 0x77935B, dark: 0x779C78)
        let cream = Color(light: 0xFFF1D7, dark: 0xE6C29C)
        func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ c: Color) {
            g.fill(Path(roundedRect: .init(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(c))
        }
        rect(14, 122, 144, 5, 2.5, Color(light: 0xB8744E, dark: 0xA16544))
        rect(8, 118, 151, 6, 2.5, Color(light: 0xE2AF7E, dark: 0xCA9567))
        rect(78, 111, 67, 9, 2, pine)
        rect(87, 113, 56, 5, 1, cream)
        rect(73, 104, 64, 8, 2, terracotta)
        rect(76, 106, 51, 4, 1, cream)
        g.stroke(Path(ellipseIn: .init(x: 119, y: 91, width: 12, height: 9)),
                 with: .color(ochre), lineWidth: 3)
        rect(96, 90, 28, 15, 7, ochre)
        rect(96, 90, 28, 5, 1, ochre)
        rect(97, 90, 26, 2, 1, cream)
        rect(98, 92, 4, 9, 2, cream.opacity(0.4))
        // Leaves have two tapered, differently lit sides.
        func leaf(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat, _ size: CGFloat, _ c: Color) {
            let radians = angle * .pi / 180
            let dx = size * sin(radians), dy = -size * cos(radians)
            for side: CGFloat in [-1, 1] {
                var p = Path()
                p.move(to: CGPoint(x: x, y: y))
                p.addQuadCurve(to: .init(x: x + dx, y: y + dy),
                               control: .init(x: x + dx * 0.52 - side * dy * 0.41,
                                              y: y + dy * 0.52 + side * dx * 0.41))
                p.closeSubpath()
                g.fill(p, with: .color(c))
                if side == 1 { g.fill(p, with: .color(.black.opacity(0.12))) }
            }
        }
        var stems = Path()
        stems.move(to: .init(x: 36, y: 103))
        stems.addQuadCurve(to: .init(x: 10, y: 56), control: .init(x: 33, y: 72))
        stems.move(to: .init(x: 37, y: 103))
        stems.addQuadCurve(to: .init(x: 48, y: 69), control: .init(x: 33, y: 79))
        g.stroke(stems, with: .color(pine), lineWidth: 1.7)
        leaf(16, 62, -27, 23, pine)
        leaf(24, 72, 4, 26, olive)
        leaf(27, 77, -65, 29, pine)
        leaf(34, 91, -79, 29, olive)
        leaf(41, 78, 32, 25, pine)
        leaf(38, 89, 68, 27, pine)
        rect(18, 92, 37, 28, 11, terracotta)
        rect(17, 90, 39, 7, 3, Color(light: 0xE48D5F, dark: 0xD7926C))
        rect(22, 99, 5, 12, 2.5, cream.opacity(0.18))
    }
}

/// The same inlet at three hours. Each time is labelled independently of the artwork.
struct ReminderLandscape: View {
    let slot: ReminderSchedule.Slot
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width / 120, y: size.height / 60)
            let dawn = slot == .morning, night = slot == .evening
            func color(_ sunrise: UInt32, _ day: UInt32, _ dusk: UInt32) -> Color {
                let hex = night ? dusk : dawn ? sunrise : day
                return Color(light: hex, dark: hex)
            }
            func disk(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ tint: Color) {
                ctx.fill(Path(ellipseIn: .init(x: x-radius, y: y-radius, width: radius*2, height: radius*2)),
                         with: .color(tint))
            }
            func hill(_ from: CGFloat, _ to: CGFloat, _ a: CGFloat, _ b: CGFloat, _ tint: Color) {
                var p = Path()
                p.move(to: .init(x: 0, y: from))
                p.addCurve(to: .init(x: 120, y: to), control1: .init(x: 40, y: a), control2: .init(x: 80, y: b))
                p.addLine(to: .init(x: 120, y: 60))
                p.addLine(to: .init(x: 0, y: 60))
                p.closeSubpath()
                ctx.fill(p, with: .color(tint))
            }
            let sky = color(0xF8C495, 0x9DCECE, 0x333E65)
            let light = color(0xFFF0C7, 0xFFF2C8, 0xBA96A1)
            let field = Path(CGRect(x: 0, y: 0, width: 120, height: 60))
            ctx.fill(field, with: .linearGradient(Gradient(colors: [sky, light]),
                     startPoint: .zero, endPoint: .init(x: 0, y: 42)))
            let x: CGFloat = night ? 78 : dawn ? 67 : 48
            let y: CGFloat = night ? 17 : dawn ? 29 : 17
            let sun = color(0xFFEFAC, 0xFFCB67, 0xFFF1C0)
            ctx.fill(field, with: .radialGradient(Gradient(colors: [sun.opacity(0.5), .clear]),
                     center: .init(x: x, y: y), startRadius: 8, endRadius: 29))
            if night {
                var moon = Path()
                moon.move(to: .init(x: 78, y: 7))
                moon.addCurve(to: .init(x: 88, y: 20), control1: .init(x: 74, y: 14), control2: .init(x: 81, y: 22))
                moon.addCurve(to: .init(x: 78, y: 7), control1: .init(x: 80, y: 34), control2: .init(x: 60, y: 15))
                ctx.fill(moon, with: .color(sun))
                for (a, b) in [(13,16),(24,8),(41,20),(33,13),(62,9),(95,13),(107,23),(55,27)] {
                    disk(CGFloat(a), CGFloat(b), 0.9, sun)
                }
            } else {
                disk(x, y, 11, sun)
                for (a,b,w) in [(12,19,22), (72,26,40), (84,12,18)] {
                    ctx.fill(Path(ellipseIn: .init(x:a,y:b,width:w,height:2)), with: .color(.white.opacity(0.55)))
                }
            }
            hill(35, 24, 47, 24, color(0xE39B72, 0x82AD96, 0x776880))
            hill(26, 40, 29, 50, color(0xBA795C, 0x51837B, 0x4A526F))
            let water = color(0xE7AB76, 0x68A6AA, 0x465674)
            ctx.fill(Path(CGRect(x: 0, y: 40, width: 120, height: 20)),
                     with: .linearGradient(Gradient(colors: [light, water]), startPoint: .init(x: 0, y: 40),
                                           endPoint: .init(x: 0, y: 57)))
            for i in 0..<7 {
                let w = CGFloat(4 + (i * 7) % 13)
                ctx.fill(Path(CGRect(x: x - w/2 + CGFloat(i % 3 - 1)*2, y: 41 + 2*CGFloat(i), width: w, height: 1)),
                         with: .color(sun.opacity(0.8)))
            }
            hill(40, 32, 72, 48, color(0x876453, 0x316B62, 0x273957))
            let coast = color(0x674C40, 0x1D504B, 0x192B43)
            hill(43, 56, 43, 73, coast)
            for (a,b,h) in [(7,47,14),(13,48,18),(17,49,10),(110,45,16),(115,43,11)] {
                ctx.fill(Path(ellipseIn: .init(x: a, y: b-h, width: 4, height: h)), with: .color(coast))
            }
            if colorScheme == .dark { ctx.fill(field, with: .color(.black.opacity(0.17))) }
        }
        .accessibilityHidden(true)
    }
}
