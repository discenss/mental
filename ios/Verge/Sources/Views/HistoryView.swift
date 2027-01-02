import SwiftUI

/// Вкладка «История» — дневник.
///
/// Композиция с `HistoryView` Rhythmos: месячный календарь как навигатор/фильтр,
/// под ним лента карточек. Два разных пустых состояния: «истории ещё нет» (с CTA
/// на «Сегодня») и «в этот день записей нет» (тихая карточка).
struct HistoryView: View {
    let goToToday: () -> Void

    @StateObject private var vm = HistoryViewModel()
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t

    var body: some View {
        ZStack {
            t.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: t.spacing.xl) {
                    VergePageTitle(title: "history.title")
                    if let error = vm.error {
                        ErrorBanner(error: error) { Task { await vm.load() } }
                    }

                    MonthCalendarStrip(
                        month: vm.visibleMonth,
                        selected: vm.selectedDate,
                        markedDays: vm.daysWithEntries,
                        onSelect: { vm.select($0) },
                        onShiftMonth: { vm.shiftMonth(by: $0) })

                    content
                }
                .padding(t.spacing.xl)
            }
            .refreshable { await vm.load() }
        }
        .navigationTitle(Text("history.title"))
        .toolbar(.hidden, for: .navigationBar)
        .task { await vm.load() }
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading && vm.entries.isEmpty {
            ProgressView().tint(t.terracotta).frame(maxWidth: .infinity, minHeight: 160)
        } else if vm.entries.isEmpty {
            VStack(alignment: .leading, spacing: t.spacing.m) {
                Text("history.empty")
                    .font(t.font.displaySerif(23)).foregroundStyle(t.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("history.emptyBody").font(t.font.bodyReading).foregroundStyle(t.inkMuted)
                AccentButton(title: "history.goToday", icon: "arrow.right", action: goToToday)
                    .accessibilityIdentifier("history.goToday")
            }
        } else {
            let visible = vm.visibleEntries
            if visible.isEmpty {
                // второе пустое состояние: день выбран, но записей в нём нет
                PageCard {
                    HStack(spacing: t.spacing.m) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(.system(size: 20))
                            .foregroundStyle(t.inkWhisper)
                            .accessibilityHidden(true)
                        Text("history.emptyDay")
                            .font(t.font.body)
                            .foregroundStyle(t.inkMuted)
                    }
                }
                Button {
                    vm.select(nil)
                } label: {
                    Text("history.allEntries")
                        .font(t.font.bodyEmphasized)
                        .foregroundStyle(t.action).frame(minHeight: 44)
                }
            } else {
                LazyVStack(spacing: t.spacing.m) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, entry in
                        NavigationLink {
                            JournalEntryDetailView(entry: entry)
                        } label: {
                            JournalEntryCard(entry: entry)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("history.entry")
                        .staggerIn(index: min(index, 8))
                    }
                }
            }
        }
    }
}

// MARK: - Календарь

/// Monday-first calendar. Today has a ring, selection has a solid fill, and a dot
/// below the number indicates a journal entry independently of either state.
struct MonthCalendarStrip: View {
    let month: Date
    let selected: Date?
    let markedDays: Set<Date>
    let onSelect: (Date?) -> Void
    let onShiftMonth: (Int) -> Void

    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t
    @Environment(\.accessibilityReduceMotion) private var reduce
    @ScaledMetric(relativeTo: .body) private var numeralSize: CGFloat = 21
    @ScaledMetric(relativeTo: .body) private var daySize: CGFloat = 34
    private var diameter: CGFloat { min(daySize, 41) }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.locale = language.current.locale
        return c
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                monthButton(-1)
                Text(DateFormatting.monthTitle(month, language: language.current))
                    .font(t.font.calendarMonth).foregroundStyle(t.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("history.month")
                monthButton(1)
            }
            .padding(.bottom, 10)

            HStack(spacing: 0) {
                let weekdays = DateFormatting.weekdaySymbols(language: language.current)
                ForEach(weekdays.indices, id: \.self) { index in
                    Text(weekdays[index])
                        .font(t.font.labelUppercase).tracking(0.5)
                        .foregroundStyle(index >= 5 ? t.action : t.inkMuted)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 6)
            Rectangle().fill(t.border).frame(height: 0.6).padding(.horizontal, 6).padding(.bottom, 5)
            ForEach(weeks, id: \.first) { week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { date in dayCell(date) }
                }
            }
        }
        .font(t.font.calendarDay(size: min(numeralSize, 29)))
        .padding(12)
        .background(t.surface, in: .rect(cornerRadius: t.corners.practice))
        .overlay(RoundedRectangle(cornerRadius: t.corners.practice).strokeBorder(t.border, lineWidth: 0.8))
    }

    private func monthButton(_ delta: Int) -> some View {
        Button {
            withAnimation(reduce ? nil : .easeInOut(duration: 0.18)) { onShiftMonth(delta) }
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(t.action)
                .frame(width: 34, height: 34).background(t.actionSubtle.opacity(0.65), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta < 0 ? "Предыдущий месяц" : "Следующий месяц")
        .accessibilityIdentifier(delta < 0 ? "history.previous" : "history.next")
    }

    private func dayCell(_ date: Date) -> some View {
        let cal = calendar
        let number = cal.component(.day, from: date)
        let inMonth = cal.isDate(date, equalTo: month, toGranularity: .month)
        let isSelected = selected.map { cal.isDate($0, inSameDayAs: date) } ?? false
        let hasEntries = markedDays.contains(cal.startOfDay(for: date))
        let isToday = cal.isDateInToday(date)
        let weekend = cal.isDateInWeekend(date)
        let ink = inMonth ? (weekend || isToday ? t.action : t.ink) : t.inkDim.opacity(0.65)
        let state = [isToday ? "Сегодня" : nil, hasEntries ? "Есть записи" : nil]
            .compactMap { $0 }.joined(separator: ", ")

        return Button {
            Haptics.selection()
            withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
                onSelect(isSelected ? nil : date)
            }
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: String(number))
                    .lineLimit(1).minimumScaleFactor(0.68)
                    .foregroundStyle(isSelected ? t.onAction : ink)
                    .frame(maxWidth: diameter, minHeight: diameter, maxHeight: diameter)
                    .background(isSelected ? t.action : (isToday ? t.actionSubtle : .clear), in: Circle())
                    .overlay {
                        if isToday { Circle().strokeBorder(t.action, lineWidth: 1.2) }
                    }
                Circle().fill(hasEntries ? Color(light: 0x367666, dark: 0x9ACDBB) : .clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!inMonth)
        .accessibilityHidden(!inMonth)
        .accessibilityLabel(Text(DateFormatting.dayTitle(date, language: language.current)))
        .accessibilityValue(Text(state))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("history.day.\(number)")
    }

    /// Сетка недель, покрывающая месяц целиком (с добором дней соседних месяцев).
    private var weeks: [[Date]] {
        guard
            let monthInterval = calendar.dateInterval(of: .month, for: month),
            let firstWeek = calendar.dateInterval(of: .weekOfMonth, for: monthInterval.start)
        else { return [] }

        var result: [[Date]] = []
        var cursor = firstWeek.start
        while cursor < monthInterval.end {
            var week: [Date] = []
            for offset in 0..<7 {
                if let day = calendar.date(byAdding: .day, value: offset, to: cursor) {
                    week.append(day)
                }
            }
            result.append(week)
            guard let nextWeek = calendar.date(byAdding: .weekOfYear, value: 1, to: cursor)
            else { break }
            cursor = nextWeek
        }
        return result
    }
}

