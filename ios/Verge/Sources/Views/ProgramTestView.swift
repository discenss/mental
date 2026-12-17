import SwiftUI

@MainActor
final class ProgramTestViewModel: ObservableObject {
    @Published private(set) var test: ProgramTest?
    @Published private(set) var finished: ProgramTestKind?
    @Published private(set) var isLoading = false
    @Published private(set) var isSubmitting = false
    @Published var error: APIError?

    private let eid: Int
    private let api: RidgeAPIProtocol

    init(eid: Int, api: RidgeAPIProtocol = RidgeAPI.shared) {
        self.eid = eid
        self.api = api
    }

    func load() async {
        guard test == nil else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            test = try await api.programTest(eid: eid)
        } catch let e as APIError {
            error = e
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
        }
    }

    func submit() async {
        guard !isSubmitting, finished == nil, let kind = test?.kind else { return }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }
        do {
            _ = try await api.submitProgramTest(eid: eid, answers: [:])
            finished = kind
            Haptics.success()
        } catch let e as APIError {
            error = e
            Haptics.error()
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
        }
    }
}

struct ProgramStartOption: View {
    let open: () -> Void
    @Environment(\.theme) private var t

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("По желанию", systemImage: "map").foregroundStyle(t.action).font(t.font.caption)
            Text("Как у тебя дела сейчас?").font(t.font.stepTitle)
            Text("Три вопроса по теме программы. Ответы останутся в карте на этом устройстве. В конце сможешь сравнить их с новыми.")
                .font(t.font.body).foregroundStyle(t.inkMuted)
            GhostButton(title: "Ответить на 3 вопроса", icon: "pencil", action: open)
                .accessibilityIdentifier("program.shortStart")
        }
    }
}

/// v2 expects a transition at each boundary. The API accepts an empty set of
/// responses. The original 10 statements stay in the program, with no made-up answers.
struct ProgramBoundary: View {
    let kind: ProgramTestKind
    let offerStart, hasBaseline: Bool
    let open, reload: () -> Void
    @StateObject private var vm: ProgramTestViewModel
    @Environment(\.theme) private var t

    init(eid: Int, kind: ProgramTestKind, offerStart: Bool, hasBaseline: Bool,
         open: @escaping () -> Void, reload: @escaping () -> Void) {
        self.kind = kind
        self.offerStart = offerStart
        self.hasBaseline = hasBaseline
        self.open = open
        self.reload = reload
        _vm = StateObject(wrappedValue: ProgramTestViewModel(eid: eid))
    }

    var body: some View {
        PageCard {
            Image(systemName: kind == .entry ? "sunrise" : "flag.checkered")
                .font(.title).foregroundStyle(t.action)
            Text(kind == .entry ? "Перед началом" : "Последний день позади")
                .font(t.font.displaySerif(27))
            if hasBaseline {
                Text(kind == .entry
                    ? "Твои ответы уже есть в карте. В конце программы сможешь вернуться к ним и увидеть, что изменилось."
                    : "После завершения можно вернуться к вопросам из карты и посмотреть, что изменилось.")
                    .font(t.font.bodyReading)
            }
            if let error = vm.error { ErrorBanner(error: error, retry: reload) }
            if let test = vm.test, test.kind == kind {
                AccentButton(title: kind == .entry ? "Перейти к первому дню" : "Завершить программу",
                             isLoading: vm.isSubmitting, isDisabled: vm.finished != nil, icon: "arrow.right") {
                    Task {
                        await vm.submit()
                        if vm.finished != nil { reload() }
                    }
                }.accessibilityIdentifier("program.continue")
                if offerStart && kind == .entry {
                    Divider()
                    ProgramStartOption(open: open).disabled(vm.isSubmitting)
                }
                if !test.blocks.isEmpty {
                    DisclosureGroup(kind == .entry ? "Что стоит знать перед началом" : "После программы") {
                        ForEach(Array(test.blocks.enumerated()), id: \.offset) { _, block in
                            if let title = block.title { Text(title).font(t.font.stepTitle) }
                            ContentText(raw: block.text)
                        }
                    }.font(t.font.bodyEmphasized).foregroundStyle(t.ink)
                }
            } else if vm.isLoading {
                ProgressView()
            } else {
                Button("Обновить") { reload(); Task { await vm.load() } }
            }
        }
        .task { await vm.load() }
    }
}
