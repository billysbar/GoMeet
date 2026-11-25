import SwiftUI

/// Look-and-feel values, shared with GoTodo so the two apps match.
enum Theme {
    /// Hover colour for remove actions: a muted red rather than full system red.
    static let dangerRed = Color(red: 0.78, green: 0.32, blue: 0.29)
    /// Strength of the faint red backing shown behind them on hover.
    static let dangerFillOpacity = 0.12

    /// Opacity of the window-colour layer behind the popover's content, so
    /// text keeps its contrast whatever is behind the glass.
    static let popoverBackingOpacity = 0.55

    /// Fill of the round + (add meeting) button.
    static let addButtonColor = Color(red: 0.10, green: 0.62, blue: 0.26)
    /// How faded the + is while the title is empty (1.0 = not faded).
    static let addButtonIdleOpacity = 0.8
    /// Strength of the "Meeting title…" placeholder.
    static let addPlaceholderOpacity = 0.6

    /// Meetings that have already started.
    static let pastMeetingOpacity = 0.45

    /// How the meeting time is entered (add row and edit row).
    /// `.picker`: the system hour/minute field with a stepper (the original).
    /// `.menus`: hour and minute pop-up menus, minutes in 5-minute steps.
    static let timeEntry: TimeEntryStyle = .picker

    /// Gap between repeats of the ring sound (short, so it sounds
    /// continuous). The sound, and how long it rings, are in Settings.
    static let ringInterval: Duration = .seconds(1)
}

extension View {
    /// Hover treatment for remove actions: `Theme.dangerRed` icon on a faint
    /// red rounded backing, without changing layout.
    func dangerHover(_ hovered: Bool, idle: Color = .secondary, inset: CGFloat = 3) -> some View {
        foregroundStyle(hovered ? Theme.dangerRed : idle)
            .padding(inset)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(Theme.dangerRed.opacity(hovered ? Theme.dangerFillOpacity : 0))
            )
            .padding(-inset)
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}
