import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct MirrorRound: Codable, Sendable {
    struct Exchange: Codable, Sendable {
        let question: String
        let answer: String
        let scene: String
    }
    let topic: String
    let focus: String
    let history: [Exchange]
    let choices: [String]
}

struct MirrorRequest: Encodable, Sendable {
    let consent: Bool
    let provider: String
    let round: MirrorRound
}

struct MirrorQuestion: Codable, Sendable {
    let caption, words, scene: String
    let close: Bool
}

struct MirrorEntry: View {
    let open: () -> Void
    @ObservedObject private var day = MirrorDay.shared
    @Environment(\.theme) private var t
    var body: some View {
        let available = day.ticket(for: MirrorDay.owner(guest: false)) != nil
        Button(action: open) {
            HStack(spacing: 14) {
                ProgramArtwork(code: "mirror", size: 62, fallback: "die.face.5")
                VStack(alignment: .leading, spacing: 5) {
                    Text("Зеркало").font(t.font.stepTitle)
                    Text(day.caption(guest: false)).font(t.font.caption).foregroundStyle(t.inkMuted)
                }.multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: available ? "chevron.right" : "checkmark.circle.fill")
                    .font(available ? .footnote : .title3).foregroundStyle(available ? t.inkMuted : t.action)
            }
            .foregroundStyle(t.ink).padding(t.spacing.l)
            .background(t.surface, in: .rect(cornerRadius: t.corners.practice))
            .overlay(RoundedRectangle(cornerRadius: t.corners.practice).strokeBorder(t.border))
        }.buttonStyle(MirrorCardStyle()).disabled(!available).accessibilityIdentifier("zerkalo.entry")
    }
}

// Keep the next available day legible after the button becomes inactive.
private struct MirrorCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct MirrorPlayView: View {
    @ObservedObject private var day = MirrorDay.shared
    @Environment(\.dismiss) private var dismiss
    @State private var ticket: MirrorDay.Ticket?
    let guest: Bool

    init(guest: Bool = false) {
        self.guest = guest
        _ticket = State(initialValue: MirrorDay.shared.ticket(for: MirrorDay.owner(guest: guest)))
    }

