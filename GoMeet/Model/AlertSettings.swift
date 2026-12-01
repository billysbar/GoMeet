import Foundation
import Observation

/// What the two alerts do. Defaults: a 10-minute notification with one
/// sound and a 15-second panel, and a 2-minute notification that also rings
/// for 15 seconds.
struct AlertSettings: Codable, Equatable, Sendable {
    /// First alert: a notification, plus a panel while GoMeet is running.
    var earlyEnabled = true
    var earlyMinutes = 10
    /// Whether the first notification plays its (single) sound.
    var earlySound = true
    /// How long its panel stays open.
    var earlyPanelSeconds = 15

    /// Final alert: a notification, plus ringing while GoMeet is running.
    var finalEnabled = true
    var finalMinutes = 2
    var ringEnabled = true
    var ringSeconds = 15
    /// A name from /System/Library/Sounds.
    var ringSound = "Glass"

    // Kept apart, so the two alerts can never land on the same minute.
    static let earlyMinuteOptions = [5, 10, 15, 30]
    static let finalMinuteOptions = [1, 2, 3]
    static let earlyPanelSecondOptions = [5, 10, 15, 30, 60]
    static let ringSecondOptions = [5, 10, 15, 30, 60]
    static let soundNames = [
        "Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero",
        "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink",
    ]

    init() {}

    private enum CodingKeys: String, CodingKey {
        case earlyEnabled, earlyMinutes, earlySound, earlyPanelSeconds
        case finalEnabled, finalMinutes, ringEnabled, ringSeconds, ringSound
    }

    // Every field is optional when decoding, so adding a setting never
    // resets the others; out-of-range values fall back to the default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AlertSettings()
        earlyEnabled = try c.decodeIfPresent(Bool.self, forKey: .earlyEnabled) ?? d.earlyEnabled
        earlyMinutes = Self.pick(try c.decodeIfPresent(Int.self, forKey: .earlyMinutes), in: Self.earlyMinuteOptions, or: d.earlyMinutes)
        earlySound = try c.decodeIfPresent(Bool.self, forKey: .earlySound) ?? d.earlySound
        earlyPanelSeconds = Self.pick(try c.decodeIfPresent(Int.self, forKey: .earlyPanelSeconds), in: Self.earlyPanelSecondOptions, or: d.earlyPanelSeconds)
        finalEnabled = try c.decodeIfPresent(Bool.self, forKey: .finalEnabled) ?? d.finalEnabled
        finalMinutes = Self.pick(try c.decodeIfPresent(Int.self, forKey: .finalMinutes), in: Self.finalMinuteOptions, or: d.finalMinutes)
        ringEnabled = try c.decodeIfPresent(Bool.self, forKey: .ringEnabled) ?? d.ringEnabled
        ringSeconds = Self.pick(try c.decodeIfPresent(Int.self, forKey: .ringSeconds), in: Self.ringSecondOptions, or: d.ringSeconds)
        ringSound = Self.pick(try c.decodeIfPresent(String.self, forKey: .ringSound), in: Self.soundNames, or: d.ringSound)
    }

    private static func pick<T: Equatable>(_ value: T?, in options: [T], or fallback: T) -> T {
        guard let value, options.contains(value) else { return fallback }
        return value
    }
}

/// Keeps `AlertSettings` in UserDefaults and reports changes.
@MainActor
@Observable
final class SettingsStore {
    var alerts: AlertSettings {
        didSet {
            guard alerts != oldValue else { return }
            save()
            onChange?(alerts)
        }
    }

    @ObservationIgnored var onChange: ((AlertSettings) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    static let key = "alertSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(AlertSettings.self, from: data) {
            alerts = saved
        } else {
            alerts = AlertSettings()
        }
    }

    func resetToDefaults() {
        alerts = AlertSettings()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(alerts) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
