import AppKit
import Observation
import os
import SwiftUI

private let ringLogger = Logger(subsystem: "dev.gomeet.GoMeet", category: "ring")

/// A meeting whose alert panel is open.
struct Ring: Identifiable, Equatable {
    /// The meeting's id: one ring per meeting.
    let id: UUID
    var title: String
    let start: Date
    var minutesBefore: Int
    /// The sound stops by itself at this time (or at the start, if sooner).
    var soundEndsAt: Date
    /// False once the sound has stopped (and for the first alert, which
    /// never loops one).
    var isSounding = true
    /// The first alert's panel closes by itself then. Nil for the final
    /// alert, which stays until closed.
    var closesAt: Date?
    /// From Settings → Test, not a real meeting.
    var isTest = false
}

/// Shows a floating panel for each alert while GoMeet is running.
/// - First alert: silent here (the notification plays its one sound), and
///   the panel closes after `earlyPanelSeconds`.
/// - Final alert (when `AlertSettings.ringEnabled`): loops the chosen sound
///   for `ringSeconds`, or until the meeting starts. The panel stays until
///   it's closed, so a missed sound isn't a missed meeting.
///
/// The scheduled notifications (`MeetingAlerts`) arrive alongside, and are
/// all there is when GoMeet isn't running.
@MainActor
@Observable
final class AlertRinger {
    /// Gap between repeats of the ring sound (short, so it sounds
    /// continuous). The sound, and how long it rings, are in Settings.
    private static let ringInterval: Duration = .seconds(1)

    private(set) var rings: [Ring] = []

    @ObservationIgnored private var meetings: [Meeting] = []
    @ObservationIgnored private var settings = AlertSettings()
    @ObservationIgnored private var pending: [PlannedAlert] = []
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var soundLoop: Task<Void, Never>?
    @ObservationIgnored private var closeTimer: Task<Void, Never>?
    /// Held while there's something to time. Without it App Nap can delay
    /// the timers (a panel 25 s late was seen).
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private lazy var panel = RingPanel(ringer: self)

    /// Call with today's meetings after every change to them or to the
    /// settings (and on wake).
    func update(_ meetings: [Meeting], settings: AlertSettings, now: Date = Date()) {
        self.meetings = meetings
        self.settings = settings
        // A ring survives a change only if its meeting still exists at the
        // same time; a rename just updates the title.
        rings = rings.compactMap { ring in
            if ring.isTest { return settings.ringEnabled ? ring : nil }
            guard ring.closesAt == nil ? settings.ringEnabled : settings.earlyEnabled,
                  let meeting = meetings.first(where: { $0.id == ring.id && $0.start == ring.start }) else { return nil }
            var updated = ring
            updated.title = meeting.title
            return updated
        }
        pending = AlertPlan.panelQueue(previous: pending, meetings: meetings, settings: settings, now: now)
        scheduleNext()
        ringsChanged()
    }

    func silence(_ id: UUID) {
        rings.removeAll { $0.id == id }
        ringsChanged()
    }

    func silenceAll() {
        rings.removeAll()
        ringsChanged()
    }

    /// Rings now with the current settings, so they can be tried out.
    func test(now: Date = Date()) {
        rings.removeAll(where: \.isTest)
        rings.append(Ring(
            id: UUID(), title: "Test alert", start: now.addingTimeInterval(TimeInterval(settings.finalMinutes * 60)),
            minutesBefore: settings.finalMinutes,
            soundEndsAt: now.addingTimeInterval(TimeInterval(settings.ringSeconds)),
            isTest: true
        ))
        ringsChanged()
    }

    /// Plays the ring sound once (for choosing one in Settings).
    func preview(sound name: String) {
        NSSound(named: name)?.play()
    }

    // MARK: - Internals

    private func scheduleNext() {
        timer?.cancel()
        guard let next = pending.first else { return }
        timer = Task { [weak self] in
            // ContinuousClock keeps counting through sleep, so after a wake
            // this fires straight away and `dueRings` sorts out what's stale.
            // A small margin, so it never wakes a moment before the alert
            // time (which would find nothing due and have to go round again).
            let delay = max(0, next.fireAt.timeIntervalSinceNow) + 0.05
            // No tolerance: the system may otherwise stretch a long sleep.
            guard (try? await Task.sleep(for: .seconds(delay), tolerance: .zero)) != nil else { return }
            let late = Date().timeIntervalSince(next.fireAt)
            ringLogger.notice("Alert timer fired \(late, format: .fixed(precision: 1), privacy: .public)s after the alert time")
            self?.fire(now: Date())
        }
    }