    var body: some View {
        Group {
            if let ticket {
                if ticket.kind == .classic || (ticket.snapshot == "" && ZerkaloQA.opensClassic) {
                    ZerkaloView(ticket: ticket)
                } else {
                    MirrorRoundView(guest: guest, ticket: ticket)
                }
            } else {
                ContentUnavailableView {
                    Label("Зеркало", systemImage: "die.face.5")
                } description: {
                    Text(day.caption(guest: guest))
                } actions: {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .onChange(of: day.today) { _, _ in dismiss() }
    }
}

private struct MirrorRoundView: View {
    let guest: Bool
    let ticket: MirrorDay.Ticket
    init(guest: Bool, ticket: MirrorDay.Ticket) {
        self.guest = guest
        self.ticket = ticket
        _bridge = StateObject(wrappedValue: MirrorBridge(ticket: ticket))
    }
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @StateObject private var bridge: MirrorBridge
    @State private var offer: MapAssistant?
    @State private var confirming = false
    @State private var unavailable = false
    @State private var checking = false
    @State private var closing = false
    @State private var classic = false

    var body: some View {
        NavigationStack {
            ZStack {
                t.paper.ignoresSafeArea()
                MirrorPage(bridge: bridge)
                if bridge.failed {
                    ContentUnavailableView {
                        Label("Не удалось открыть игру", systemImage: "die.face.5")
                    } actions: {
                        Button("Попробовать ещё раз") { bridge.load() }
                        if !bridge.playing { Button("Классическая игра") { classic = true } }
                    }
                    .background(t.paper)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") {
                        if !bridge.finished && (bridge.dirty || bridge.playing) { closing = true } else { dismiss() }
                    }.accessibilityIdentifier("mirror.close")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if guest {
                        Text("На устройстве").font(t.font.caption).foregroundStyle(t.inkMuted)
                    } else if checking {
                        ProgressView()
                    } else {
                        Button {
                            if bridge.provider != nil { bridge.assist(nil) }
                            else { Task { await checkProvider() } }
                        } label: {
                            Label(bridge.provider == nil ? "Вопросы с ИИ" : "ИИ включён",
                                  systemImage: bridge.provider == nil ? "sparkles" : "checkmark.circle.fill")
                                .labelStyle(.titleAndIcon).font(t.font.caption)
                        }.disabled(bridge.finished).accessibilityIdentifier("mirror.ai")
                    }
                    if !bridge.playing {
                        Menu {
                            Button("Классическая игра", systemImage: "rectangle.stack") { classic = true }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }.accessibilityLabel("Другие режимы")
                    }
                }
            }
        }
        .tint(t.action)
        .interactiveDismissDisabled()
        .sheet(isPresented: $classic, onDismiss: {
            if MirrorDay.shared.current != nil { dismiss() }
        }) { ZerkaloView(ticket: ticket) }
        .onChange(of: bridge.requestedClose) { _, close in if close { dismiss() } }
        .sheet(item: $bridge.voice, onDismiss: { bridge.finishVoice(nil) }) { draft in
            MirrorDictationView(draft: draft) { text in bridge.finishVoice(text) }
        }
        .alert("Вопросы с ИИ на одну партию?", isPresented: $confirming) {
            Button("Играть на устройстве", role: .cancel) {}
            Button("Включить") { bridge.assist(offer?.provider) }
        } message: {
            Text("Для каждого нового вопроса сервер Verge передаст в \(offer?.name ?? "сервис ИИ") вашу ситуацию, уточнение, вопросы и отправленные ответы этой партии. Карта жизни и черновики останутся на телефоне. Не указывайте имена и контакты. Отключить ИИ можно вверху экрана.")
        }
        .alert("Помощник сейчас недоступен", isPresented: $unavailable) {
            Button("Продолжить на устройстве", role: .cancel) {}
        } message: { Text("Проверьте подключение и вход в Verge. Кубик и карты работают без интернета.") }
        .alert("Закрыть «Зеркало»?", isPresented: $closing) {
            Button("Остаться", role: .cancel) {}
            if bridge.playing {
                Button("Сделать паузу") { bridge.pause() }
                Button("Завершить на сегодня", role: .destructive) { bridge.end() }
            } else {
                Button("Закрыть", role: .destructive) { dismiss() }
            }
        } message: {
            Text(bridge.playing ? "Можно продолжить до полуночи. Если завершишь сейчас, ответы удалятся, а новую ситуацию можно будет разобрать завтра." :
                "Черновик не сохранится. Сегодня можно будет начать снова.")
        }
        .alert("Не удалось сохранить партию", isPresented: $bridge.storageFailure) {
            Button("Остаться", role: .cancel) {}
            Button("Закрыть без последних изменений") { dismiss() }
        }
    }

    @MainActor private func checkProvider() async {
        guard !guest, !checking else { return }
        checking = true
        defer { checking = false }
        if let service = try? await RidgeAPI.shared.mapAssistant(),
           let name = service.provider, ["openai", "anthropic"].contains(name), !bridge.finished {
            offer = service
            confirming = true
        } else { unavailable = true }
    }
}

/// The bundled page cannot navigate or access the network. Only native UI can grant consent.
@MainActor private final class MirrorBridge: NSObject, ObservableObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    @Published private(set) var provider: String?
    @Published private(set) var dirty = false
    @Published private(set) var finished = false
    @Published var failed = false
    @Published private(set) var requestedClose = false
    @Published private(set) var playing: Bool
    @Published var storageFailure = false
    private let ticket: MirrorDay.Ticket

    init(ticket: MirrorDay.Ticket) {
        self.ticket = ticket
        self.playing = ticket.snapshot != ""
    }

    func pause() {
        web?.evaluateJavaScript("window.mirrorSnapshot()") { [weak self] value, _ in
            guard let self else { return }
            do {
                if let value = value as? String {
                    try MirrorDay.shared.save(self.ticket, kind: .web, snapshot: value)
                }
                self.requestedClose = true
            } catch { self.storageFailure = true }
        }
    }

    func end() {
        do {
            try MirrorDay.shared.save(ticket, kind: .web, snapshot: nil)
            finished = true
            requestedClose = true
        } catch { storageFailure = true }
    }
    @Published var voice: MirrorVoiceDraft?
    private var voiceReply: (@MainActor @Sendable (Any?, String?) -> Void)?

    // SwiftUI is tearing the graph down here. Cancelling pending calls must
    // not publish changes to the view being destroyed.
    func detach() {
        generation += 1
        work?.cancel()
        web = nil
        let reply = voiceReply
        voiceReply = nil
        reply?(NSNull(), nil)
    }

    func finishVoice(_ text: String?) {
        let reply = voiceReply
        voiceReply = nil
        voice = nil
        if let text { reply?(text, nil) }
        else { reply?(NSNull(), nil) }
    }

    weak var web: WKWebView?
    private var generation = 0
    private var work: Task<Void, Never>?
    func load() {
        failed = false
        guard let file = Bundle.main.url(forResource: "MirrorGame", withExtension: "html"),
              let html = try? String(contentsOf: file, encoding: .utf8) else { failed = true; return }
        let mirror = UIImage(named: "verge-art-mirror")?.jpegData(compressionQuality: 0.85)
        let source = html.replacingOccurrences(of: "__MIRROR_JPEG__", with: mirror?.base64EncodedString() ?? "")
        web?.loadHTMLString(source, baseURL: nil)
    }
    func assist(_ value: String?) {
        generation += 1
        work?.cancel()
        provider = value
        web?.evaluateJavaScript(value == nil ? "window.mirrorAI(false)" : "window.mirrorAI(true)")
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.absoluteString == "about:blank" && action.targetFrame?.isMainFrame == true ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("typeof window.mirrorAI === 'function'") { [weak self] result, _ in
            guard let self else { return }
            guard result as? Bool == true else { self.failed = true; return }
            if self.playing {
                guard let saved = MirrorDay.shared.current, saved.id == self.ticket.id,
                      let payload = saved.snapshot else { self.requestedClose = true; return }
                webView.callAsyncJavaScript("return window.mirrorRestore(payload)", arguments: ["payload": payload],
                                            in: nil, in: .page) { [weak self] result in
                    if case .failure = result { self?.failed = true }
                }
            }
            if self.provider != nil { webView.evaluateJavaScript("window.mirrorAI(true)") }
        }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finishVoice(nil)
        assist(nil)
        failed = true
    }
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.webView === web,
              let msg = message.body as? [String: Any] else { replyHandler(nil, "invalid"); return }
        switch msg["kind"] as? String {
        case "dismiss":
            requestedClose = finished
            replyHandler(finished, nil)
        case "move":
            guard !finished, let payload = msg["value"] as? String else { replyHandler(nil, "invalid"); return }
            let complete = msg["finished"] as? Bool == true
            do {
                try MirrorDay.shared.save(ticket, kind: .web, snapshot: complete ? nil : payload)
                playing = true
                if complete {
                    finished = true
                    assist(nil)
                }
                replyHandler(true, nil)
            } catch { replyHandler(nil, "unavailable") }
        case "state":
            dirty = msg["dirty"] as? Bool ?? true
            // The page reports drafts. Only a committed move can finish the day.
            replyHandler(true, nil)
        case "dictate":
            guard !finished, voiceReply == nil,
                  let field = msg["field"] as? String, let text = msg["text"] as? String,
                  let draft = MirrorVoiceDraft(field: field, text: text) else {
                replyHandler(nil, "invalid"); return
            }
            voiceReply = replyHandler
            voice = draft
        case "copy":
            guard let content = msg["text"] as? String, !content.isEmpty, content.count < 36000 else {
                replyHandler(nil, "empty"); return
            }
            UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: content]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
            replyHandler(true, nil)
        case "question":
            guard let provider, !finished, let raw = msg["round"] as? String, raw.utf8.count < 110000,
                  let input = try? JSONDecoder().decode(MirrorRound.self, from: Data(raw.utf8)),
                  input.history.count < 6, input.choices.count <= 4 else {
                replyHandler(nil, "offline"); return
            }
            let id = generation
            work?.cancel()
            work = Task { [weak self] in
                do {
                    try Task.checkCancellation()
                    let q = try await RidgeAPI.shared.mirrorQuestion(input, provider: provider)
                    guard self?.generation == id, !Task.isCancelled else { replyHandler(nil, "cancelled"); return }
                    replyHandler(["caption": q.caption, "words": q.words, "scene": q.scene, "close": q.close], nil)
                } catch { replyHandler(nil, "offline") }
            }
        default: replyHandler(nil, "invalid")
        }
    }
}

private struct MirrorPage: UIViewRepresentable {
    let bridge: MirrorBridge
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "mirror")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = bridge
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.keyboardDismissMode = .interactive
        bridge.web = view
        bridge.load()
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: ()) {
        let bridge = view.navigationDelegate as? MirrorBridge
        bridge?.detach()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "mirror", contentWorld: .page)
        view.navigationDelegate = nil
    }
}
