import AppKit
import SwiftUI

@main
struct GoMeetApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: app.store, settings: app.settings, alerts: app.alerts, ringer: app.ringer, loginItem: app.loginItem)
        } label: {
            // A different icon while a ring is open, so it's clear where to close it.
            Image(systemName: app.ringer.rings.isEmpty ? "bell" : "bell.and.waves.left.and.right.fill")
                .accessibilityLabel(app.ringer.rings.isEmpty ? "GoMeet" : "GoMeet: alert open")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Owns the store and alerts, and keeps them current when the day changes.
/// Lives at app level (not in the popover) so it runs before the popover is
/// first opened.
@MainActor
@Observable
final class AppModel {
    let store = MeetingStore()
    let alerts = MeetingAlerts()
    let ringer = AlertRinger()
    let settings = SettingsStore()
    let loginItem = LoginItem()

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var midnight: Task<Void, Never>?

    init() {
        store.onMeetingsChanged = { [alerts, ringer, settings] meetings in
            alerts.sync(meetings, settings: settings.alerts)
            ringer.update(meetings, settings: settings.alerts)
        }
        settings.onChange = { [alerts, ringer, store] new in
            alerts.sync(store.todaysMeetings, settings: new)
            ringer.update(store.todaysMeetings, settings: new)
        }
        alerts.onPermissionAllowed = { [alerts, store, settings] in
            alerts.sync(store.todaysMeetings, settings: settings.alerts)
        }
        store.purgeOtherDays()  // first sync now that the callback is set

        Task { [alerts] in await alerts.requestPermission() }

        // Day rollover, time-zone change, and waking from sleep (timers don't fire while
        // asleep). Purging also resyncs alerts.
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        })
        observers.append(center.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.dayMayHaveChanged() }
        })
        scheduleMidnight()
    }

    private func dayMayHaveChanged() {
        store.purgeOtherDays()
        scheduleMidnight()
    }

    /// Backup for NSCalendarDayChanged: wake just after the next midnight.
    private func scheduleMidnight() {
        midnight?.cancel()
        let calendar = Calendar.autoupdatingCurrent
        guard let next = calendar.nextDate(
            after: Date(), matching: DateComponents(hour: 0, minute: 0, second: 1), matchingPolicy: .nextTime
        ) else { return }
        midnight = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow))) != nil else { return }
            self?.dayMayHaveChanged()
        }
    }
}
