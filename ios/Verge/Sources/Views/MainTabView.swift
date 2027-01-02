import SwiftUI

struct MainTabView: View {
    #if DEBUG && targetEnvironment(simulator)
    @State private var selectedTab: MainTab =
        MainTab(rawValue: ProcessInfo.processInfo.environment["VERGE_OPEN_TAB"] ?? "") ?? .today
    #else
    @State private var selectedTab: MainTab = .today
    #endif
    @Environment(\.theme) private var t

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { TodayView() }
                .toolbar(.hidden, for: .tabBar).tag(MainTab.today)
            NavigationStack { HistoryView { selectedTab = .today } }
                .toolbar(.hidden, for: .tabBar).tag(MainTab.history)
            NavigationStack { PathView { selectedTab = .today } }
                .toolbar(.hidden, for: .tabBar).tag(MainTab.path)
            NavigationStack { MeView() }
                .toolbar(.hidden, for: .tabBar).tag(MainTab.me)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VergeTabs(selection: $selectedTab)
        }
        .tint(t.action)
    }
}

enum MainTab: String, CaseIterable {
    case today, history, path, me
    var key: LocalizedStringKey { LocalizedStringKey("tab." + rawValue) }
}

private struct VergeTabs: View {
    @Binding var selection: MainTab
    @Environment(\.theme) private var t
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var movement
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 57

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                let active = selection == tab
                Button {
                    guard !active else { return }
                    withAnimation(reduce ? nil : .spring(duration: 0.38, bounce: 0.14)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        TabDrawing(tab: tab, selected: active)
                            .frame(width: 32, height: 27)
                            .scaleEffect(active && !reduce ? 1.06 : 1)
                            .accessibilityHidden(true)
                        Text(tab.key)
                            .font(.custom("Manrope-SemiBold", size: 12, relativeTo: .caption))
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .lineLimit(1).minimumScaleFactor(0.79)
                            .foregroundStyle(active ? t.action : t.inkMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: min(height, 74))
                    .background {
                        if active {
                            Capsule().fill(t.actionSubtle)
                                .overlay(Capsule().stroke(t.action.opacity(0.15), lineWidth: 0.8))
                                .matchedGeometryEffect(id: "selection", in: movement)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(tab.key))
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("tab." + tab.rawValue)
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .padding(5)
        .background(t.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(t.border, lineWidth: 0.8))
        .shadow(color: t.ink.opacity(0.09), radius: 13, y: 4)
        .frame(maxWidth: 510)
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(LinearGradient(colors: [t.paper.opacity(0), t.paper], startPoint: .top, endPoint: .center)
            .ignoresSafeArea(edges: .bottom))
    }
}

private struct TabDrawing: View {
    let tab: MainTab
    let selected: Bool
    @Environment(\.theme) private var t

    var body: some View {
        Canvas { g, size in
            g.scaleBy(x: size.width / 32, y: size.height / 27)
            let ink = selected ? t.action : t.inkMuted
            let green = Color(light: 0x397465, dark: 0x8BCDB9)
            let gold = Color(light: 0xDA893D, dark: 0xF9BB70)
            let accent = selected ? t.action : green
            func stroke(_ line: Path, _ color: Color, _ width: CGFloat = 1.7) {
                g.stroke(line, with: .color(color),
                         style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func disk(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: Color) {
                g.fill(Path(ellipseIn: CGRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2)),
                       with: .color(color))
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            var path = Path()
            switch tab {
            case .today:
                disk(18, 11, 5.6, gold)
                for i in 0...4 {
                    let a = CGFloat(i)*(.pi/4)
                    path.move(to: point(18+8*cos(a), 11-8*sin(a)))
                    path.addLine(to: point(18+10*cos(a), 11-10*sin(a)))
                }
                stroke(path, gold, 1.5)
                path = Path()
                path.move(to: point(2, 17))
                path.addCurve(to: point(24, 22), control1: point(11, 10), control2: point(15, 21))
                stroke(path, accent, 2)
                path = Path()
                path.move(to: point(7, 23))
                path.addCurve(to: point(30, 15), control1: point(16, 24), control2: point(19, 10))
                stroke(path, ink)
            case .history:
                for side: CGFloat in [-1, 1] {
                    path = Path()
                    path.move(to: point(16, 23))
                    path.addQuadCurve(to: point(16+12*side, 20), control: point(16+6*side, 19))
                    path.addLine(to: point(16+12*side, 5))
                    path.addQuadCurve(to: point(16, 8), control: point(16+5*side, 4))
                    path.closeSubpath()
                    g.fill(path, with: .color((side < 0 ? gold : accent).opacity(0.15)))
                    stroke(path, ink)
                }
                path = Path()
                path.move(to: point(21, 5))
                path.addLine(to: point(21, 12))
                path.addLine(to: point(23, 10))
                path.addLine(to: point(25, 11))
                path.addLine(to: point(25, 5))
                g.fill(path, with: .color(gold))
            case .path:
                path.move(to: point(4, 22))
                path.addCurve(to: point(16, 16), control1: point(29, 25), control2: point(29, 16))
                path.addCurve(to: point(21, 10.5), control1: point(1, 16), control2: point(3, 9))
                path.addLine(to: point(21, 2.5))
                stroke(path, accent, 2)
                disk(4, 22, 2.7, ink)
                path = Path()
                path.move(to: point(21.5, 1.5))
                path.addQuadCurve(to: point(30.5, 5), control: point(26, 1.5))
                path.addQuadCurve(to: point(21.5, 8), control: point(26, 8))
                path.closeSubpath()
                g.fill(path, with: .color(gold))
            case .me:
                let head = Path(ellipseIn: CGRect(x: 10.8, y: 2, width: 10.4, height: 10.4))
                g.fill(head, with: .color(gold.opacity(0.32)))
                stroke(head, ink)
                path.move(to: point(5, 22))
                path.addCurve(to: point(27, 22), control1: point(7, 12), control2: point(25, 12))
                path.addQuadCurve(to: point(5, 22), control: point(16, 27))
                g.fill(path, with: .color(accent.opacity(0.18)))
                stroke(path, accent)
            }
        }
    }
}
