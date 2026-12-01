import SwiftUI

/// Content of the ringing panel: one row per meeting, until closed.
struct RingView: View {
    let ringer: AlertRinger

    var body: some View {
        VStack(spacing: 10) {
            ForEach(ringer.rings) { ring in
                HStack(spacing: 10) {
                    Image(systemName: "bell.and.waves.left.and.right.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.addButtonColor)
                        .symbolEffect(.wiggle, options: .repeating, isActive: ring.isSounding)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ring.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        // The panel can outlast the start.
                        TimelineView(.everyMinute) { context in
                            Text(Self.subtitle(for: ring, at: context.date))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                // Wraps rather than cutting off the time.
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(ring.isSounding ? "Silence" : "Close") { ringer.silence(ring.id) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .accessibilityLabel("\(ring.isSounding ? "Silence" : "Close") “\(ring.title)”")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 300)
    }

    /// "In 2 min · 11:00": the alert's own offset, not a countdown from the
    /// clock (which read "3 min" when the ring fired a few milliseconds
    /// before the 2-minute mark). Short, so the time fits beside Silence.
    /// "Started · 11:00" from the start time on.
    static func subtitle(for ring: Ring, at now: Date) -> String {
        let at = ring.start.formatted(date: .omitted, time: .shortened)
        if now >= ring.start { return "Started · \(at)" }
        return "In \(ring.minutesBefore) min · \(at)"
    }
}
