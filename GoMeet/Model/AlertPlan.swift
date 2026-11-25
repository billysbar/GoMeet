import Foundation

/// The first (e.g. 10-minute) or final (e.g. 2-minute) alert.
enum AlertKind: Equatable, Sendable {
    case early, final
}

/// One scheduled reminder for a meeting.
struct PlannedAlert: Equatable, Sendable {
    /// Stable per meeting and offset ("<uuid>-10"), so rescheduling replaces
    /// rather than duplicates.
    let id: String
    let meetingID: UUID
    let kind: AlertKind
    let fireAt: Date
    /// Minutes before the start.
    let minutesBefore: Int
}

/// Which reminders a meeting should have. Pure logic so it can be tested
/// without the notification centre.
enum AlertPlan {
    /// The enabled alerts, first one first.
    static func offsets(_ settings: AlertSettings) -> [(kind: AlertKind, minutes: Int)] {
        var result: [(kind: AlertKind, minutes: Int)] = []
        if settings.earlyEnabled { result.append((.early, settings.earlyMinutes)) }
        if settings.finalEnabled { result.append((.final, settings.finalMinutes)) }
        return result
    }

    /// Alerts still in the future for `meeting`. One whose time has already
    /// passed is skipped, so a meeting added 5 minutes out gets only the
    /// final alert, and one that has started gets none.
    static func alerts(for meeting: Meeting, now: Date, settings: AlertSettings = AlertSettings()) -> [PlannedAlert] {
        offsets(settings).compactMap { offset in
            let fireAt = meeting.start.addingTimeInterval(TimeInterval(-offset.minutes * 60))
            guard fireAt > now else { return nil }
            return PlannedAlert(
                id: "\(meeting.id.uuidString)-\(offset.minutes)",
                meetingID: meeting.id,
                kind: offset.kind,
                fireAt: fireAt,
                minutesBefore: offset.minutes
            )
        }
    }

    static func alerts(for meetings: [Meeting], now: Date, settings: AlertSettings = AlertSettings()) -> [PlannedAlert] {
        meetings.flatMap { alerts(for: $0, now: now, settings: settings) }
    }

    /// Which of `pending` should start ringing at `now`: those whose time
    /// has come, at most one per meeting (the latest), and none for a
    /// meeting that has already started or no longer exists. Earliest first.
    static func dueRings(pending: [PlannedAlert], meetings: [Meeting], now: Date) -> [PlannedAlert] {
        var latest: [UUID: PlannedAlert] = [:]
        for alert in pending where alert.fireAt <= now {
            guard let meeting = meetings.first(where: { $0.id == alert.meetingID }),
                  meeting.start > now
            else { continue }
            if let existing = latest[alert.meetingID], existing.fireAt >= alert.fireAt { continue }
            latest[alert.meetingID] = alert
        }
        return latest.values.sorted { $0.fireAt < $1.fireAt }
    }
}
