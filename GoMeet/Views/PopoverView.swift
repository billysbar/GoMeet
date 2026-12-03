import AppKit
import SwiftUI

/// Root of the menu bar popover: today's date, the add row, today's
/// meetings (or Settings), any notices, and a bottom bar (settings, quit).
struct PopoverView: View {
    let store: MeetingStore
    let settings: SettingsStore
    let alerts: MeetingAlerts
    let ringer: AlertRinger
    let loginItem: LoginItem

    @State private var newTitle = ""
    @State private var newTime = PopoverView.nextHalfHour(after: Date())
    @State private var editingID: UUID?
    @State private var showingSettings = false
    @FocusState private var addFieldFocused: Bool
    /// The popover's own window, so other windows becoming key (a ring
    /// panel, a sheet) don't reset the popover.
    @State private var popoverWindow: NSWindow?

    static let width: CGFloat = 300
    static let maxListHeight: CGFloat = 340
    static let rowHeight: CGFloat = 30

    private var canAdd: Bool {
        !newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            if !ringer.rings.isEmpty {
                SilenceBar(ringer: ringer)
            }
            if showingSettings {
                SettingsView(settings: settings, ringer: ringer, loginItem: loginItem) {
                    showingSettings = false
                }
            } else {
                // On a timeline: the window stays alive between openings, and
                // a bare Date() wouldn't redraw when the day changes.
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                addRow
                Divider().padding(.horizontal, 16)
                meetingList
            }

            if let notice = store.notice {
                NoticeBanner(
                    message: notice.message,
                    onDismiss: notice.isDismissible ? { store.dismissNotice() } : nil
                )
            }
            if alerts.permission == .denied {
                NoticeBanner(
                    message: "Notifications are off for GoMeet, so you won't get alerts.",
                    actionTitle: "Open Settings",
                    action: { alerts.openSystemSettings() },
                    onDismiss: nil
                )
            }
            if let message = loginItem.errorMessage {
                NoticeBanner(message: message, onDismiss: { loginItem.clearError() })
            }

            Divider()
            bottomBar
        }
        .frame(width: Self.width)
        .background(Color(nsColor: .windowBackgroundColor).opacity(Theme.popoverBackingOpacity))
        .font(.system(size: 13))
        .foregroundStyle(Color.primary.opacity(0.8))
        .focusEffectDisabled()
        // MenuBarExtra keeps its window around, so onAppear fires only once.
        // Refresh each time the popover is shown.
        .background(WindowReader(window: $popoverWindow))
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            guard isPopover(note) else { return }
            loginItem.refresh()
            Task { await alerts.refreshPermission() }
            if newTitle.isEmpty { newTime = Self.nextHalfHour(after: Date()) }
            if editingID == nil, !showingSettings {
                DispatchQueue.main.async { addFieldFocused = true }
            }
        }
        // Closing the popover abandons an open edit.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            guard isPopover(note) else { return }
            editingID = nil
            showingSettings = false
        }
        .onChange(of: store.todaysMeetings.map(\.id)) { _, ids in
            if let id = editingID, !ids.contains(id) { editingID = nil }
        }
    }

    /// True for the popover's window (or any window until it's known).
    private func isPopover(_ note: Notification) -> Bool {
        popoverWindow == nil || (note.object as? NSWindow) === popoverWindow
    }

    private var addRow: some View {
        HStack(spacing: 8) {
            TimeEntryField(time: $newTime, onTabOut: { refocus($addFieldFocused) })
            TextField(
                "Meeting title",
                text: $newTitle,
                prompt: Text("Meeting title…").foregroundStyle(Color.primary.opacity(Theme.addPlaceholderOpacity))
            )
            .textFieldStyle(.plain)
            .focused($addFieldFocused)
            .onSubmit(submit)

            Button(action: submit) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.addButtonColor.opacity(canAdd ? 1 : Theme.addButtonIdleOpacity)))
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
            .help("Add meeting")
            .accessibilityLabel("Add meeting")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var meetingList: some View {
        // Re-evaluated every minute, so started meetings grey out and drop
        // off 15 minutes after they start.
        TimelineView(.everyMinute) { context in
            let meetings = store.visibleMeetings(at: context.date)
            if meetings.isEmpty {
                EmptyStateView(
                    systemImage: "calendar",
                    message: store.todaysMeetings.isEmpty ? "No meetings today" : "No more meetings today"
                )
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(meetings) { meeting in
                            MeetingRowView(
                                meeting: meeting,
                                isPast: meeting.start <= context.date,
                                isEditing: editingID == meeting.id,
                                onBeginEdit: { editingID = meeting.id },
                                onCommit: { title, time in
                                    guard store.update(meeting.id, title: title, time: time) else { return false }
                                    editingID = nil
                                    return true
                                },
                                onCancel: { if editingID == meeting.id { editingID = nil } },
                                onDelete: {
                                    if editingID == meeting.id { editingID = nil }
                                    store.delete(meeting.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(CGFloat(meetings.count) * Self.rowHeight + 8, Self.maxListHeight))
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            Button {
                editingID = nil
                showingSettings.toggle()
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
            .foregroundStyle(showingSettings ? Color.accentColor : Color.secondary)
            .keyboardShortcut(",")
            .help("Settings (⌘,)")
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("q")
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
    }

    private func submit() {
        if store.add(title: newTitle, time: newTime) {
            newTitle = ""
            // Ready for the next one, rather than keeping the last time.
            newTime = Self.nextHalfHour(after: Date())
        }
        addFieldFocused = true
    }

    /// The next :00 or :30 strictly after `date`.
    static func nextHalfHour(after date: Date, calendar: Calendar = .current) -> Date {
        let minute = calendar.component(.minute, from: date)
        let target = minute < 30 ? 30 : 0
        return calendar.nextDate(
            after: date, matching: DateComponents(minute: target, second: 0), matchingPolicy: .nextTime
        ) ?? date
    }
}

/// Shown at the top of the popover while a ring is open: always reachable
/// from the menu bar, even if the floating panel is hidden or off screen.
struct SilenceBar: View {
    let ringer: AlertRinger

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "bell.and.waves.left.and.right.fill")
                .foregroundStyle(Theme.dangerRed)
                .accessibilityHidden(true)
            Text(ringer.rings.count == 1 ? ringer.rings[0].title : "\(ringer.rings.count) meetings")
                .fontWeight(.semibold)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(ringer.rings.contains(where: \.isSounding) ? "Silence" : "Close") { ringer.silenceAll() }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.dangerRed.opacity(0.12))
    }
}

/// A load/save, permission or login problem, with an optional action and ✕.
struct NoticeBanner: View {
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    let onDismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .buttonStyle(.link)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.dangerRed)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

/// Centered icon + message for an empty list.
struct EmptyStateView: View {
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.tertiary)
            Text(message)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 110)
    }
}

/// Reports the window its view ends up in.
private struct WindowReader: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { window = view.window }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if window == nil { DispatchQueue.main.async { window = view.window } }
    }
}
