import AVFoundation
import SwiftUI

/// The server controls the catalogue. Only the matching illustration is local.
struct ProgramArtwork: View {
    let code: String
    let size: CGFloat
    var fallback = "book"
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @Environment(\.theme) private var t
    @State private var visible = false
    @State private var onScreen = false

    static func key(_ code: String) -> String {
        let id = code.uppercased().replacingOccurrences(of: "_V2", with: "")
        switch id {
        case "BOUND21": return "bound"
        case "SELF21": return "self"
        default: return id.lowercased()
        }
    }

    var body: some View {
        let key = Self.key(code)
        let viewport = UIScreen.main.bounds
        ZStack {
            if let picture = UIImage(named: "verge-art-" + key) {
                Image(uiImage: picture).resizable().scaledToFit()
                if visible && onScreen && !reduce && phase == .active {
                    if let url = Bundle.main.url(forResource: key, withExtension: "mp4") {
                        SilentLoop(url: url).id(key)
                    } else if ["real", "self", "mirror"].contains(key) {
                        PaperHighlights(key: key).id(key)
                    }
                }
            } else {
                t.actionSubtle
                Image(systemName: fallback).font(.system(size: size * 0.42)).foregroundStyle(t.action)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: min(22, size * 0.21), style: .continuous))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.frame(in: .global).intersects(viewport)
        } action: { onScreen = $0 }
    }
}

// Each video is a seamless, silent local loop. Keep the first frame underneath
// while the layer prepares, and release all players outside the viewport.
private struct SilentLoop: UIViewRepresentable {
    let url: URL

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        private var looper: AVPlayerLooper?

        func start(_ url: URL) {
            isOpaque = false
            backgroundColor = .clear
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            playerLayer.videoGravity = .resizeAspect
            playerLayer.player = player
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.playImmediately(atRate: 1)
        }

        func stop() {
            playerLayer.player?.pause()
            looper?.disableLooping()
            looper = nil
            playerLayer.player = nil
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.start(url)
        return view
    }

    func updateUIView(_ uiView: Surface, context: Context) {}
    static func dismantleUIView(_ uiView: Surface, coordinator: ()) { uiView.stop() }
}

/// Coordinates follow the original 480-point illustrations. Only light and
/// the travelling marker move, keeping the paper texture and the silhouettes intact.
private struct PaperHighlights: View {
    let key: String
    @State private var start = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24)) { time in
            Canvas { context, size in
                context.scaleBy(x: size.width / 480, y: size.height / 480)
                let seconds = time.date.timeIntervalSince(start)
                let progress = CGFloat((1 - cos(seconds * 2 * .pi / 4.5)) / 2)
                switch key {
                case "real": route(in: context, progress: progress)
                case "self": sphere(in: context, progress: progress)
                default: reflection(in: context, progress: progress)
                }
            }
        }
    }

    private func route(in ctx: GraphicsContext, progress: CGFloat) {
        var path = Path()
        path.move(to: .init(x: 63, y: 340))
        path.addCurve(to: .init(x: 171, y: 282), control1: .init(x: 86, y: 298), control2: .init(x: 151, y: 336))
        path.addCurve(to: .init(x: 290, y: 250), control1: .init(x: 192, y: 223), control2: .init(x: 246, y: 259))
        path.addCurve(to: .init(x: 370, y: 202), control1: .init(x: 335, y: 245), control2: .init(x: 317, y: 215))
        let drawn = path.trimmedPath(from: 0, to: max(0.001, progress))
        let tip = drawn.currentPoint ?? .init(x: 63, y: 340)
        ctx.stroke(drawn, with: .color(Color(red: 0.58, green: 0.30, blue: 0.06)), lineWidth: 5)
        ctx.fill(Path(ellipseIn: .init(x: tip.x-36, y: tip.y-36, width: 72, height: 72)),
                 with: .radialGradient(.init(colors: [.white, .clear]), center: tip, startRadius: 6, endRadius: 36))
        let dot = Path(ellipseIn: .init(x: tip.x-12, y: tip.y-12, width: 24, height: 24))
        ctx.fill(dot, with: .color(.white))
        ctx.stroke(dot, with: .color(.brown), lineWidth: 4)
    }

    private func sphere(in ctx: GraphicsContext, progress: CGFloat) {
        let center = CGPoint(x: 238, y: 203)
        let light = CGPoint(x: 180 + 115 * progress, y: 181 - 40 * sin(progress * .pi))
        let glow = 98 + progress * 72
        ctx.fill(Path(ellipseIn: .init(x: center.x-glow, y: center.y-glow, width: glow*2, height: glow*2)),
                 with: .radialGradient(.init(colors: [.white.opacity(0.78), .clear]),
                                       center: center, startRadius: 85, endRadius: glow))
        ctx.fill(Path(ellipseIn: .init(x: 146, y: 111, width: 184, height: 184)),
                 with: .radialGradient(.init(colors: [.white, .yellow.opacity(0.32), .clear]),
                                       center: light, startRadius: 4, endRadius: 90))
        var arc = Path()
        arc.addArc(center: center, radius: 104 + progress * 34, startAngle: .degrees(208),
                   endAngle: .degrees(330), clockwise: false)
        ctx.stroke(arc, with: .color(.white.opacity(0.82 * (1-progress))), lineWidth: 5)
    }

    private func reflection(in ctx: GraphicsContext, progress: CGFloat) {
        var glass = Path()
        glass.move(to: .init(x: 136, y: 400))
        glass.addCurve(to: .init(x: 326, y: 29), control1: .init(x: 8, y: 315), control2: .init(x: 167, y: 5))
        glass.addCurve(to: .init(x: 309, y: 335), control1: .init(x: 436, y: 49), control2: .init(x: 385, y: 237))
        glass.addQuadCurve(to: .init(x: 136, y: 400), control: .init(x: 234, y: 390))
        let x = -60 + progress * 690
        ctx.fill(glass, with: .linearGradient(.init(colors: [.clear, .white.opacity(0.3), .white.opacity(0.9),
                                                              .white.opacity(0.3), .clear]),
                                             startPoint: .init(x: x - 85, y: 165), endPoint: .init(x: x + 85, y: 245)))
    }
}
