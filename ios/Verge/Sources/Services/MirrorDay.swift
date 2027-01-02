import Foundation
import UIKit
import Combine

/// One situation per local calendar day on this installation. A saved move
/// belongs to its original profile. A completed round retains no journal text.
@MainActor final class MirrorDay: ObservableObject {
    enum Kind: String, Codable { case web, classic }
    struct Ticket: Codable {
        let day: Int
        let id: UUID
        let owner: String
        var kind: Kind = .web
        // Empty means not yet played. nil means spent.
        var snapshot: String? = ""
    }
    enum Issue: Error { case stale }
    static let shared: MirrorDay = {
        var folder = URL.applicationSupportDirectory.appending(path: "Mirror", directoryHint: .isDirectory)
        #if DEBUG && targetEnvironment(simulator)
        if let run = ProcessInfo.processInfo.environment["VERGE_QA_MIRROR_RUN"], let id = UUID(uuidString: run) {
            folder = URL.temporaryDirectory.appending(path: id.uuidString, directoryHint: .isDirectory)
        }
        #endif
        let day = MirrorDay(folder: folder)
        for event in [UIApplication.didBecomeActiveNotification, UIApplication.significantTimeChangeNotification,
                      UIApplication.protectedDataDidBecomeAvailableNotification, .NSCalendarDayChanged,
                      .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.publisher(for: event).receive(on: RunLoop.main)
                .sink { [weak day] _ in day?.refresh() }.store(in: &day.observers)
        }
        return day
    }()

    private var observers = Set<AnyCancellable>()
    private let file: URL
    private let clock: () -> Date
    private let calendar: Calendar
    @Published private(set) var today: Int = 0
    @Published private(set) var current: Ticket?
    @Published private(set) var inaccessible = false
    private var stamp: Int {
        let d = calendar.dateComponents([.year, .month, .day], from: clock())
        return (d.year ?? 0) * 10000 + (d.month ?? 0) * 100 + (d.day ?? 0)
    }

    init(folder: URL, calendar: Calendar = .autoupdatingCurrent, clock: @escaping () -> Date = Date.init) {
        file = folder.appending(path: "today.json")
        self.calendar = calendar
        self.clock = clock
        refresh()
    }

    func refresh() {
        let stamp = self.stamp
        guard today != stamp || inaccessible else { return }
        today = stamp
        current = nil
        do {
            let saved = try JSONDecoder().decode(Ticket.self, from: Data(contentsOf: file))
            if saved.day == today { current = saved }
            else { try FileManager.default.removeItem(at: file) }
            inaccessible = false
        } catch CocoaError.fileReadNoSuchFile {
            inaccessible = false
        } catch { inaccessible = true }
    }

    static func owner(guest: Bool) -> String {
        guest ? "guest" : (LifeMapFile.current?.url.lastPathComponent ?? "guest")
    }

    func ticket(for owner: String) -> Ticket? {
        guard !inaccessible else { return nil }
        guard let current else { return Ticket(day: today, id: UUID(), owner: owner) }
        guard current.owner == owner, current.snapshot != nil else { return nil }
        return current
    }

    func caption(guest: Bool) -> String {
        if inaccessible { return "Не удалось открыть сегодняшнюю партию" }
        guard ticket(for: Self.owner(guest: guest)) != nil else { return "На сегодня всё. Новая ситуация завтра" }
        if current != nil { return "Продолжить сегодняшнюю партию" }
        return guest ? "Одна ситуация в день · без входа" : "Одна ситуация в день"
    }

    func save(_ ticket: Ticket, kind: Kind, snapshot: String?) throws {
        refresh()
        guard !inaccessible, ticket.day == today, snapshot?.isEmpty != true else { throw Issue.stale }
        if let current {
            guard current.id == ticket.id, current.owner == ticket.owner,
                  current.kind == kind, current.snapshot != nil else { throw Issue.stale }
        } else if ticket.snapshot != "" || snapshot == nil { throw Issue.stale }
        var next = ticket
        next.kind = kind
        next.snapshot = snapshot
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
        current = next
    }
}
