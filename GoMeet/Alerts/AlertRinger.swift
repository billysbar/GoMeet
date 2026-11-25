import AppKit
import Observation
import os
import SwiftUI

/// A meeting whose alert is currently ringing.
struct Ring: Identifiable, Equatable {
    /// The meeting's id: one ring per meeting.
    let id: UUID
    var title: String
    let start: Date
    var minutesBefore: Int
    /// Stops by itself at this time (or at the start, if sooner).
    var endsAt: Date
    /// From Settings → Test, not a real meeting.
    var isTest = false
}

/// Rings at the final alert while GoMeet is running (when
/// `AlertSettings.ringEnabled`): it loops the chosen sound and shows a
/// floating panel for `ringSeconds`, until silenced, or until the meeting
/// starts. The first alert is a notification only. The scheduled
/// notifications (`MeetingAlerts`) are the backup when GoMeet isn't running.
@MainActor
@Observable
final class AlertRinger {
    private(set) var rings: [Ring] = []

    @ObservationIgnored private var meetings: [Meeting] = []
    @ObservationIgnored private var settings = AlertSettings()
    @ObservationIgnored private var pending: [PlannedAlert] = []
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var soundLoop: Task<Void, Never>?
    @ObservationIgnored private lazy var panel = RingPanel(ringer: self)

    /// Call with today's meetings after every change (and on wake).
    /// Call with today's meetings after every change to them or to the
    /// settings (and on wake).
    func update(_ meetings: [Meeting], settings: AlertSettings, now: Date = Date()) {
        self.meetings = meetings
        self.settings = settings
        // A ring survives a change only if its meeting still exists at the
        // same time; a rename just updates the title.
        rings = rings.compactMap { ring in
            if ring.isTest { return settings.ringEnabled ? ring : nil }
            guard settings.ringEnabled,
                  let meeting = meetings.first(where: { $0.id == ring.id && $0.start == ring.start }) else { return nil }
            var updated = ring
            updated.title = meeting.title
            return updated
        }
        pending = settings.ringEnabled
            ? AlertPlan.alerts(for: meetings, now: now, settings: settings)
                .filter { $0.kind == .final }
                .sorted { $0.fireAt < $1.fireAt }
            : []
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
            endsAt: now.addingTimeInterval(TimeInterval(settings.ringSeconds)),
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
            guard (try? await Task.sleep(for: .seconds(delay))) != nil else { return }
            self?.fire(now: Date())
        }
    }

    private func fire(now: Date) {
        let due = AlertPlan.dueRings(pending: pending, meetings: meetings, now: now)
        pending.removeAll { $0.fireAt <= now }
        for alert in due {
            guard let meeting = meetings.first(where: { $0.id == alert.meetingID }) else { continue }
            let ring = Ring(
                id: meeting.id, title: meeting.title, start: meeting.start,
                minutesBefore: alert.minutesBefore,
                endsAt: min(now.addingTimeInterval(TimeInterval(settings.ringSeconds)), meeting.start)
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

    private func ringsChanged() {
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
        guard soundLoop == nil else { return }
        soundLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                // Stop by itself after the ring duration (or at the start).
                let now = Date()
                if self.rings.contains(where: { $0.endsAt <= now }) {
                    self.rings.removeAll { $0.endsAt <= now }
                    self.ringsChanged()
                }
                if self.rings.isEmpty { return }
                NSSound(named: self.settings.ringSound)?.play()
                try? await Task.sleep(for: Theme.ringInterval)
            }
        }
    }
}

/// The floating "Standup in 10 min · Silence" panel. Shows on every Space,
/// above other windows, without taking focus from what you're doing.
@MainActor
private final class RingPanel {
    private let panel: NSPanel
    private let hosting: NSHostingView<RingView>
    private let logger = Logger(subsystem: "dev.gomeet.GoMeet", category: "ring")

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
        logger.notice("Ring panel shown: visible=\(self.panel.isVisible, privacy: .public) frame=\(NSStringFromRect(self.panel.frame), privacy: .public)")
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        logger.notice("Ring panel hidden")
    }
}
