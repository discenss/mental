import CoreGraphics
#if os(iOS)
import SwiftUI

struct VergeMark: View {
    var size: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, bounds in
            context.withCGContext { cg in
                VergeSymbol.draw(in: cg, size: bounds.width, dark: scheme == .dark)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
#endif

/// The same paths are used in the wordmark, card backs and iPhone icon.
/// Coordinates are in a 100 × 100 square with the origin at the upper left.
enum VergeSymbol {
    static func draw(in canvas: CGContext, size: CGFloat, dark: Bool = false) {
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

        let sun = CGPath(ellipseIn: CGRect(x: 35, y: 11, width: 23, height: 23), transform: nil)
        fill(sun, CGPoint(x: 40, y: 11), CGPoint(x: 53, y: 34),
             dark ? [0xFFE4A9, 0xF7A54C] : [0xFFCA6E, 0xD77924])
    }
}
