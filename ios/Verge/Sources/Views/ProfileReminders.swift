import SwiftUI

private extension ReminderSchedule.Slot {
    var title: LocalizedStringKey { LocalizedStringKey("onboarding.reminders." + rawValue) }
}

struct ReminderCards: View {
    @ObservedObject var vm: MeViewModel
    @Environment(\.theme) private var t
    @Environment(\.dynamicTypeSize) private var type
    @State private var editing: ReminderSchedule.Slot?

    private var expanded: Bool { type >= .xxLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    heading.fixedSize()
                    Spacer()
                    zone.fixedSize()
                }
                VStack(alignment: .leading) { heading; zone }
            }
            if let error = vm.scheduleError {
                if vm.error == nil {
                    ErrorBanner(error: error) { Task { await vm.loadSchedule() } }
                } else {
                    Text("Расписание пока недоступно.").font(t.font.body).foregroundStyle(t.inkMuted)
                }
            } else if let schedule = vm.schedule {
                let layout = expanded ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    ForEach(ReminderSchedule.Slot.allCases) { slot in
                        tile(slot, schedule[slot])
                    }
                }
            } else {
                ProgressView().tint(t.action).frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .sheet(item: $editing) { slot in
            if let schedule = vm.schedule {
                ReminderEditor(vm: vm, slot: slot, time: schedule[slot])
            }
        }
    }

    private var heading: some View {
        Text("me.reminders").font(t.font.displaySerif(23)).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var zone: some View {
        if let schedule = vm.schedule {
            Text(schedule.offsetLabel).font(t.font.caption).foregroundStyle(t.inkMuted)
        }
    }

    private func tile(_ slot: ReminderSchedule.Slot, _ value: ReminderSchedule.Time) -> some View {
        Button { editing = slot } label: {
            let layout = expanded ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                ReminderLandscape(slot: slot)
                    .frame(width: expanded ? 76 : nil, height: expanded ? 70 : 55)
                    .clipShape(RoundedRectangle(cornerRadius: expanded ? 14 : 0))
                VStack(alignment: expanded ? .leading : .center, spacing: 3) {
                    Text(slot.title).font(t.font.caption).foregroundStyle(t.inkMuted)
                    Text(value.label)
                        .font(.custom("Manrope-SemiBold", size: 20, relativeTo: .title3))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
                .padding(.top, expanded ? 2 : 8)
                .padding(.bottom, expanded ? 2 : 12)
                if expanded { Image(systemName: "chevron.right").foregroundStyle(t.inkMuted) }
            }
            .padding(expanded ? 10 : 0)
            .clipShape(.rect(cornerRadius: t.corners.practice, style: .continuous))
            .profileCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(slot.title)).accessibilityValue(value.label)
        .accessibilityHint("Изменить время напоминания")
        .accessibilityIdentifier("me.reminder." + slot.rawValue)
    }
}

private struct ReminderEditor: View {
    @ObservedObject var vm: MeViewModel
    let slot: ReminderSchedule.Slot
    @State private var selection: Date
    @State private var saveError = false
    @Environment(\.theme) private var t
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type

    init(vm: MeViewModel, slot: ReminderSchedule.Slot, time: ReminderSchedule.Time) {
        self.vm = vm
        self.slot = slot
        _selection = State(initialValue: time.pickerDate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if let schedule = vm.schedule {
                        Text("Время напоминания · \(schedule.offsetLabel)")
                            .font(t.font.body).foregroundStyle(t.inkMuted)
                    }
                    DatePicker(slot.title, selection: $selection, displayedComponents: .hourAndMinute)
                        .labelsHidden().datePickerStyle(.wheel)
                        .environment(\.timeZone, .gmt)
                        .disabled(vm.isSaving)
                        .accessibilityIdentifier("me.picker")
                    if saveError {
                        Text("Не удалось сохранить время. Проверь подключение и попробуй ещё раз.")
                            .font(t.font.body).foregroundStyle(t.safety)
                    }
                    AccentButton(title: "common.save", isLoading: vm.isSaving) {
                        Task {
                            do {
                                try await vm.save(.init(pickerDate: selection), for: slot)
                                dismiss()
                            } catch { saveError = true }
                        }
                    }.accessibilityIdentifier("me.reminder.save")
                }.padding(20)
            }
            .background(t.paper.ignoresSafeArea()).navigationTitle(Text(slot.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }.disabled(vm.isSaving)
                        .accessibilityIdentifier("me.reminder.cancel")
                }
            }
        }.interactiveDismissDisabled(vm.isSaving)
        .presentationDetents(type.isAccessibilitySize || saveError ? [.large] : [.height(430), .large])
    }
}
