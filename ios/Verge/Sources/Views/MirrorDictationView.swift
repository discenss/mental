import SwiftUI

struct MirrorVoiceDraft: Identifiable {
    let id = UUID()
    let title: String
    let original: String
    let limit: Int

    init?(field: String, text: String) {
        switch field {
        case "point": (title, limit) = ("Уточнение", 300)
        case "topic": (title, limit) = ("Ваша ситуация", 2000)
        case "reply": (title, limit) = ("Ваш ответ", 4000)
        default: return nil
        }
        // HTML textarea maxlength counts UTF-16 code units.
        guard text.utf16.count <= limit else { return nil }
        original = text
    }

    func canInsert(_ text: String) -> Bool {
        text != original && text.utf16.count <= limit && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct MirrorDictationView: View {
    let draft: MirrorVoiceDraft
    let finish: (String?) -> Void
    @Environment(\.theme) private var t
    @Environment(\.scenePhase) private var phase
    @StateObject private var speech = SpeechRecorder()
    @State private var text: String
    @FocusState private var editing: Bool

    init(draft: MirrorVoiceDraft, finish: @escaping (String?) -> Void) {
        self.draft = draft
        self.finish = finish
        _text = State(initialValue: draft.original)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: t.spacing.m) {
                    DictationControls(speech: speech, text: text, identifier: "mirror.voice.toggle") {
                        editing = false
                    }
                    if speech.quiet || speech.errorMessage != nil {
                        Text(speech.errorMessage ?? SpeechRecorder.noInput)
                            .font(t.font.caption).foregroundStyle(t.action)
                    }
                    TextEditor(text: $text)
                        .font(t.font.bodyReading).scrollContentBackground(.hidden)
                        .frame(minHeight: 170).padding(t.spacing.m)
                        .background(t.surface, in: .rect(cornerRadius: t.corners.input))
                        .overlay(RoundedRectangle(cornerRadius: t.corners.input).strokeBorder(t.border))
                        .focused($editing).disabled(speech.busy)
                        .accessibilityLabel(draft.title).accessibilityIdentifier("mirror.voice.editor")
                    if text.utf16.count > draft.limit {
                        Text("Сократите текст до \(draft.limit) знаков.").font(t.font.caption).foregroundStyle(t.action)
                    }
                    Text(SpeechRecorder.simulatorDecoder
                         ? "Голос распознаётся на этом Mac. Текст можно поправить перед вставкой."
                         : "Речь распознаёт Apple. Текст можно поправить перед вставкой.")
                        .font(t.font.caption).foregroundStyle(t.inkMuted)
                }.padding(t.spacing.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                AccentButton(title: "Вставить текст", icon: "checkmark") { finish(text) }
                    .disabled(speech.busy || !draft.canInsert(text))
                    .accessibilityIdentifier("mirror.voice.insert")
                    .padding(.horizontal, t.spacing.xl).padding(.vertical, t.spacing.s)
                    .background(t.paper)
            }
            .background(t.paper)
            .foregroundStyle(t.ink)
            .navigationTitle(draft.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { speech.stop(); finish(nil) }.accessibilityIdentifier("mirror.voice.cancel")
                }
            }
        }
        .tint(t.action)
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "verge_qa_manual_voice") { return }
            #endif
            speech.start(locale: Locale(identifier: "ru-RU"), existing: text)
        }
        .onChange(of: speech.transcript) { _, value in text = value }
        .onChange(of: phase) { _, phase in
            if phase == .background { speech.stop() }
        }
        .onDisappear { speech.stop() }
        .interactiveDismissDisabled(speech.busy || text != draft.original)
    }
}
