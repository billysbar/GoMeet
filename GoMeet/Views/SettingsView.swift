import SwiftUI

/// Settings, shown in place of the meeting list: the two alerts, launch at
/// login, and a test ring.
struct SettingsView: View {
    @Bindable var settings: SettingsStore
    let ringer: AlertRinger
    let loginItem: LoginItem
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(action: onDone) {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Text("Settings").font(.system(size: 13, weight: .semibold))
                Spacer()
                // Balances the Back button so the title stays centred.
                Label("Back", systemImage: "chevron.left").hidden()
            }

            section("First alert") {
                Toggle(isOn: $settings.alerts.earlyEnabled) { Text("Notification") }
                row("Time") {
                    minutesMenu($settings.alerts.earlyMinutes, options: AlertSettings.earlyMinuteOptions)
                }
                .disabled(!settings.alerts.earlyEnabled)
                row("Show for") {
                    Picker("Show for", selection: $settings.alerts.earlyPanelSeconds) {
                        ForEach(AlertSettings.earlyPanelSecondOptions, id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                }
                .disabled(!settings.alerts.earlyEnabled)
                Toggle(isOn: $settings.alerts.earlySound) { Text("Play a sound") }
                    .disabled(!settings.alerts.earlyEnabled)
            }

            section("Final alert") {
                Toggle(isOn: $settings.alerts.finalEnabled) { Text("Notification") }
                row("Time") {
                    minutesMenu($settings.alerts.finalMinutes, options: AlertSettings.finalMinuteOptions)
                }
                .disabled(!settings.alerts.finalEnabled)
                Toggle(isOn: $settings.alerts.ringEnabled) { Text("Ring") }
                    .disabled(!settings.alerts.finalEnabled)
                Group {
                    row("Ring for") {
                        Picker("Ring for", selection: $settings.alerts.ringSeconds) {
                            ForEach(AlertSettings.ringSecondOptions, id: \.self) { Text("\($0) seconds").tag($0) }
                        }
                    }
                    row("Sound") {
                        Picker("Sound", selection: $settings.alerts.ringSound) {
                            ForEach(AlertSettings.soundNames, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }
                .disabled(!settings.alerts.finalEnabled || !settings.alerts.ringEnabled)
            }

            section("General") {
                Toggle(isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })) {
                    Text("Launch at login")
                }
                if loginItem.needsApproval {
                    Button("Approve in System Settings…") { loginItem.openSystemSettings() }
                        .buttonStyle(.link)
                }
            }

            HStack {
                Button("Test ring") { ringer.test() }
                    .disabled(!settings.alerts.finalEnabled || !settings.alerts.ringEnabled)
                Spacer()
                Button("Restore defaults") { settings.resetToDefaults() }
                    .disabled(settings.alerts == AlertSettings())
            }

            VStack(spacing: 4) {
                Text("GoMeet").font(.system(size: 13, weight: .semibold))
                Text("Version \(Self.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
        .toggleStyle(.checkbox)
        .pickerStyle(.menu)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        // Hear a sound when choosing it.
        .onChange(of: settings.alerts.ringSound) { _, name in ringer.preview(sound: name) }
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func row<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label)
            Spacer()
            control()
                .labelsHidden()
                .fixedSize()
        }
    }

    private func minutesMenu(_ selection: Binding<Int>, options: [Int]) -> some View {
        Picker("Minutes before", selection: selection) {
            ForEach(options, id: \.self) { Text("\($0) min before").tag($0) }
        }
    }
}
