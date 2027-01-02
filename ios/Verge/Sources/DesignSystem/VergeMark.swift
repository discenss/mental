import CoreGraphics
#if os(iOS)
import SwiftUI

struct VergeMark: View {
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        TransitionMark(progress: reduceMotion || settled ? 1 : 0, dark: scheme == .dark)
            .frame(width: size, height: size)
            .onAppear {
                guard !settled else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.6).delay(0.15)) { settled = true }
            }
            .accessibilityHidden(true)
    }
}

private struct TransitionMark: View, Animatable {
    var progress: CGFloat
    let dark: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, bounds in
            context.withCGContext { cg in
                VergeSymbol.draw(in: cg, size: bounds.width, dark: dark, progress: progress)
            }
        }
    }
}
#endif

/// The same paths are used in the wordmark, card backs and iPhone icon.
/// Coordinates are in a 100 × 100 square with the origin at the upper left.
enum VergeSymbol {
    static func draw(in canvas: CGContext, size: CGFloat, dark: Bool = false, progress: CGFloat = 1) {
        canvas.saveGState()
        defer { canvas.restoreGState() }
        canvas.scaleBy(x: size / 100, y: size / 100)
        func fill(_ shape: CGPath, _ from: CGPoint, _ to: CGPoint, _ colors: [Int]) {
            let values = colors.map { value in
                CGColor(red: CGFloat(value >> 16) / 255,
                        green: CGFloat(value >> 8 & 255) / 255,
                        blue: CGFloat(value & 255) / 255, alpha: 1)
            }
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let gradient = CGGradient(colorsSpace: space, colors: values as CFArray, locations: nil) else { return }
            canvas.saveGState()
            canvas.addPath(shape)
            canvas.clip()
            canvas.drawLinearGradient(gradient, start: from, end: to,
                                      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            canvas.restoreGState()
        }

        let left = CGPoint(x: 3, y: 19)
        let right = CGPoint(x: 97, y: 10)
        let base = CGPoint(x: 49, y: 93)
        // A few detached facets gather into the left stroke. Keep the leading
        // edge broken in the resting frame so the transition survives at icon size.
        func facet(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ color: Int, _ opacity: CGFloat) {
            let drift = max(0, 1 - progress * 1.6) * (52 - a.y) / 32
            canvas.saveGState()
            canvas.translateBy(x: -drift * 13, y: drift * 8)
            canvas.setAlpha(opacity * (1 - drift * 0.62))
            canvas.setFillColor(red: CGFloat(color >> 16) / 255, green: CGFloat(color >> 8 & 255) / 255,
                                blue: CGFloat(color & 255) / 255, alpha: 1)
            canvas.addLines(between: [a, b, c])
            canvas.closePath()
            canvas.fillPath()
            canvas.restoreGState()
        }
        let compact = size < 100
        let copper = dark ? 0xFFB081 : 0xD66A3A
        let sand = dark ? 0xFFD195 : 0xE8974F
        let rust = dark ? 0xEE8250 : 0xAE4728
        let a = CGPoint(x: 18, y: 51)
        let b = CGPoint(x: 29, y: 44)
        let c = CGPoint(x: 35, y: 50)
        let d = CGPoint(x: 40, y: 38)
        if compact {
            facet(.init(x: 2, y: 17), .init(x: 14, y: 20), .init(x: 9, y: 30), copper, 0.75)
            facet(.init(x: 18, y: 24), .init(x: 34, y: 31), .init(x: 23, y: 39), sand, 0.96)
            facet(.init(x: 11, y: 34), b, a, rust, 0.94)
            facet(.init(x: 24, y: 41), d, c, copper, 1)
        } else {
            facet(.init(x: 2, y: 16), .init(x: 8, y: 18), .init(x: 6, y: 22), sand, 0.60)
            facet(.init(x: 13, y: 15), .init(x: 18, y: 18), .init(x: 14, y: 20), rust, 0.52)
            facet(.init(x: 4, y: 26), .init(x: 15, y: 23), .init(x: 11, y: 33), copper, 0.81)
            facet(.init(x: 18, y: 21), .init(x: 27, y: 27), .init(x: 16, y: 31), sand, 0.87)
            facet(.init(x: 2, y: 34), .init(x: 7, y: 35), .init(x: 6, y: 39), copper, 0.60)
            facet(.init(x: 11, y: 38), .init(x: 16, y: 32), .init(x: 22, y: 44), rust, 0.88)
            facet(.init(x: 18, y: 33), .init(x: 29, y: 28), .init(x: 25, y: 42), copper, 0.95)
            facet(.init(x: 30, y: 29), .init(x: 39, y: 36), .init(x: 27, y: 40), sand, 0.97)
            facet(.init(x: 12, y: 40), b, a, rust, 0.98)
            facet(.init(x: 26, y: 42), d, b, rust, 0.98)
            facet(b, d, c, copper, 1)
        }
        canvas.saveGState()
        canvas.addLines(between: [.init(x: 0, y: 51), a, b, c, d, .init(x: 70, y: 39),
                                  .init(x: 65, y: 100), .init(x: 0, y: 100)])
        canvas.closePath()
        canvas.clip()
        let leaf = CGMutablePath()
        leaf.move(to: left)
        leaf.addCurve(to: CGPoint(x: 56, y: 62), control1: CGPoint(x: 27, y: 21), control2: CGPoint(x: 45, y: 36))
        leaf.addLine(to: base)
        leaf.addCurve(to: left, control1: CGPoint(x: 29, y: 79), control2: CGPoint(x: 17, y: 45))
        fill(leaf, left, base, dark ? [0xFFC59A, 0xEA8255, 0xA44832] : [0xEC9964, 0xC0613B, 0x823922])

        let fold = CGMutablePath()
        fold.move(to: left)
        fold.addCurve(to: base, control1: CGPoint(x: 27, y: 39), control2: CGPoint(x: 43, y: 59))
        fold.addCurve(to: left, control1: CGPoint(x: 29, y: 79), control2: CGPoint(x: 17, y: 45))
        fill(fold, left, base, dark ? [0xF4A576, 0xA3452C] : [0xD47445, 0x8C3827])

        canvas.restoreGState()

        let wing = CGMutablePath()
        wing.move(to: right)
        wing.addCurve(to: CGPoint(x: 45, y: 59), control1: CGPoint(x: 75, y: 17), control2: CGPoint(x: 55, y: 38))
        wing.addCurve(to: base, control1: CGPoint(x: 39, y: 72), control2: CGPoint(x: 42, y: 85))
        wing.addCurve(to: right, control1: CGPoint(x: 70, y: 78), control2: CGPoint(x: 84, y: 34))
        fill(wing, right, base, dark ? [0xBAE1C8, 0x5DB89F, 0x358573] : [0x76AF93, 0x347F6F, 0x18493F])

        let edge = CGMutablePath()
        edge.move(to: right)
        edge.addCurve(to: base, control1: CGPoint(x: 78, y: 32), control2: CGPoint(x: 58, y: 60))
        edge.addCurve(to: right, control1: CGPoint(x: 70, y: 78), control2: CGPoint(x: 84, y: 34))
        fill(edge, right, base, dark ? [0x87CDB0, 0x247669] : [0x4D917F, 0x103D38])

        // A sliver of light follows the shared edge, from paper to a solid leaf.
        let seam = CGMutablePath()
        seam.move(to: base)
        seam.addCurve(to: .init(x: 45, y: 59), control1: .init(x: 42, y: 85), control2: .init(x: 39, y: 72))
        seam.addCurve(to: .init(x: 51, y: 48), control1: .init(x: 47, y: 55), control2: .init(x: 49, y: 51))
        seam.addCurve(to: base, control1: .init(x: compact ? 28 : 32, y: 65), control2: .init(x: 39, y: 84))
        fill(seam, .init(x: 50, y: 48), base, [0xFFDB99, 0xFFFAE8, 0xE49545])
        if progress > 0 && progress < 1 {
            let light = CGPoint(x: 5 + 90 * progress, y: 34 + 23 * sin(.pi * progress))
            let colors = [CGColor(red: 1, green: 0.98, blue: 0.81, alpha: 0.85),
                          CGColor(red: 1, green: 0.85, blue: 0.55, alpha: 0)]
            if let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                     colors: colors as CFArray, locations: nil) {
                canvas.saveGState()
                canvas.setAlpha(sin(.pi * progress))
                canvas.drawRadialGradient(glow, startCenter: light, startRadius: 0,
                                          endCenter: light, endRadius: 19, options: [])
                canvas.restoreGState()
            }
        }

        let sun = CGPath(ellipseIn: CGRect(x: 35, y: 11, width: 23, height: 23), transform: nil)
        fill(sun, CGPoint(x: 40, y: 11), CGPoint(x: 53, y: 34),
             dark ? [0xFFE4A9, 0xF7A54C] : [0xFFCA6E, 0xD77924])
    }
}