    /// Opts out of App Nap and timer coalescing while an alert is waiting,
    /// sounding or due to close. The Mac can still sleep.
    private func keepAwake() {
        let needed = !pending.isEmpty || rings.contains { $0.isSounding || $0.closesAt != nil }
        if needed, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Meeting alert pending"
            )
        } else if !needed, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    private func fire(now: Date) {
        let due = AlertPlan.dueRings(pending: pending, meetings: meetings, now: now)
        pending.removeAll { $0.fireAt <= now }
        for alert in due {
            guard let meeting = meetings.first(where: { $0.id == alert.meetingID }) else { continue }
            let closesAt = alert.kind == .early
                ? AlertPlan.earlyPanelClosesAt(alert, start: meeting.start, settings: settings)
                : nil
            if let closesAt, closesAt <= now { continue }
            let ring = Ring(
                id: meeting.id, title: meeting.title, start: meeting.start,
                minutesBefore: alert.minutesBefore,
                soundEndsAt: min(now.addingTimeInterval(TimeInterval(settings.ringSeconds)), meeting.start),
                isSounding: alert.kind == .final,
                closesAt: closesAt
            )
            if let index = rings.firstIndex(where: { $0.id == ring.id }) {
                rings[index] = ring
            } else {
                rings.append(ring)
            }
        }
        scheduleNext()
        ringsChanged()
    }

    /// Closes the first alert's panels when their time is up.
    private func scheduleClose() {
        closeTimer?.cancel()
        guard let next = rings.compactMap(\.closesAt).min() else { return }
        closeTimer = Task { [weak self] in
            let delay = max(0, next.timeIntervalSinceNow) + 0.05
            guard (try? await Task.sleep(for: .seconds(delay))) != nil, let self else { return }
            let now = Date()
            self.rings.removeAll { ring in ring.closesAt.map { $0 <= now } ?? false }
            self.ringsChanged()
        }
    }

    private func ringsChanged() {
        keepAwake()
        scheduleClose()
        if rings.isEmpty {
            soundLoop?.cancel()
            soundLoop = nil
            panel.hide()
        } else {
            panel.show()
            startSound()
        }
    }

    private func startSound() {
        guard soundLoop == nil, rings.contains(where: \.isSounding) else { return }
        soundLoop = Task { [weak self] in
            // A cancelled loop leaves `soundLoop` alone: it may already
            // hold a newer one.
            while !Task.isCancelled {
                guard let self else { return }
                self.endExpiredSounds(now: Date())
                guard self.rings.contains(where: \.isSounding) else {
                    // So that a later alert can start the sound again.
                    self.soundLoop = nil
                    self.keepAwake()
                    return
                }
                NSSound(named: self.settings.ringSound)?.play()
                try? await Task.sleep(for: Self.ringInterval)
            }
        }
    }

    /// Marks rings whose sound time is up. The panel is left where it is.
    private func endExpiredSounds(now: Date) {
        for index in rings.indices where rings[index].isSounding && rings[index].soundEndsAt <= now {
            rings[index].isSounding = false
        }
    }
}

/// The floating "Standup in 10 min · Silence" panel. Shows on every Space,
/// above other windows, without taking focus from what you're doing.
@MainActor
private final class RingPanel {
    private let panel: NSPanel
    private let hosting: NSHostingView<RingView>

    init(ringer: AlertRinger) {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 80),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        // Clicks go straight to Silence without first activating the app.
        panel.becomesKeyOnlyIfNeeded = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        hosting = NSHostingView(rootView: RingView(ringer: ringer))
        hosting.sizingOptions = [.preferredContentSize]
        panel.contentView = hosting
    }

    func show() {
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        // Never let a not-yet-laid-out view shrink the panel to nothing.
        panel.setContentSize(NSSize(width: max(fitting.width, 300), height: max(fitting.height, 64)))
        // Always re-place it on the screen with the menu bar, top right
        // (where notifications appear), so it can't be left off screen.
        if let screen = NSScreen.screens.first ?? NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameTopLeftPoint(NSPoint(x: visible.maxX - panel.frame.width - 16, y: visible.maxY - 16))
        }
        panel.orderFrontRegardless()
        ringLogger.notice("Ring panel shown: visible=\(self.panel.isVisible, privacy: .public) frame=\(NSStringFromRect(self.panel.frame), privacy: .public)")
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        ringLogger.notice("Ring panel hidden")
    }
}
