import SwiftUI

/// Each petal represents one area, not a numerical scale. Touch targets stay still.
struct MapBloom: View {
    let items: [PortraitItem]
    var selected: String? = nil
    var paused = false
    var compact = false
    var choose: ((String) -> Void)? = nil
    @Environment(\.theme) private var t
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @State private var start = Date.now

    private var still: Bool { paused || reduce || phase != .active }

    var body: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            ZStack {
                TimelineView(.animation(minimumInterval: compact ? 1/12 : 1/30, paused: still)) { time in
                    Canvas { context, bounds in
                        draw(&context, bounds, still ? 6 : max(0, time.date.timeIntervalSince(start)))
                    }
                }.accessibilityHidden(true)
                if !compact {
                    Text("Я").font(t.font.displaySerif(23)).foregroundStyle(t.action)
                        .accessibilityHidden(true)
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        let angle = Double(i) * 2 * .pi / Double(items.count) - .pi/2
                        let active = selected == item.id
                        Button { choose?(item.id) } label: {
                            MapAreaIcon(id: item.id, fallback: item.icon)
                                .foregroundStyle(active ? t.onAction : t.ink)
                                .frame(width: 36, height: 36)
                                .background(active ? t.action : t.surface, in: .circle)
                                .overlay(Circle().strokeBorder(active ? t.action : t.border, lineWidth: 1))
                                .scaleEffect(active ? 1.15 : 1)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .animation(reduce ? nil : .spring(duration: 0.32), value: active)
                        .accessibilityLabel(item.name)
                        .accessibilityValue(item.caption)
                        .accessibilityIdentifier("lifeMap.petal.\(item.id)")
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .position(x: size * (0.5 + 0.421 * cos(angle)), y: size * (0.5 + 0.421 * sin(angle)))
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear { start = .now }
        .onChange(of: items.map(\.id)) { _, _ in start = .now }
    }

    private func draw(_ ctx: inout GraphicsContext, _ bounds: CGSize, _ seconds: Double) {
        guard !items.isEmpty else { return }
        let side = min(bounds.width, bounds.height)
        let unit = side / (compact ? 252 : 340)
        ctx.translateBy(x: bounds.width/2, y: bounds.height/2)
        ctx.scaleBy(x: unit, y: unit)
        let n = Double(items.count)
        let green = Color(light: 0x417966, dark: 0x88C4AB)
        let rust = Color(light: 0xB95836, dark: 0xF0A080)
        func circle(_ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: -r, y: -r, width: 2*r, height: 2*r))
        }
        if !compact {
            ctx.stroke(circle(143), with: .color(t.border), lineWidth: 0.9)
            ctx.stroke(circle(115), with: .color(t.facetLine.opacity(0.6)),
                       style: StrokeStyle(lineWidth: 0.8, dash: [1.6,5]))
            ctx.fill(circle(117), with: .radialGradient(Gradient(colors: [t.facetLight, t.paper.opacity(0)]),
                                                          center: .zero, startRadius: 2, endRadius: 117))
        }
        for (index, item) in items.enumerated() {
            var layer = ctx
            let i = Double(index)
            layer.rotate(by: .radians(i * 2 * .pi/n))
            let active = selected == item.id
            let wave = still ? 0 : sin(seconds * 1.5 + i * 0.92)
            let open = min(1, max(0, (seconds - i * 0.044) / 0.72))
            let grow = 1 - pow(1-open, 3)
            let empty = item.state == .blank
            let length = 34 + grow * ((empty ? 61 : 74) + (active ? 9 : 0) + (empty ? 0 : 4.5 * wave))
            let width = min(60, 33 * 10/n) * (0.94 + (active ? 0.06 : 0))
            let a: Color, b: Color
            switch item.state {
            case .resource: a = green; b = green
            case .strain: a = rust; b = rust
            case .mixed: a = green; b = rust
            case .calm: a = t.dustyBlue; b = a
            case .blank: a = t.borderStrong; b = a
            }
            let base = CGPoint(x: 0, y: -22)
            let tip = CGPoint(x: 0, y: -length)
            if !compact {
                var stem = Path()
                stem.move(to: CGPoint(x: 0, y: -118))
                stem.addLine(to: CGPoint(x: 0, y: -125))
                layer.stroke(stem, with: .color(active ? t.action : t.borderStrong), lineWidth: active ? 1.6 : 0.9)
            }
            guard grow > 0 else { continue }
            for sign in [-1.0, 1.0] {
                let color = sign < 0 ? a : b
                let w = width * sign * grow
                var leaf = Path()
                leaf.move(to: base)
                leaf.addCurve(to: tip, control1: CGPoint(x: w * 0.54, y: -length * 0.44),
                              control2: CGPoint(x: w * 1.13, y: -length * 0.84))
                if !empty {
                    layer.fill(leaf, with: .linearGradient(Gradient(colors: [
                        color.opacity(0.28), color.opacity(active ? 0.94 : 0.80), color.opacity(0.45)
                    ]), startPoint: base, endPoint: tip))
                    for k in 1...3 {
                        var vein = Path()
                        let fraction = Double(k) / 5
                        vein.move(to: base)
                        vein.addQuadCurve(to: tip, control: CGPoint(x: w * fraction, y: -length * 0.7))
                        layer.stroke(vein, with: .color(t.surface.opacity(0.34)), lineWidth: 0.6)
                    }
                }
                layer.stroke(leaf, with: .color(color.opacity(empty ? 0.8 : 0.94)),
                             style: StrokeStyle(lineWidth: active ? 1.7 : 1, dash: empty ? [3,4] : []))
            }
            if !empty {
                let travel = still ? 0.74 : (seconds * 0.19 + i * 0.271).truncatingRemainder(dividingBy: 1)
                let size = 1.2 + 1.2 * sin(travel * .pi)
                layer.translateBy(x: 0, y: -25 - (length - 28) * travel)
                layer.fill(circle(size * 2.2), with: .color(t.surface.opacity(0.18)))
                layer.fill(circle(size), with: .color(t.surface.opacity(0.9)))
            }
        }
        ctx.fill(circle(22), with: .color(t.surface))
        ctx.stroke(circle(22), with: .color(t.facetLine.opacity(0.85)), lineWidth: 1)
    }
}

