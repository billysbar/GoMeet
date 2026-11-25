import SwiftUI

/// How the meeting time is entered. Switched by `Theme.timeEntry`.
enum TimeEntryStyle {
    /// The system hour/minute field with a stepper (`DatePicker`).
    case picker
    /// Two pop-up menus: hour (00–23) and minute in 5-minute steps.
    case menus
}

/// The time control used by the add row and the inline editor. Only the
/// hour and minute of `time` matter; the store pins them to today.
struct TimeEntryField: View {
    @Binding var time: Date
    var style: TimeEntryStyle = Theme.timeEntry

    var body: some View {
        switch style {
        case .picker:
            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.field)
                .fixedSize()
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
