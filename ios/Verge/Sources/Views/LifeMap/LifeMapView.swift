import SwiftUI
import UniformTypeIdentifiers

struct LifeMapEntry: View {
    let onboarding: Bool
    @State private var preview: [PortraitItem] = []
    @State private var inProgress = false
    @State private var hasMap = false
    @State private var progress: String?
    let open: () -> Void

    private var title: String {
        guard onboarding else { return "Моя карта жизни" }
        if inProgress { return "Продолжить карту жизни" }
        return hasMap ? "Открыть карту жизни" : "Составить карту жизни"
    }
    @Environment(\.theme) private var t
    @ScaledMetric private var iconSize: CGFloat = 58

    var body: some View {
        Button(action: open) {
            HStack(spacing: t.spacing.m) {
                if preview.isEmpty {
                    LifeMapLandscape()
                        .frame(width: min(iconSize, 70), height: min(iconSize, 70))
                        .background(t.actionSubtle.opacity(0.55))
                        .clipShape(.circle)
                        .overlay(Circle().strokeBorder(t.border))
                } else {
                    MapBloom(items: preview, compact: true).frame(width: 66, height: 66)
                }
                VStack(alignment: .leading, spacing: t.spacing.xs) {
                    Text(title)
                        .font(t.font.stepTitle)
                    Text(progress ?? (hasMap ? "Сферы жизни, ответы и изменения" : "20 вопросов · 40–60 минут, можно частями"))
                        .font(t.font.caption)
                        .foregroundStyle(t.inkMuted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(t.inkMuted).font(.footnote)
            }
            .padding(t.spacing.l)
            .background(t.surface, in: .rect(cornerRadius: t.corners.practice))
            .overlay(RoundedRectangle(cornerRadius: t.corners.practice).strokeBorder(t.border))
        }
        .foregroundStyle(t.ink)
        .multilineTextAlignment(.leading)
        .accessibilityIdentifier("lifeMap.entry")
        .task {
            guard let book = try? LifeMapFile.current?.read() else { return }
            hasMap = book.hasDrawing || !book.answers.isEmpty
            inProgress = book.next != nil && (book.started || !book.drafts.isEmpty || !book.answers.isEmpty)
            if inProgress, let next = book.next, !book.isRepeating, book.round == nil {
                let position = "Вопрос \(next) из \(book.numbers.count)"
                progress = book.drafts[next]?.isEmpty == false ? "\(position) · черновик сохранён" : position
            } else { progress = nil }
            let areas = book.portrait
            if areas.contains(where: { $0.state != .blank }) {
                preview = Array(areas.prefix(10))
            } else if book.canShowInsights && !book.isRepeating {
                preview = book.personalItems(book.insights)
            } else {
                preview = book.hasDrawing ? book.innerPortrait : []
            }
        }
    }
}

enum ProgramVisit: Identifiable {
    case start(Int), changes(Int), map
    var id: String { String(describing: self) }
}

struct LifeMapView: View {
    var visit: ProgramVisit?
    var onFinish: (() -> Void)?
    let onEnrolled: () -> Void
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var session: LifeMapSession?
    @State private var failed = false

    var body: some View {
        Group {
            if let session {
                LifeMapNavigation(map: session, onFinish: onFinish, onEnrolled: onEnrolled)
            } else if failed {
                VStack(spacing: t.spacing.l) {
                    Text("Не удалось открыть карту").font(t.font.sectionTitle)
                    Text("Проверь вход в аккаунт и доступ к файлам на iPhone.")
                    AccentButton(title: "Попробовать ещё раз", action: load)
                    Button("Закрыть") { dismiss() }
                }.padding(t.spacing.xl)
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(t.paper)
        .font(t.font.body)
        .foregroundStyle(t.ink)
        .tint(t.action)
        .onAppear { if session == nil { load() } }
        .onChange(of: phase) { _, new in if new != .active { session?.flush() } }
        .onDisappear { session?.cancelReflection(); session?.flush() }
        .interactiveDismissDisabled(session?.saveFailed == true || session?.busy == true)
    }

    private func load() {
        let api = RidgeAPI.shared
        guard let id = api.userId else { failed = true; return }
        let file = LifeMapFile(userID: id, server: api.baseURL)
        do { session = try LifeMapSession(file: file, api: api) }
        catch { failed = true }
        guard let session else { return }
        switch visit {
        case .start(let id):
            session.book.startRound(id, entry: true)
            if let n = session.book.round?.remaining.first { session.start(at: n) }
        case .changes(let id):
            session.path = [.changes(id)]
        default: break
        }
    }
}

struct LifeMapNavigation: View {
    @Bindable var map: LifeMapSession
    let onFinish: (() -> Void)?
    var switchExample: (() -> Void)? = nil
    var example = false
    let onEnrolled: () -> Void
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @State private var assistantSettings = false
    @State private var confirmErase = false
    @State private var document: MapTextFile?
    @State private var showExport = false
    @State private var exportFailed = false

    var body: some View {
        NavigationStack(path: $map.path) {
            LifeMapPage {
                if map.book.started {
                    MapOverview(map: map)
                } else {
                    introduction
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if map.book.started, let onFinish {
                    GhostButton(title: "В приложение без программы", style: .plain) {
                        map.flush()
                        if !map.saveFailed { onFinish() }
                    }
                    .accessibilityIdentifier("lifeMap.finish")
                    .padding(.horizontal)
                    .background(t.paper)
                    .overlay(alignment: .top) { Divider() }
                }
            }
            .navigationTitle(example ? "Пример" : map.book.started ? "Моя карта" : "Карта жизни")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let switchExample {
                        Button(example ? "Пройти самому" : "Пример", action: switchExample)
                            .accessibilityIdentifier("lifeMap.switch")
                    } else {
                        Button("Закрыть") {
                            map.flush()
                            if !map.saveFailed { dismiss() }
                        }
                        .accessibilityIdentifier("lifeMap.close")
                    }
                }
                ToolbarItem(placement: .primaryAction) { options }
            }
            .navigationDestination(for: LifeMapSession.Screen.self) { screen in
                destination(screen)
            }
        }
        .sheet(isPresented: $assistantSettings) { MapAssistantView(map: map) }
        .confirmationDialog("Удалить всю карту с этого iPhone?", isPresented: $confirmErase,
                            titleVisibility: .visible) {
            Button("Удалить карту и все ответы", role: .destructive) { map.delete() }
            Button("Отмена", role: .cancel) {}
        }
        .fileExporter(isPresented: $showExport, document: document, contentType: .plainText,
                      defaultFilename: document?.name ?? "Карта") { result in
            document = nil
            if case .failure = result { exportFailed = true }
        }
        .alert("Не удалось экспортировать файл", isPresented: $exportFailed) {}
        .safeAreaInset(edge: .top) {
            if map.saveFailed {
                VStack {
                    Text("Не удалось сохранить изменения. Проверь свободное место на iPhone.")
                    Button("Повторить сохранение") { map.flush() }
                }.padding().background(t.surface)
            }
        }
    }

    private var options: some View {
        Menu {
            Button("Уточнения с ИИ", systemImage: "sparkles") { assistantSettings = true }
            Button("Сохранить список вопросов", systemImage: "doc.text") {
                document = MapTextFile(name: "Вопросы", text: map.book.guide.cleanText)
                showExport = true
            }
            if map.book.started {
                Button("Сохранить личные записи", systemImage: "square.and.arrow.up") {
                    guard let text = map.book.export else { return }
                    document = MapTextFile(name: "Карта жизни", text: text)
                    showExport = true
                }.disabled(map.book.isRepeating)
                Button("Удалить карту", systemImage: "trash", role: .destructive) { confirmErase = true }
            }
        } label: {
            Image(systemName: "ellipsis.circle").accessibilityLabel("Действия с картой")
        }
        .accessibilityIdentifier("lifeMap.options")
    }

    @ViewBuilder
    private func destination(_ screen: LifeMapSession.Screen) -> some View {
        switch screen {
        case .question(let number):
            if let q = map.book.question(number) {
                MapQuestionView(map: map, question: q).id(number)
            }
        case .history(let number, let next):
            MapAnswerView(map: map, number: number, next: next)
        case .repeatQuestions:
            MapRepeatView(map: map)
        case .changes(let id):
            MapChangesView(map: map, id: id) {
                map.flush()
                guard !map.saveFailed else { return }
                if example { map.home(.portrait) } else { dismiss() }
            }
        case .area(let id):
            if let area = map.book.area(id) { MapAreaView(map: map, area: area) }
        case .pickFocus, .goals, .suggestion, .catalog, .module:
            MapProgramView(map: map, screen: screen, onEnrolled: onEnrolled)
        }
    }

    @ViewBuilder private var introduction: some View {
        LifeMapLandscape().frame(height: 82)
        Text("Что в твоей жизни сейчас важно?").font(t.font.sectionTitle)
        Text("Сравни свои ответы, посмотри, что повторяется, и выбери, с чего начать. Оценить сферы жизни можно отдельно.")
            .font(t.font.body)
        PageCard {
            Label("20 открытых вопросов · 5 тем", systemImage: "text.bubble")
            Label("Примерно 40–60 минут", systemImage: "clock")
            Label("Можно прерваться и продолжить позже", systemImage: "pause.circle")
        }
        .foregroundStyle(Color(light: 0x2B6458, dark: 0x96C9B3))
        Text("Отвечай голосом или текстом. Любой вопрос можно пропустить.")
            .font(t.font.body)
        Text("Ответы и черновики хранятся на этом устройстве. Помощник получит ответ только с твоего разрешения.")
            .font(t.font.caption).foregroundStyle(t.inkMuted)
        AccentButton(title: "Начать с первого вопроса", icon: "arrow.right") { map.start(at: 1) }
            .accessibilityIdentifier("lifeMap.start")
        GhostButton(title: "Сначала отметить сферы жизни", icon: "map", style: .plain) { map.start() }
            .accessibilityIdentifier("lifeMap.startAreas")
        MapAssistantButton(map: map).frame(maxWidth: .infinity)
    }
}

struct LifeMapPage<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var t

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: t.spacing.l) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, t.spacing.section)
                .padding(.vertical, t.spacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(t.paper)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MapTextFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    let name, text: String

    init(name: String, text: String) { self.name = name; self.text = text }
    init(configuration: ReadConfiguration) throws {
        name = configuration.file.filename ?? "Карта"
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// The five points stand for the five sections of the interview.
private struct LifeMapLandscape: View {
    @Environment(\.theme) private var t
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let sun = min(w * 0.31, 55)
            context.fill(Path(ellipseIn: CGRect(x: w * 0.68 - (w < 100 ? sun * 0.65 : 0),
                                                y: w < 100 ? h * 0.15 : 5, width: sun, height: sun)),
                         with: .color(t.facetMid))
            for i in 0..<3 {
                let d = CGFloat(i)
                var line = Path()
                line.move(to: CGPoint(x: 0, y: h * (0.35 + d * 0.17)))
                line.addCurve(to: CGPoint(x: w, y: h * (0.23 + d * 0.22)),
                              control1: CGPoint(x: w*0.42, y: h * (1.4 - d*0.52)),
                              control2: CGPoint(x: w*0.55, y: h * (0.1 + d*0.65)))
                let color = [t.dustyBlue, t.sage, t.action][i]
                var fill = line
                fill.addLine(to: CGPoint(x: w, y: h))
                fill.addLine(to: CGPoint(x: 0, y: h))
                fill.closeSubpath()
                context.fill(fill, with: .color(color.opacity(0.15)))
                context.stroke(line, with: .color(color.opacity(0.8)), lineWidth: 1)
                if i == 2 {
                    let radius = min(w / 28, 4)
                    for j in 1...5 {
                        let a = CGFloat(j) / 6
                        let p = line.trimmedPath(from: 0, to: a).currentPoint ?? .zero
                        let dot = Path(ellipseIn: CGRect(x: p.x-radius, y: p.y-radius, width: 2*radius, height: 2*radius))
                        context.fill(dot, with: .color(t.action))
                        context.stroke(dot, with: .color(t.paper), lineWidth: 1.5)
                    }
                }
            }
        }.clipShape(.rect(cornerRadius: t.corners.practice)).accessibilityHidden(true)
    }
}
