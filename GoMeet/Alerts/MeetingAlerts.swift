import AppKit
import Observation
import os
import UserNotifications

/// Schedules the first and final reminders as local notifications. The
/// system delivers them, so they fire even if GoMeet isn't running.
@MainActor
@Observable
final class MeetingAlerts {
    enum Permission: Equatable {
        case unknown, allowed, denied
    }

    private(set) var permission: Permission = .unknown
    /// Called when notifications become allowed after not being, so
    /// reminders that couldn't be scheduled before can be.
    @ObservationIgnored var onPermissionAllowed: (() -> Void)?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private let presenter = ForegroundPresenter()
    @ObservationIgnored private var lastSync: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "dev.gomeet.GoMeet", category: "alerts")

    init() {
        center.delegate = presenter
    }

    /// Asks once (the system remembers the answer) and records the result.
    func requestPermission() async {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
        }
        await refreshPermission()
    }

    /// Re-reads the setting, which the user can change in System Settings.
    func refreshPermission() async {
        let settings = await center.notificationSettings()
        let was = permission
        switch settings.authorizationStatus {
        case .authorized, .provisional: permission = .allowed
        case .denied: permission = .denied
        default: permission = .unknown
        }
        if permission == .allowed, was != .allowed { onPermissionAllowed?() }
    }

    /// Replaces every pending reminder with the ones `meetings` need now.
    /// Idempotent. Calls are chained so an older sync can't finish after a
    /// newer one and bring back a deleted or moved meeting's alerts.
    func sync(_ meetings: [Meeting], settings: AlertSettings, now: Date = Date()) {
        let requests = AlertPlan.alerts(for: meetings, now: now, settings: settings).compactMap { alert in
            meetings.first { $0.id == alert.meetingID }.map { Self.request(for: alert, meeting: $0, settings: settings) }
        }
        let keep = Set(requests.map(\.identifier))
        let previous = lastSync
        lastSync = Task { [center, logger] in
            await previous?.value
            center.removeAllPendingNotificationRequests()
            // Already-delivered reminders for deleted or moved meetings
            // would otherwise stay in Notification Center with stale text.
            let stale = await center.deliveredNotifications()
                .map(\.request.identifier)
                .filter { !keep.contains($0) }
            if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }
            for request in requests {
                do {
                    try await center.add(request)
                } catch {
                    logger.error("Couldn't schedule an alert: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? "dev.gomeet.GoMeet"
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func request(for alert: PlannedAlert, meeting: Meeting, settings: AlertSettings) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = meeting.title
        let at = meeting.start.formatted(date: .omitted, time: .shortened)
        let unit = alert.minutesBefore == 1 ? "minute" : "minutes"
        content.body = "Starts in \(alert.minutesBefore) \(unit) · \(at)"
        // One sound. The first alert uses the one chosen for ringing. The
        // final alert always has one, as the fallback when GoMeet isn't
        // running to ring.
        switch alert.kind {
        case .early:
            let name = UNNotificationSoundName("\(settings.ringSound).aiff")
            content.sound = settings.earlySound ? UNNotificationSound(named: name) : nil
        case .final: content.sound = .default
        }

        // Pin the zone the components were read in, so the trigger is the
        // same instant even if the system zone changes before it fires.
        let calendar = Calendar.current
        var parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: alert.fireAt
        )
        parts.timeZone = calendar.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        return UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger)
    }
}

/// Shows reminders as banners even while GoMeet is frontmost (e.g. the
/// popover is open); by default macOS would hide them.
private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