// MARK: - Карточки записей

struct JournalEntryCard: View {
    let entry: JournalEntry

    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t

    private var accent: Color {
        switch entry.sourceType {
        case .task:         return t.sage
        case .reflection:   return t.terracotta
        case .finalProduct: return t.amber
        case .note, .unknown: return t.dustyBlue
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: t.spacing.m) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(accent)
                .frame(width: 3)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: t.spacing.xs) {
                HStack(spacing: t.spacing.s) {
                    Image(systemName: entry.sourceType.symbol)
                        .font(.system(size: 11))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    LabelTag(text: L10n(entry.sourceType.titleKey).text,
                             color: accent)
                    Spacer(minLength: 0)
                    if let date = DateParsing.date(from: entry.createdAt) {
                        Text(DateFormatting.time(date, language: language.current))
                            .font(t.font.labelS)
                            .foregroundStyle(t.inkDim)
                    }
                }

                // у заметок и финального продукта week/day = null
                if let week = entry.week, let day = entry.day {
                    Text(L10n("today.weekDay").format(week, day))
                        .font(t.font.labelS)
                        .foregroundStyle(t.inkDim)
                }

                Text(entry.text)
                    .font(t.font.body)
                    .foregroundStyle(t.ink)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(t.spacing.l)
        .background(t.surface)
        .clipShape(RoundedRectangle(cornerRadius: t.corners.card))
        .overlay(
            RoundedRectangle(cornerRadius: t.corners.card)
                .strokeBorder(t.border, lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
    }
}

struct JournalEntryDetailView: View {
    let entry: JournalEntry

    @EnvironmentObject private var language: LanguageStore
    @Environment(\.theme) private var t

    var body: some View {
        ZStack {
            t.paper.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: t.spacing.l) {
                    if let date = DateParsing.date(from: entry.createdAt) {
                        Text(DateFormatting.dayTitle(date, language: language.current))
                            .font(t.font.displaySerif(20))
                            .foregroundStyle(t.ink)
                    }
                    if let name = entry.moduleName {
                        PillBadge(text: name)
                    }
                    Text(entry.text)
                        .font(t.font.body)
                        .foregroundStyle(t.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(t.spacing.xl)
            }
        }
        .navigationTitle(Text(L10n(entry.sourceType.titleKey)))
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - ViewModel

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published private(set) var entries: [JournalEntry] = []
    @Published private(set) var visibleMonth = Date()
    @Published private(set) var selectedDate: Date?
    @Published private(set) var isLoading = false
    @Published var error: APIError?

    private let api: RidgeAPIProtocol
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }

    init(api: RidgeAPIProtocol = RidgeAPI.shared) {
        self.api = api
    }

    /// Даты, в которые есть записи — для точек в календаре.
    var daysWithEntries: Set<Date> {
        Set(entries.compactMap { DateParsing.date(from: $0.createdAt) }
            .map { calendar.startOfDay(for: $0) })
    }

    /// Записи выбранного дня, либо все (записи приходят отсортированными по created_at DESC).
    var visibleEntries: [JournalEntry] {
        guard let selectedDate else { return entries }
        return entries.filter { entry in
            guard let date = DateParsing.date(from: entry.createdAt) else { return false }
            return calendar.isDate(date, inSameDayAs: selectedDate)
        }
    }

    func load() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            entries = try await api.journal(moduleCode: nil)
        } catch let e as APIError {
            error = e
        } catch {
            self.error = .server(status: 0, message: error.localizedDescription)
        }
    }

    func select(_ date: Date?) {
        selectedDate = date.map { calendar.startOfDay(for: $0) }
    }

    func shiftMonth(by delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: visibleMonth) {
            visibleMonth = next
            selectedDate = nil
        }
    }
}

#Preview {
    NavigationStack { HistoryView {} }
        .environmentObject(LanguageStore.shared)
        .environment(\.theme, .warm)
}