struct MapPortraitView: View {
    let map: LifeMapSession
    @Environment(\.theme) private var t
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var inner = false
    @State private var selected: String?
    @State private var paused = false
    @State private var page = 0
    private var themes: Bool { map.book.canShowInsights || map.book.innerPortrait.contains { $0.fromAI } }
    private var personal: Bool { inner && themes }
    var body: some View {
        let report = personal ? map.book.insights : MapInsights(findings: [])
        let visible = personal ? map.book.personalItems(report) : Array(map.book.portrait.dropFirst(page*10).prefix(10))
        let chosen = visible.first { $0.id == selected } ?? visible.first { $0.state != .blank } ?? visible.first
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(personal ? "Что я замечаю в себе" : "Моя жизнь сейчас").font(t.font.sectionTitle)
                Spacer()
                if !reduce {
                    Button {
                        paused.toggle()
                    } label: {
                        Image(systemName: paused ? "play.circle" : "pause.circle")
                            .font(.title2).frame(width: 44, height: 44)
                    }.accessibilityLabel(paused ? "Включить движение" : "Остановить движение")
                        .accessibilityIdentifier("lifeMap.motion")
                }
            }
            if themes {
                Picker("Слой карты", selection: $inner) {
                    Text("Сферы жизни").tag(false)
                    Text("О себе").tag(true)
                }.pickerStyle(.segmented)
            }
            MapBloom(items: visible, selected: chosen?.id, paused: paused) { id in selected = id }
                .frame(maxWidth: 388).frame(maxWidth: .infinity)
            if map.book.areas.count > 10 && !personal {
                HStack {
                    Button("Назад") { page -= 1 }.disabled(page == 0)
                    Spacer()
                    Text("Лист \(page+1)").font(t.font.caption)
                    Spacer()
                    Button("Ещё сферы") { page += 1 }.disabled((page+1)*10 >= map.book.areas.count)
                }
            }
            if let chosen {
                PageCard {
                    HStack {
                        MapAreaIcon(id: chosen.id, fallback: chosen.icon).foregroundStyle(t.action)
                        Text(chosen.name).font(t.font.stepTitle)
                    }
                    Text(chosen.caption.isEmpty ? chosen.state.rawValue : chosen.caption)
                        .font(t.font.bodyReading).accessibilityIdentifier("lifeMap.selectedState")
                    explanation(chosen)
                    if personal, let item = report.visible.first(where: { f in
                        f.tone != nil && f.sources.contains { $0.record.question.section == chosen.name }
                    }) {
                        Text(item.title).font(t.font.stepTitle)
                        Button("Проверить по ответам") { map.tab = .insights }
                    }
                    if personal, chosen.evidence.isEmpty, let n = chosen.source {
                        Button("Открыть мой ответ") { map.path.append(.history(n, then: nil)) }
                    } else if !personal {
                        Button("Моя отметка") { map.path.append(.area(chosen.id)) }
                            .accessibilityIdentifier("lifeMap.markSelected")
                    }
                }
            }
            DisclosureGroup("Как читать рисунок") { legend(visible) }
                .font(t.font.bodyEmphasized).accessibilityIdentifier("lifeMap.legend")
        }
        .onAppear {
            if !map.book.portrait.contains(where: { $0.state != .blank }) && themes { inner = true }
        }
    }

    private var green: Color { Color(light: 0x417966, dark: 0x88C4AB) }
    private var rust: Color { Color(light: 0xB95836, dark: 0xF0A080) }

    @ViewBuilder private func explanation(_ item: PortraitItem) -> some View {
        if !personal, let mark = map.book.latestMark(item.id) {
            let label: String = switch item.state {
            case .resource: "Зелёный цвет означает, что эта сфера тебя устраивает."
            case .strain: "Оранжевый цвет отмечает то, что беспокоит или не устраивает."
            case .mixed: mark.satisfaction == .mixed
                ? "Два цвета означают, что в этой сфере тебя устраивает лишь часть происходящего."
                : "Два цвета показывают, что эта сфера тебя устраивает и одновременно беспокоит."
            case .calm: "Голубой цвет означает спокойствие. Удовлетворённость пока без оценки."
            case .blank: "Сохранена заметка. Для цвета выбери, что чувствуешь или насколько тебя всё устраивает."
            }
            Text(label).font(t.font.caption).foregroundStyle(t.inkMuted)
                .accessibilityIdentifier("lifeMap.colorReason")
            Text("Твоя отметка · \(mapDate(mark.date))").font(t.font.caption).foregroundStyle(t.inkMuted)
        } else if let key = item.practice, let note = map.book.practices?.first(where: { $0.id == key }) {
            Text("Подсказка из практики · \(mapDate(note.date))")
                .font(t.font.caption).foregroundStyle(t.action)
            ForEach(note.lines.indices, id: \.self) { i in
                let words = note.lines[i].words
                if MapLanguage.fragments([words]).contains(where: { $0.areas == [item.id] && !$0.topics.isEmpty }) {
                    Text("«\(words)»").font(t.font.body)
                }
            }
            Text("Цвет подсказали твои слова. Твоя отметка всегда важнее.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
        } else if item.evidence.isEmpty {
            Text(personal ? "Для цвета пока мало оснований в ответах на эту тему." :
                    "Отметь, что тебя устраивает и что беспокоит, чтобы появился цвет.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
        } else {
            Text(personal ? "Цвет зависит от того, что в ответах на эту тему даёт силы или вызывает трудности." :
                    "Так помощник понял твой ответ. Твоя отметка в этой сфере заменит его предположение.")
                .font(t.font.caption).foregroundStyle(t.inkMuted)
                .accessibilityIdentifier("lifeMap.colorReason")
            sources(item, .resource, green, "Поддерживает")
            sources(item, .strain, rust, "Требует внимания")
        }
    }

    @ViewBuilder private func sources(_ item: PortraitItem, _ tone: MapSignal.Tone,
                                      _ color: Color, _ title: String) -> some View {
        if let ids = item.evidence[tone], !ids.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                line(color, title).font(t.font.caption)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 8)], spacing: 6) {
                    ForEach(ids.sorted(), id: \.self) { n in
                        Button("№\(map.book.question(n)?.label ?? String(n))") {
                            map.path.append(.history(n, then: nil))
                        }
                        .font(t.font.caption).frame(maxWidth: .infinity, minHeight: 44)
                        .background(color.opacity(0.11), in: .rect(cornerRadius: 12))
                        .accessibilityIdentifier("lifeMap.colorSource.\(tone.rawValue).\(n)")
                    }
                }
            }
        }
    }

    private func legend(_ items: [PortraitItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(personal ? "Пять лепестков соответствуют пяти разделам беседы. Нажми на номер, чтобы открыть ответ. Если предположение не подходит, его можно убрать в «Итогах»." :
                     "Каждый лепесток — одна сфера жизни. Цвет задаёт твоя последняя отметка. Пока её нет, возможна подсказка из ответа с ИИ или добавленной практики.")
            line(green, "Поддерживает")
            line(rust, "Требует внимания")
            if items.contains(where: { $0.state == .calm }) { line(t.dustyBlue, "Спокойно") }
            Text("Два цвета показывают обе стороны. Пунктир означает, что оценки пока нет. Размер и движение лепестка служат для оформления.")
                .foregroundStyle(t.inkMuted)
        }.font(t.font.caption)
    }
    private func line(_ color: Color, _ label: String) -> some View {
        HStack { Circle().fill(color).frame(width: 9, height: 9); Text(label) }
    }
}
