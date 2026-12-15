import SwiftUI

struct ZerkaloView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var t
    let ticket: MirrorDay.Ticket
    @State private var initial: ZerkaloSession?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if let initial {
                    ZerkaloGame(session: initial, ticket: ticket)
                } else if failed {
                    VStack(spacing: t.spacing.l) {
                        Text("zerkalo.loadError")
                        Button("common.retry", action: load)
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(t.paper)
            .navigationTitle(Text("zerkalo.practice"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.close") { dismiss() }
                        .accessibilityIdentifier("zerkalo.close")
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { if initial == nil { load() } }
    }

    private func load() {
        do {
            var session = ZerkaloQA.firstGame(deck: try ZerkaloDeck.load())
            if let saved = ticket.snapshot, !saved.isEmpty { try session.restore(saved) }
            initial = session
            failed = false
        }
        catch { failed = true }
    }
}

private struct ZerkaloGame: View {
    @State var session: ZerkaloSession
    let ticket: MirrorDay.Ticket
    @State private var saveFailed = false
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AccessibilityFocusState private var questionFocused: Bool
    @State private var showsRules = false
    @State private var nextTap = ContinuousClock.now

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: t.spacing.xl) {
                        Color.clear.frame(height: 0).id("top").accessibilityHidden(true)
                        content
                        Spacer(minLength: t.spacing.m)
                        controls
                    }
                    .padding(.horizontal, t.spacing.section)
                    .padding(.bottom, t.spacing.l)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .topLeading)
                }
                .onChange(of: session.phase) { _, phase in
                    reader.scrollTo("top", anchor: .top)
                    if phase == .card { questionFocused = true }
                }
            }
        }
        .foregroundStyle(t.ink)
        .alert("Не удалось сохранить ход. Попробуй ещё раз.", isPresented: $saveFailed) {
            Button("Закрыть", role: .cancel) {}
        }
        .sheet(isPresented: $showsRules) {
            NavigationStack {
                ScrollView {
                    Text("zerkalo.rulesBody")
                        .font(t.font.longRead)
                        .foregroundStyle(t.ink)
                        .padding(t.spacing.section)
                }
                .frame(maxWidth: .infinity)
                .background(t.paper)
                .navigationTitle(Text("zerkalo.rules"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("common.close") { showsRules = false }
                    }
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .welcome:
            Text("zerkalo.title").font(t.font.dayTitle)
            ProgramArtwork(code: "mirror", size: 194, fallback: "rectangle.portrait")
                .frame(maxWidth: .infinity)
            Text("zerkalo.ask").font(t.font.sectionTitle)
            Text("zerkalo.intro").font(t.font.longRead)
            Label("zerkalo.privacy", systemImage: "lock").font(t.font.caption).foregroundStyle(t.inkMuted)
        case .ready, .card:
            HStack(alignment: .center, spacing: t.spacing.m) {
                if !dynamicTypeSize.isAccessibilitySize {
                    ZerkaloEmblem(direction: session.direction.id)
                }
                VStack(alignment: .leading, spacing: t.spacing.xs) {
                    Text(L10n("zerkalo.progress").format(session.direction.id, session.deck.directions.count))
                        .font(t.font.caption).foregroundStyle(t.inkMuted)
                        .accessibilityIdentifier("zerkalo.progress")
                    Text(verbatim: session.direction.title).font(t.font.dayTitleCompact)
                        .accessibilityIdentifier("zerkalo.direction")
                }
            }
            if session.phase == .card, let card = session.card {
                VStack(alignment: .leading, spacing: t.spacing.xl) {
                    Label(L10n("zerkalo.face").format(card.face), systemImage: "die.face.\(card.face)")
                        .font(t.font.caption)
                    Text(verbatim: card.text).font(t.font.displaySerif(36))
                        .accessibilityFocused($questionFocused)
                        .accessibilityIdentifier("zerkalo.question")
                    Text("zerkalo.silent").font(t.font.caption)
                }
                .padding(t.spacing.section)
                .frame(maxWidth: .infinity, minHeight: 224, alignment: .leading)
                .background(t.action, in: RoundedRectangle(cornerRadius: t.corners.cardLarge))
                .foregroundStyle(t.onAction)
                if session.rerollsLeft > 0 {
                    Button {
                        handleTap {
                            session.reroll()
                            if let question = session.card?.text, UIAccessibility.isVoiceOverRunning {
                                UIAccessibility.post(notification: .announcement, argument: question)
                            }
                        }
                    } label: {
                        Label(L10n("zerkalo.reroll").format(session.rerollsLeft), systemImage: "arrow.triangle.2.circlepath")
                            .font(t.font.bodyEmphasized)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("zerkalo.reroll")
                }
            } else {
                Image(systemName: "die.face.5").font(.largeTitle).accessibilityHidden(true)
                Text("zerkalo.ready").font(t.font.longRead)
            }
        case .action:
            Text("zerkalo.myAction").font(t.font.dayTitleCompact)
            Text(verbatim: session.deck.actionQuestion).font(t.font.sectionTitle)
            Text(verbatim: session.deck.actionHint).font(t.font.longRead)
        case .finished:
            if !dynamicTypeSize.isAccessibilitySize { ZerkaloFinishArt() }
            Text("zerkalo.thanks").font(t.font.dayTitleCompact)
            Text("zerkalo.finishHint").font(t.font.longRead)
        }
    }

    @ViewBuilder private var controls: some View {
        switch session.phase {
        case .welcome, .ready:
            AccentButton(title: "zerkalo.roll", icon: "die.face.5") { handleTap { session.roll() } }
                .accessibilityIdentifier("zerkalo.roll")
            if session.phase == .welcome {
                GhostButton(title: "zerkalo.rules", style: .plain) { showsRules = true }
                    .accessibilityIdentifier("zerkalo.rules")
            }
        case .card:
            AccentButton(title: session.isLastDirection ? "zerkalo.toAction" : "zerkalo.next", icon: "arrow.right") {
                handleTap { session.advance() }
            }
            .accessibilityIdentifier("zerkalo.next")
            if !session.isLastDirection {
                GhostButton(title: "zerkalo.early", style: .plain) { handleTap { session.goToAction() } }
                    .accessibilityIdentifier("zerkalo.early")
            }
        case .action:
            AccentButton(title: "zerkalo.finish") { handleTap { session.finish() } }
                .accessibilityIdentifier("zerkalo.finish")
        case .finished:
            AccentButton(title: "zerkalo.return") { dismiss() }
                .accessibilityIdentifier("zerkalo.return")
        }
    }

    // Protect adjacent controls when a second tap lands on the newly displayed phase.
    private func handleTap(_ action: () -> Void) {
        let now = ContinuousClock.now
        guard now >= nextTap else { return }
        nextTap = now.advanced(by: .milliseconds(300))
        let previous = session
        action()
        do {
            let value = session.phase == .finished ? nil : try session.snapshot()
            try MirrorDay.shared.save(ticket, kind: .classic, snapshot: value)
        } catch {
            session = previous
            saveFailed = true
        }
    }
}
