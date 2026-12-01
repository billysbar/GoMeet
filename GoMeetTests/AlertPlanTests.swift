import Foundation
import Testing

struct AlertPlanTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func at(_ hour: Int, _ minute: Int, second: Int = 0, day: Int = 25) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute, second: second))!
    }

    @Test func bothAlertsWhenFarAhead() {
        let meeting = Meeting(title: "Standup", start: at(14, 30))
        let alerts = AlertPlan.alerts(for: meeting, now: at(9, 0))
        #expect(alerts.map(\.fireAt) == [at(14, 20), at(14, 28)])
        #expect(alerts.map(\.minutesBefore) == [10, 2])
        #expect(alerts.map(\.id) == ["\(meeting.id.uuidString)-10", "\(meeting.id.uuidString)-2"])
        #expect(alerts.allSatisfy { $0.meetingID == meeting.id })
    }

    @Test func skipsTenMinuteAlertInsideTenMinutes() {
        let meeting = Meeting(title: "Soon", start: at(14, 30))
        let alerts = AlertPlan.alerts(for: meeting, now: at(14, 25))
        #expect(alerts.map(\.minutesBefore) == [2])
    }

    @Test func alertExactlyNowIsSkipped() {
        let meeting = Meeting(title: "Edge", start: at(14, 30))
        #expect(AlertPlan.alerts(for: meeting, now: at(14, 20)).map(\.minutesBefore) == [2])
    }

    @Test func noAlertsInsideTwoMinutesOrAfterStart() {
        let meeting = Meeting(title: "Now", start: at(14, 30))
        #expect(AlertPlan.alerts(for: meeting, now: at(14, 29)).isEmpty)
        #expect(AlertPlan.alerts(for: meeting, now: at(15, 0)).isEmpty)
    }

    @Test func justAfterMidnightGetsNoAlertFromYesterday() {
        let meeting = Meeting(title: "Early", start: at(0, 5))
        let alerts = AlertPlan.alerts(for: meeting, now: at(0, 0))
        #expect(alerts.map(\.minutesBefore) == [2])
        #expect(alerts.map(\.fireAt) == [at(0, 3)])
    }

    @Test func dueRingsOnlyIncludesAlertsWhoseTimeHasCome() {
        let meeting = Meeting(title: "Standup", start: at(9, 50))
        let pending = AlertPlan.alerts(for: meeting, now: at(9, 0))
        #expect(AlertPlan.dueRings(pending: pending, meetings: [meeting], now: at(9, 39)).isEmpty)
        #expect(AlertPlan.dueRings(pending: pending, meetings: [meeting], now: at(9, 40)).map(\.minutesBefore) == [10])
    }

    @Test func dueRingsLateWakeKeepsOnlyTheLatestPerMeeting() {
        let meeting = Meeting(title: "Standup", start: at(9, 50))
        let pending = AlertPlan.alerts(for: meeting, now: at(9, 0))
        let due = AlertPlan.dueRings(pending: pending, meetings: [meeting], now: at(9, 49))
        #expect(due.map(\.minutesBefore) == [2])
    }

    @Test func dueRingsSkipsStartedAndDeletedMeetings() {
        let started = Meeting(title: "Started", start: at(9, 50))
        let gone = Meeting(title: "Gone", start: at(10, 30))
        let pending = AlertPlan.alerts(for: [started, gone], now: at(9, 0))
        #expect(AlertPlan.dueRings(pending: pending, meetings: [started], now: at(9, 50)).isEmpty)
        #expect(AlertPlan.dueRings(pending: pending, meetings: [started], now: at(10, 25)).isEmpty)
    }

    @Test func dueRingsSeveralMeetingsEarliestFirst() {
        let a = Meeting(title: "A", start: at(10, 0))
        let b = Meeting(title: "B", start: at(10, 5))
        let pending = AlertPlan.alerts(for: [b, a], now: at(9, 0))
        let due = AlertPlan.dueRings(pending: pending, meetings: [a, b], now: at(9, 56))
        // A's 10-min alert (9:50) came before B's (9:55).
        #expect(due.map(\.meetingID) == [a.id, b.id])
        #expect(due.map(\.minutesBefore) == [10, 10])
    }

    @Test func earlyPanelClosesAfterItsDurationFromTheAlertTime() {
        let meeting = Meeting(title: "Standup", start: at(9, 50))
        let early = AlertPlan.alerts(for: meeting, now: at(9, 0))[0]
        let closes = AlertPlan.earlyPanelClosesAt(early, start: meeting.start, settings: AlertSettings())
        #expect(closes == at(9, 40, second: 15))
    }

    @Test func earlyPanelNeverOutlastsTheStart() {
        let meeting = Meeting(title: "Standup", start: at(9, 50))
        let early = AlertPlan.alerts(for: meeting, now: at(9, 0))[0]
        var settings = AlertSettings()
        settings.earlyPanelSeconds = 60
        #expect(AlertPlan.earlyPanelClosesAt(early, start: at(9, 40, second: 30), settings: settings) == at(9, 40, second: 30))
    }

    @Test func panelQueueKeepsADueAlertNotYetShown() {
        let meeting = Meeting(title: "Standup", start: at(9, 50))
        let queued = AlertPlan.panelQueue(previous: [], meetings: [meeting], settings: AlertSettings(), now: at(9, 0))
        let later = AlertPlan.panelQueue(previous: queued, meetings: [meeting], settings: AlertSettings(), now: at(9, 49))
        #expect(later == queued)
    }

    @Test func panelQueueDropsDueAlertsOfMovedOrDeletedMeetings() {
        var meeting = Meeting(title: "Standup", start: at(9, 50))
        let queued = AlertPlan.panelQueue(previous: [], meetings: [meeting], settings: AlertSettings(), now: at(9, 0))
        #expect(AlertPlan.panelQueue(previous: queued, meetings: [], settings: AlertSettings(), now: at(9, 49)).isEmpty)
        meeting.start = at(9, 51)
        let moved = AlertPlan.panelQueue(previous: queued, meetings: [meeting], settings: AlertSettings(), now: at(9, 50))
        #expect(moved.isEmpty)
    }

    @Test func panelQueueDoesNotInventPastAlerts() {
        let meeting = Meeting(title: "Soon", start: at(9, 50))
        let queued = AlertPlan.panelQueue(previous: [], meetings: [meeting], settings: AlertSettings(), now: at(9, 49))
        #expect(queued.isEmpty)
    }

    @Test func panelQueueHasNoFinalAlertWhenRingingIsOff() {
        let meeting = Meeting(title: "Standup", start: at(9, 50))
        var settings = AlertSettings()
        settings.ringEnabled = false
        let queued = AlertPlan.panelQueue(previous: [], meetings: [meeting], settings: settings, now: at(9, 0))
        #expect(queued.map(\.kind) == [.early])
    }

    @Test func multipleMeetings() {
        let a = Meeting(title: "A", start: at(10, 0))
        let b = Meeting(title: "B", start: at(11, 0))
        #expect(AlertPlan.alerts(for: [a, b], now: at(9, 55)).map(\.id) == [
            "\(a.id.uuidString)-2", "\(b.id.uuidString)-10", "\(b.id.uuidString)-2",
        ])
    }
}
