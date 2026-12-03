import Foundation
import Observation
import os

/// A load/save problem to show the user. Never contains meeting titles.
enum StoreNotice: Equatable, Sendable {
    /// Saved file was corrupt and was moved aside; starting empty is fine.
    case quarantined(fileName: String)
    /// Saved file exists but can't be read; saving is off until restart.
    case unreadable(reason: String)
    /// The last save failed; cleared automatically by the next good save.
    case saveFailed(reason: String)

    var message: String {
        switch self {
        case .quarantined(let fileName):
            "Saved meetings were unreadable and were moved to \(fileName)."
        case .unreadable(let reason):
            "Can't read the saved meetings, so changes won't be saved. (\(reason))"
        case .saveFailed(let reason):
            "Couldn't save changes: \(reason)"
        }
    }

    /// `unreadable` stays up: it explains why nothing is being saved.
    var isDismissible: Bool {
        if case .unreadable = self { return false }
        return true
    }
}

@MainActor
@Observable
final class MeetingStore {
    /// Everything kept on disk. Normally only today's meetings; views should
    /// use `todaysMeetings`.
    private(set) var meetings: [Meeting] = []
    /// A load or save problem the user should see.
    private(set) var notice: StoreNotice?

    /// Today's meetings, earliest first.
    var todaysMeetings: [Meeting] {
        let today = now()
        return meetings
            .filter { calendar.isDate($0.start, inSameDayAs: today) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    /// How long after its start a meeting stays on the list (greyed out).
    static let visibleAfterStart: TimeInterval = 15 * 60

    /// What the list shows at `date`: today's meetings, minus those that
    /// started more than `visibleAfterStart` ago. They stay on disk until
    /// the day rolls over.
    func visibleMeetings(at date: Date) -> [Meeting] {
        todaysMeetings.filter { $0.start.addingTimeInterval(Self.visibleAfterStart) > date }
    }

    /// Called with today's meetings after every real change and once at
    /// launch, so the app can reschedule alerts. Kept as a closure so the
    /// model doesn't depend on UserNotifications.
    @ObservationIgnored var onMeetingsChanged: (([Meeting]) -> Void)?

    @ObservationIgnored private let persistence: MeetingPersistence
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var savingEnabled = true
    @ObservationIgnored private let logger = Logger(subsystem: "dev.gomeet.GoMeet", category: "store")

    init(
        persistence: MeetingPersistence = MeetingPersistence(fileURL: MeetingPersistence.defaultFileURL),
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        self.persistence = persistence
        self.now = now
        self.calendar = calendar
        switch persistence.load() {
        case .loaded(let loaded):
            meetings = loaded
        case .missing:
            meetings = []
        case .quarantined(let url):
            meetings = []
            notice = .quarantined(fileName: url.lastPathComponent)
            logger.error("Quarantined corrupt meetings file to \(url.path, privacy: .public)")
        case .unreadable(let reason):
            meetings = []
            savingEnabled = false
            notice = .unreadable(reason: reason)
            logger.error("Meetings file unreadable; saving disabled: \(reason, privacy: .public)")
        }
        purgeOtherDays()
    }

    // MARK: - Editing

    /// Adds a meeting today at the hour and minute of `time` (its date part
    /// is ignored). Returns false if the cleaned title is empty.
    @discardableResult
    func add(title rawTitle: String, time: Date) -> Bool {
        let title = Self.clean(rawTitle)
        guard !title.isEmpty, let start = todayAt(time) else { return false }
        mutate { $0.append(Meeting(title: title, start: start)) }
        return true
    }

    /// Changes a meeting's title and time (hour and minute, today). Returns
    /// false, changing nothing, if the title is empty or the meeting is gone.
    @discardableResult
    func update(_ id: UUID, title rawTitle: String, time: Date) -> Bool {
        let title = Self.clean(rawTitle)
        guard !title.isEmpty,
              let start = todayAt(time),
              meetings.contains(where: { $0.id == id })
        else { return false }
        mutate { meetings in
            guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
            meetings[index].title = title
            meetings[index].start = start
        }
        return true
    }

    /// Removes a meeting for good (there's no history).
    func delete(_ id: UUID) {
        mutate { $0.removeAll { $0.id == id } }
    }

    /// Drops meetings that aren't today. Runs at launch and when the day
    /// rolls over; always reports the current list so alerts get rescheduled.
    func purgeOtherDays() {
        let today = now()
        let changed = mutate { $0.removeAll { !calendar.isDate($0.start, inSameDayAs: today) } }
        if !changed { onMeetingsChanged?(todaysMeetings) }
    }

    /// Hides the current notice if it's dismissible.
    func dismissNotice() {
        if notice?.isDismissible == true { notice = nil }
    }

    // MARK: - Internals

    /// Applies a change and saves immediately; a no-op does nothing at all.
    /// Returns whether anything changed.
    @discardableResult
    private func mutate(_ change: (inout [Meeting]) -> Void) -> Bool {
        var updated = meetings
        change(&updated)
        guard updated != meetings else { return false }
        meetings = updated
        save()
        onMeetingsChanged?(todaysMeetings)
        return true
    }

    private func save() {
        guard savingEnabled else { return }
        do {
            try persistence.save(meetings)
            if case .saveFailed = notice { notice = nil }
        } catch {
            notice = .saveFailed(reason: error.localizedDescription)
            logger.error("Save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Today's date at `time`'s hour and minute.
    ///
    /// GoMeet is today-only, so a morning time that has already gone by
    /// (and would drop straight off the list) is taken as the afternoon,
    /// when that hasn't gone by yet: at 11:00, "2:40" means 14:40.
    private func todayAt(_ time: Date) -> Date? {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        guard let hour = parts.hour, let minute = parts.minute else { return nil }
        let current = now()
        guard let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: current) else { return nil }
        func gone(_ date: Date) -> Bool { date.addingTimeInterval(Self.visibleAfterStart) <= current }
        if hour < 12, gone(start),
           let afternoon = calendar.date(bySettingHour: hour + 12, minute: minute, second: 0, of: current),
           !gone(afternoon) {
            return afternoon
        }
        return start
    }

    /// Trims whitespace and collapses newlines into a single-line title.
    private static func clean(_ title: String) -> String {
        title.components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
