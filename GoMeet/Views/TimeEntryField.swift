import AppKit
import SwiftUI

/// How the meeting time is entered. Switched by `Theme.timeEntry`.
enum TimeEntryStyle {
    /// The system hour/minute field (an `NSDatePicker`).
    case picker
    /// Two pop-up menus: hour (00–23) and minute in 5-minute steps.
    case menus
}

/// The time control used by the add row and the inline editor. Only the
/// hour and minute of `time` matter; the store pins them to today.
struct TimeEntryField: View {
    @Binding var time: Date
    /// Called when Tab leaves the minutes, to move focus to the title.
    var onTabOut: (() -> Void)?
    var style: TimeEntryStyle = Theme.timeEntry

    var body: some View {
        switch style {
        case .picker:
            TabbingTimePicker(time: $time, onTabOut: onTabOut)
                .fixedSize()
                .accessibilityLabel("Time")
        case .menus:
            HourMinuteMenus(time: $time)
        }
    }
}

private struct HourMinuteMenus: View {
    @Binding var time: Date
    private let calendar = Calendar.current

    private var hour: Binding<Int> {
        Binding(
            get: { calendar.component(.hour, from: time) },
            set: { set(hour: $0, minute: calendar.component(.minute, from: time)) }
        )
    }

    private var minute: Binding<Int> {
        Binding(
            get: { calendar.component(.minute, from: time) },
            set: { set(hour: calendar.component(.hour, from: time), minute: $0) }
        )
    }

    /// 5-minute steps, plus the current minute if it's off-step (e.g. a
    /// meeting entered at 9:52 with the other style), so editing it doesn't
    /// silently change its time.
    private var minuteOptions: [Int] {
        let steps = Array(stride(from: 0, to: 60, by: 5))
        let current = calendar.component(.minute, from: time)
        return steps.contains(current) ? steps : (steps + [current]).sorted()
    }

    var body: some View {
        HStack(spacing: 2) {
            Picker("Hour", selection: hour) {
                ForEach(0..<24, id: \.self) { Text(Self.twoDigits($0)).tag($0) }
            }
            Text(":")
            Picker("Minute", selection: minute) {
                ForEach(minuteOptions, id: \.self) { Text(Self.twoDigits($0)).tag($0) }
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .monospacedDigit()
        .fixedSize()
    }

    private func set(hour: Int, minute: Int) {
        if let updated = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: time) {
            time = updated
        }
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}

/// Moves SwiftUI focus to a field even if SwiftUI still thinks it's
/// focused (clicking into the AppKit picker doesn't always clear it), by
/// clearing and setting it on the next turn of the run loop.
@MainActor
func refocus(_ focus: FocusState<Bool>.Binding) {
    focus.wrappedValue = false
    DispatchQueue.main.async { focus.wrappedValue = true }
}

// MARK: - Native time picker that tabs out to SwiftUI

/// The system hour/minute field, the same control SwiftUI's
/// `DatePicker(.field)` uses, wrapped so Tab can leave it.
///
/// Inside the picker, Tab moves hour → minute. After the last field, the
/// picker asks the window for its next key view, and SwiftUI's text fields
/// aren't in that AppKit chain, so Tab used to go nowhere. Here the picker's
/// next key view is a tiny catcher view that hands focus back to SwiftUI.
private struct TabbingTimePicker: NSViewRepresentable {
    @Binding var time: Date
    var onTabOut: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> TimePickerContainer {
        let container = TimePickerContainer()
        container.picker.dateValue = time
        container.picker.target = context.coordinator
        container.picker.action = #selector(Coordinator.changed(_:))
        container.catcher.onFocus = { [coordinator = context.coordinator] in coordinator.parent.onTabOut?() }
        return container
    }

    func updateNSView(_ container: TimePickerContainer, context: Context) {
        context.coordinator.parent = self
        if container.picker.dateValue != time { container.picker.dateValue = time }
        container.catcher.enabled = onTabOut != nil
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: TabbingTimePicker
        init(_ parent: TabbingTimePicker) { self.parent = parent }

        @objc func changed(_ sender: NSDatePicker) {
            parent.time = sender.dateValue
        }
    }
}

private final class TimePickerContainer: NSView {
    let picker = TabOutDatePicker()
    let catcher = TabCatcher(frame: NSRect(x: 0, y: 0, width: 1, height: 1))

    init() {
        super.init(frame: .zero)
        picker.datePickerStyle = .textField
        picker.datePickerElements = .hourMinute
        picker.datePickerMode = .single
        picker.sizeToFit()
        picker.catcher = catcher
        addSubview(picker)
        addSubview(catcher)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { picker.fittingSize }

    override func layout() {
        super.layout()
        picker.frame = bounds
    }
}

private final class TabOutDatePicker: NSDatePicker {
    weak var catcher: TabCatcher?

    // Asked when Tab leaves the last field (hour → minute is handled inside
    // the picker). SwiftUI may rebuild the window's key view loop, so this
    // is overridden rather than relying on `nextKeyView`.
    override var nextValidKeyView: NSView? {
        if let catcher, catcher.enabled { return catcher }
        return super.nextValidKeyView
    }
}

/// Takes focus for a moment when Tab leaves the picker, then passes it to
/// the SwiftUI field via `onFocus`.
private final class TabCatcher: NSView {
    var onFocus: (() -> Void)?
    var enabled = false

    override var acceptsFirstResponder: Bool { enabled }
    override var canBecomeKeyView: Bool { enabled }

    override func becomeFirstResponder() -> Bool {
        guard enabled, let onFocus else { return false }
        DispatchQueue.main.async { onFocus() }
        return true
    }
}
