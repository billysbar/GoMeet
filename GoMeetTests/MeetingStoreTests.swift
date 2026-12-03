import Foundation
import Testing

/// Settable clock for store tests.
@MainActor
final class Clock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

@MainActor
final class MeetingStoreTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()
    let persistence: MeetingPersistence
    private let directory: URL

    deinit { try? FileManager.default.removeItem(at: directory) }

    init() {
        directory = FileManager.default.temporaryDirectory
            .appending(path: "GoMeetTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        persistence = MeetingPersistence(fileURL: directory.appending(path: "meetings.json"))
    }

    func at(_ hour: Int, _ minute: Int, day: Int = 25) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func makeStore(_ clock: Clock) -> MeetingStore {
        MeetingStore(persistence: persistence, now: { clock.now }, calendar: calendar)
    }

    @Test func addUsesTodayAndTimeOfDay() {
        let store = makeStore(Clock(at(9, 0)))
        // Date part of `time` is ignored; only hour and minute count.
        #expect(store.add(title: "  Standup\n", time: at(14, 30, day: 3)))
        #expect(store.todaysMeetings.map(\.title) == ["Standup"])
        #expect(store.todaysMeetings.map(\.start) == [at(14, 30)])
    }

    @Test func startedMeetingsDropOffAfterFifteenMinutes() {
        let store = makeStore(Clock(at(9, 0)))
        store.add(title: "Early", time: at(9, 30))
        store.add(title: "Later", time: at(11, 0))
        #expect(store.visibleMeetings(at: at(9, 44)).map(\.title) == ["Early", "Later"])  // started, still shown
        #expect(store.visibleMeetings(at: at(9, 45)).map(\.title) == ["Later"])
        #expect(store.todaysMeetings.count == 2)  // hidden, not deleted
    }

    @Test func pastMorningTimeIsTakenAsAfternoon() {
        let store = makeStore(Clock(at(11, 0)))
        store.add(title: "PM", time: at(2, 40))
        #expect(store.todaysMeetings.map(\.start) == [at(14, 40)])
    }

    @Test func morningTimeStillAheadStaysMorning() {
        let store = makeStore(Clock(at(9, 30)))
        store.add(title: "AM", time: at(9, 50))
        store.add(title: "Just started", time: at(9, 20))  // within 15 min: still shown, so kept
        #expect(store.todaysMeetings.map(\.start) == [at(9, 20), at(9, 50)])
    }

    @Test func afternoonAndUnfixableTimesAreLeftAlone() {
        let store = makeStore(Clock(at(23, 0)))
        store.add(title: "Evening", time: at(14, 40))   // 24-hour time: as typed
        store.add(title: "Too late", time: at(9, 0))    // 21:00 has gone too
        #expect(store.todaysMeetings.map(\.start) == [at(9, 0), at(14, 40)])
    }

    @Test func editUsesTheSameAfternoonRule() throws {
        let store = makeStore(Clock(at(11, 0)))
        store.add(title: "M", time: at(12, 0))
        let id = try #require(store.meetings.first?.id)
        store.update(id, title: "M", time: at(3, 15))
        #expect(store.meetings.map(\.start) == [at(15, 15)])
    }

    @Test func rejectsEmptyTitle() {
        let store = makeStore(Clock(at(9, 0)))
        #expect(!store.add(title: "  \n ", time: at(10, 0)))
        #expect(store.meetings.isEmpty)
    }

    @Test func sortedByTime() {
        let store = makeStore(Clock(at(9, 0)))
        store.add(title: "Late", time: at(16, 0))
        store.add(title: "Early", time: at(10, 0))
        store.add(title: "Mid", time: at(13, 0))
        #expect(store.todaysMeetings.map(\.title) == ["Early", "Mid", "Late"])
    }

    @Test func updateChangesTitleAndTime() throws {
        let store = makeStore(Clock(at(9, 0)))
        store.add(title: "Old", time: at(10, 0))
        let id = try #require(store.meetings.first?.id)
        #expect(store.update(id, title: "New", time: at(11, 15)))
        #expect(store.meetings.map(\.title) == ["New"])
        #expect(store.meetings.map(\.start) == [at(11, 15)])
        #expect(!store.update(id, title: " ", time: at(12, 0)))
        #expect(store.meetings.map(\.title) == ["New"])
        #expect(!store.update(UUID(), title: "Ghost", time: at(12, 0)))
    }

    @Test func deleteRemovesFromDisk() throws {
        let store = makeStore(Clock(at(9, 0)))
        store.add(title: "Gone", time: at(10, 0))
        let id = try #require(store.meetings.first?.id)
        store.delete(id)
        #expect(store.meetings.isEmpty)
        #expect(persistence.load() == .loaded([]))
    }

    @Test func changesPersistAndReload() {
        let clock = Clock(at(9, 0))
        let store = makeStore(clock)
        store.add(title: "Keep", time: at(10, 0))
        #expect(makeStore(clock).todaysMeetings.map(\.title) == ["Keep"])
    }

    @Test func launchOnLaterDayDropsOldMeetings() {
        let clock = Clock(at(9, 0))
        makeStore(clock).add(title: "Yesterday's", time: at(10, 0))
        clock.now = at(8, 0, day: 26)
        let store = makeStore(clock)
        #expect(store.meetings.isEmpty)
        #expect(persistence.load() == .loaded([]))
    }

    @Test func rolloverPurgesAndReports() {
        let clock = Clock(at(23, 0))
        let store = makeStore(clock)
        store.add(title: "Late", time: at(23, 30))
        var reported: [[Meeting]] = []
        store.onMeetingsChanged = { reported.append($0) }

        clock.now = at(0, 1, day: 26)
        #expect(store.todaysMeetings.isEmpty)  // hidden even before purge
        store.purgeOtherDays()
        #expect(store.meetings.isEmpty)
        #expect(reported == [[]])
    }

    @Test func purgeWithNothingToDropStillReportsOnce() {
        let store = makeStore(Clock(at(9, 0)))
        store.add(title: "A", time: at(10, 0))
        var reported: [[Meeting]] = []
        store.onMeetingsChanged = { reported.append($0) }
        store.purgeOtherDays()
        #expect(reported.map { $0.map(\.title) } == [["A"]])
    }

    @Test func everyChangeReportsTodaysMeetings() throws {
        let store = makeStore(Clock(at(9, 0)))
        var reported: [[String]] = []
        store.onMeetingsChanged = { reported.append($0.map(\.title)) }
        store.add(title: "B", time: at(11, 0))
        store.add(title: "A", time: at(10, 0))
        let id = try #require(store.todaysMeetings.first?.id)
        store.delete(id)
        store.delete(id)  // no-op: no report
        #expect(reported == [["B"], ["A", "B"], ["B"]])
    }
}
