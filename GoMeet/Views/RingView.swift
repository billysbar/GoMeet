import SwiftUI

/// Content of the ringing panel: one row per ringing meeting.
struct RingView: View {
    let ringer: AlertRinger

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            VStack(spacing: 10) {
                ForEach(ringer.rings) { ring in
                    HStack(spacing: 10) {
                        Image(systemName: "bell.and.waves.left.and.right.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.addButtonColor)
                            .symbolEffect(.wiggle, options: .repeating)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ring.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text(Self.subtitle(for: ring, now: context.date))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Silence") { ringer.silence(ring.id) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.regular)
                            .accessibilityLabel("Silence “\(ring.title)”")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(width: 300)
        }
    }

    /// "in 9 min · 09:50", or "starting now · 09:50" in the last minute.
    static func subtitle(for ring: Ring, now: Date) -> String {
        let at = ring.start.formatted(date: .omitted, time: .shortened)
        let minutes = Int((ring.start.timeIntervalSince(now) / 60).rounded(.up))
        return minutes <= 1 ? "starting now · \(at)" : "in \(minutes) min · \(at)"
    }
}
