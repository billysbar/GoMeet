import Foundation
import Testing

struct AlertSettingsTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/London")!
        return c
    }()

    func at(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: hour, minute: minute))!
    }

    @Test func defaultsMatchTheSpec() {
        let s = AlertSettings()
        #expect(s.earlyEnabled && s.earlySound && s.earlyMinutes == 10)
        #expect(s.finalEnabled && s.ringEnabled && s.finalMinutes == 2 && s.ringSeconds == 15)
    }

    @Test func emptyAndInvalidSavedValuesFallBackToDefaults() throws {
        let empty = try JSONDecoder().decode(AlertSettings.self, from: Data("{}".utf8))
        #expect(empty == AlertSettings())
        let odd = try JSONDecoder().decode(
            AlertSettings.self,
            from: Data(#"{"earlyMinutes": 7, "finalMinutes": 10, "ringSeconds": 999, "ringSound": "Nope", "earlySound": false}"#.utf8)
        )
        var expected = AlertSettings()
        expected.earlySound = false
        #expect(odd == expected)
    }

    @Test func minuteOptionsNeverOverlap() {
        #expect(Set(AlertSettings.earlyMinuteOptions).isDisjoint(with: AlertSettings.finalMinuteOptions))
    }

    @Test func planFollowsSettings() {
        let meeting = Meeting(title: "M", start: at(10, 0))
        var s = AlertSettings()
        s.earlyMinutes = 15
        s.finalMinutes = 1
        let alerts = AlertPlan.alerts(for: meeting, now: at(9, 0), settings: s)
        #expect(alerts.map(\.minutesBefore) == [15, 1])
        #expect(alerts.map(\.kind) == [.early, .final])
        #expect(alerts.map(\.fireAt) == [at(9, 45), at(9, 59)])
    }

    @Test func disabledAlertsArePlannedOut() {
        let meeting = Meeting(title: "M", start: at(10, 0))
        var s = AlertSettings()
        s.earlyEnabled = false
        #expect(AlertPlan.alerts(for: meeting, now: at(9, 0), settings: s).map(\.kind) == [.final])
        s.finalEnabled = false
        #expect(AlertPlan.alerts(for: meeting, now: at(9, 0), settings: s).isEmpty)
    }

    @MainActor @Test func storePersistsAndReports() throws {
        let suite = "GoMeetTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.alerts == AlertSettings())
        var reported: [AlertSettings] = []
        store.onChange = { reported.append($0) }

        store.alerts.ringSeconds = 30
        store.alerts.ringSeconds = 30  // no-op: no report
        #expect(reported.map(\.ringSeconds) == [30])
        #expect(SettingsStore(defaults: defaults).alerts.ringSeconds == 30)

        store.resetToDefaults()
        #expect(SettingsStore(defaults: defaults).alerts == AlertSettings())
    }
}
