import SwiftUI

/// Stored maps keep their original guide, so the area ID selects today's artwork.
struct MapAreaIcon: View {
    let id: String
    let fallback: String

    var body: some View {
        Group {
            switch id {
            case "health", "love", "family", "self", "theme1":
                AreaDrawing(id: id)
                    .frame(width: id == "family" ? 25 : 23, height: id == "family" ? 25 : 23)
            case "money":
                Image(systemName: "dollarsign.circle").font(.system(size: 18, weight: .medium))
            case "rest":
                Image(systemName: "figure.outdoor.cycle").font(.system(size: 18, weight: .medium))
            default:
                Image(systemName: fallback).font(.system(size: 16, weight: .medium))
            }
        }
        .frame(width: 25, height: 25)
        .accessibilityHidden(true)
    }
}

private struct AreaDrawing: Shape {
    let id: String

    func path(in rect: CGRect) -> Path {
        var shape = Path()
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            shape.addEllipse(in: .init(x: x-r, y: y-r, width: 2*r, height: 2*r))
        }
        func line(_ points: [(CGFloat, CGFloat)], _ weight: CGFloat = 1.8) {
            var stroke = Path()
            stroke.addLines(points.map { .init(x: $0.0, y: $0.1) })
            shape.addPath(stroke.strokedPath(.init(lineWidth: weight, lineCap: .round, lineJoin: .round)))
        }
        switch id {
        case "health":
            // A crescent and a pulse trace, separated even at the smallest size.
            var moon = Path()
            moon.move(to: .init(x: 11, y: 2))
            moon.addCurve(to: .init(x: 2, y: 13), control1: .init(x: 5.8, y: 3), control2: .init(x: 2, y: 7.5))
            moon.addCurve(to: .init(x: 22.5, y: 18), control1: .init(x: 2, y: 24.5), control2: .init(x: 17, y: 28))
            moon.addCurve(to: .init(x: 11, y: 2), control1: .init(x: 12, y: 19.3), control2: .init(x: 6.5, y: 10))
            moon.closeSubpath()
            shape.addPath(moon.strokedPath(.init(lineWidth: 1.85, lineJoin: .round)))
            line([(12.5,10.5), (15,10.5), (17.2,4), (20,14), (22,9.5), (25,9.5)], 1.85)

        case "love", "family":
            let family = id == "family"
            let man: CGFloat = family ? 5.5 : 7
            let woman: CGFloat = family ? 20.5 : 19
            dot(man, 4.1, 2.45)
            dot(woman, 4.8, 2.4)
            line([(man-1.6,23), (man-1.6,14), (man+1.6,14), (man+1.6,23)], 2.1)
            line([(man,9.6), (man,14)], 5.25)
            line([(woman-1.5,23), (woman-1.5,16), (woman+1.5,16), (woman+1.5,23)], 2)
            var dress = Path()
            dress.addLines([.init(x: woman-1.7, y: 9), .init(x: woman-3.8, y: 17.5),
                            .init(x: woman+3.8, y: 17.5), .init(x: woman+1.7, y: 9)])
            dress.closeSubpath()
            shape.addPath(dress)
            line([(man-4.5,15), (man-3.6,10), (man-2,8.6), (man+2,8.6),
                  (man+3.4,10), (family ? 9.7 : 13, family ? 13 : 14.5)])
            line([(woman+4.5,15), (woman+3.3,10.8), (woman+1.7,9), (woman-1.7,9),
                  (woman-3,10.5), (family ? 16.3 : 13, family ? 13 : 14.5)])
            if family {
                dot(13, 11.8, 1.8)
                line([(9.7,13), (12,15.5), (14,15.5), (16.3,13)], 1.6)
                line([(13,16.1), (13,18.8)], 3.3)
                line([(11.7,23), (12.1,19), (13.9,19), (14.3,23)], 1.65)
            }

        default:
            // A person holding a heart at chest height.
            dot(13, 5.3, 4)
            var heart = Path()
            heart.move(to: .init(x: 13, y: 21))
            heart.addCurve(to: .init(x: 13, y: 12.8), control1: .init(x: 2, y: 13.7), control2: .init(x: 10, y: 8.4))
            heart.addCurve(to: .init(x: 13, y: 21), control1: .init(x: 16, y: 8.4), control2: .init(x: 24, y: 13.7))
            shape.addPath(heart)
            for sign: CGFloat in [-1, 1] {
                var arm = Path()
                arm.move(to: .init(x: 13 + sign*6.8, y: 10))
                arm.addCurve(to: .init(x: 13 + sign*8.4, y: 20),
                             control1: .init(x: 13 + sign*11.2, y: 11.8),
                             control2: .init(x: 13 + sign*11.4, y: 18.3))
                arm.addLine(to: .init(x: 13 + sign*2.3, y: 23.2))
                shape.addPath(arm.strokedPath(.init(lineWidth: 2.1, lineCap: .round, lineJoin: .round)))
            }
        }
        return shape.applying(.init(scaleX: rect.width/26, y: rect.height/26))
    }
}
