import SwiftUI

/// A panorama drawn at the screen width. The edges of the sky and foothills use
/// the same paper as the rest of the page, also in the dark appearance.
struct WelcomeLandscape: View {
    @Environment(\.theme) private var t
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var drift = false
    var body: some View {
        ZStack {
            Canvas { context, size in
                context.scaleBy(x: size.width / 410, y: size.height / 204)
                draw(&context)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                          .init(color: .black, location: 0.13)],
                                 startPoint: .top, endPoint: .bottom))
            Canvas { ctx, size in
                ctx.scaleBy(x: size.width/410, y: size.height/204)
                for (x,y,s) in [(145.0,40.0,9.0), (165,29,6), (179,47,5)] {
                    var bird = Path()
                    bird.move(to: .init(x: x-s, y: y-s*0.48))
                    bird.addQuadCurve(to: .init(x:x, y:y), control: .init(x:x-s*0.3, y:y-s*0.55))
                    bird.addQuadCurve(to: .init(x:x+s, y:y-s*0.75), control: .init(x:x+s*0.3, y:y-s*0.7))
                    ctx.stroke(bird, with: .color(t.inkMuted), style: .init(lineWidth: 1.4, lineCap: .round))
                }
            }
            .offset(x: drift && !reduce ? 8 : -3, y: drift && !reduce ? -3 : 0)
            .onAppear {
                if !reduce { withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { drift = true } }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: inout GraphicsContext) {
        typealias P = CGPoint
        let gold = Color(light: 0xF3B469, dark: 0xEEAE79)
        let peach = Color(light: 0xF2C19A, dark: 0x704637)
        let water = Color(light: 0x8EB3AE, dark: 0x31544F)
        let paper = t.paper
        let cream = Color(light: 0xFFE9C2, dark: 0xC69673)
        func point(_ x: Double, _ y: Double) -> P { .init(x: x, y: y) }
        func band(_ color: Color, _ start: Double, _ curves: [(Double, Double, Double, Double, Double, Double)]) {
            var p = Path()
            p.move(to: point(0, start))
            for (a,b,c,d,x,y) in curves {
                p.addCurve(to: point(x,y), control1: point(a,b), control2: point(c,d))
            }
            p.addLine(to: point(410,205))
            p.addLine(to: point(0,205))
            p.closeSubpath()
            ctx.fill(p, with: .color(color))
        }
        let field = Path(CGRect(x:0,y:0,width:410,height:204))
        ctx.fill(field, with: .linearGradient(Gradient(colors: [paper, peach.opacity(0.34), peach]),
                                              startPoint: .zero, endPoint: point(0,120)))
        ctx.fill(field, with: .radialGradient(Gradient(colors: [gold.opacity(0.46), .clear]),
                                             center: point(266,65), startRadius: 24, endRadius: 119))
        ctx.fill(Path(ellipseIn: .init(x:233, y:27, width:66, height:66)), with: .linearGradient(
            Gradient(colors:[gold, Color(light:0xEB8051, dark:0xBD6849)]), startPoint: point(260,29), endPoint: point(260,91)))
        for (x,y,w,h) in [(310,45,124,4),(75,58,93,3),(202,60,57,2),(270,69,104,3)] {
            ctx.fill(Path(ellipseIn:.init(x:x,y:y,width:w,height:h)), with:.color(cream.opacity(0.65)))
        }
        // Distant ranges and the inlet.
        band(Color(light:0xDEA486, dark:0x865849),86, [
            (32,72,77,85,109,83),(136,81,138,72,163,75),(188,78,204,61,225,65),
            (254,69,262,88,295,76),(333,62,340,65,363,64),(384,63,397,53,410,53)])
        band(Color(light:0xAAB6AD, dark:0x536570),62, [
            (68,60,97,93,144,89),(183,85,188,91,228,99),(280,110,322,76,357,82),(376,85,381,71,410,76)])
        band(Color(light:0x698F8B, dark:0x365452),76,[
            (54,76,69,89,116,97),(177,106,195,107,229,109),(334,106,348,83,410,86)])
        ctx.fill(Path(CGRect(x:0,y:109,width:410,height:95)),with:.linearGradient(
            Gradient(colors:[cream, water, water]),startPoint:point(220,109),endPoint:point(230,161)))
        var random: UInt64 = 19
        func unit() -> Double {
            random = 6364136223846793005 &* random &+ 1442695040888963407
            return Double(random >> 32) / Double(UInt32.max)
        }
        for i in 0..<62 {
            let x = (i.isMultiple(of: 3) ? 252 : 142) + unit() * (i.isMultiple(of: 3) ? 27 : 164)
            let y = 110 + unit()*25
            ctx.fill(Path(CGRect(x:x,y:y,width:unit()*21+2,height:0.7)),with:.color(cream.opacity(0.75)))
        }
        band(Color(light:0x47766D,dark:0x283F42),115,[
            (59,105,162,152,241,138),(289,130,311,117,329,112),(367,103,390,96,410,98)])
        let grove = Color(light:0x27564E,dark:0x162D30)
        func tree(_ x: Double, _ y: Double, _ height: Double, _ color: Color) {
            let width = height*0.105
            var shape = Path()
            shape.move(to: point(x,y-height))
            shape.addCurve(to: point(x,y-2), control1: point(x-width*0.55, y-height*0.9),
                           control2: point(x-width*2.1, y-height*0.07))
            shape.addCurve(to: point(x,y-height),control1:point(x+width*1.8,y-height*0.05),
                           control2:point(x+width*0.6,y-height*0.88))
            ctx.fill(shape,with:.color(color))
            ctx.fill(Path(CGRect(x:x-width*0.1,y:y-7,width:width*0.2,height:11)),with:.color(color))
        }
        for i in 0..<31 {
            let x = 307+Double(i)*3.6
            tree(x, 137-(x-307)*0.26, 8+unit()*19, grove)
        }
        band(Color(light:0x9DA679,dark:0x47573F),99,[
            (34,87,119,120,172,134),(209,141,277,144,316,139),(350,138,383,113,410,114)])
        let meadow = Color(light:0xD3AC70,dark:0x856444)
        band(meadow,139,[(74,113,138,136,206,147),(282,159,345,126,410,128)])
        for (x,h,y) in [(16.0,54.0,115.0),(32,77,125),(50,48,119),(73,75,139),(91,52,134),
                        (106,38,135),(135,31,143),(152,24,145)] {
            tree(x,y,h,grove)
        }
        band(Color(light:0x517662,dark:0x2D443C),112,[
            (76,102,92,149,191,155),(267,160,345,157,410,142)])
        band(Color(light:0xC78359,dark:0x684232),164,[
            (98,165,213,173,278,151),(316,138,347,126,410,133)])
        var path = Path()
        path.move(to: point(225,141))
        path.addCurve(to: point(234,158),control1:point(281,145),control2:point(279,151))
        path.addCurve(to: point(225,199),control1:point(169,167),control2:point(202,184))
        path.addLine(to:point(168,199))
        path.addCurve(to:point(226,156),control1:point(156,176),control2:point(180,162))
        path.addCurve(to:point(225,141),control1:point(268,151),control2:point(265,146))
        ctx.fill(path,with:.color(cream))
        band(grove,135,[(54,115,123,167,186,181),(275,201,318,158,410,139)])
        for _ in 0..<165 {
            let x = unit()*410
            let base = 145 + 45*sin(x / 410 * .pi) + unit()*16
            let h = unit()*24+2
            var blade = Path()
            blade.move(to: point(x,base))
            blade.addQuadCurve(to:point(x-5,base-h),control:point(x-1,base-h*0.75))
            ctx.stroke(blade,with:.color(gold.opacity(0.53)),lineWidth:0.85)
            if h>19 { ctx.fill(Path(ellipseIn:.init(x:x-6,y:base-h-2,width:2.5,height:4)),with:.color(peach)) }
        }
        band(paper,169,[(62,193,140,188,213,192),(301,198,368,186,410,174)])
    }
}
